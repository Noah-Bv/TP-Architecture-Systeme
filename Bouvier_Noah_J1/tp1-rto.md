TP1 — Mesures d'indisponibilité (RTO)

Mesures prises depuis adm avec /home/oreade/watch-vip.sh, qui sonde la VIP 192.168.56.100 toutes les 0,5 s.
Indisponibilité = nombre de sondes 000 × 0,5 s.

| Cas | Panne provoquée | Sondes en échec | Indisponibilité mesurée | Critère < 10 s |
|---|---|---|---|---|
| 3.1 | systemctl stop nginx sur n1 (le processus meurt, le serveur vit) | 11 | 5,5 s | ✅ |
| 3.2 | VBoxManage controlvm "oreade-n1" poweroff (coupure de courant) | 8 | 4,0 s | ✅ |
| 3.2b | Redémarrage de n1 → reprise de la VIP par préemption | 0 | < 0,5 s (invisible pour la sonde) | — |

3.1 — Panne de service : mécanisme

C'est le bloc vrrp_script chk_oreade (lié à l'instance par track_script) qui fait perdre la VIP à n1.

- Toutes les 2 s (interval 2), keepalived lance chk_oreade.sh, qui fait un curl sur http://127.0.0.1/health.
- Après 2 échecs consécutifs (fall 2), il applique weight -60 : la priorité effective de n1 passe de 150 à 90.
  - Journal n1 : 16:44:22.07 Script chk_oreade now returning 7, puis 16:44:24.07 Changing effective priority from 150 to 90.
- 90 est inférieur à 100, la priorité de n2. n2 rejette les annonces de n1 (received lower priority (90) advert … discarding). Il prend la VIP quand son minuteur master down expire : 16:44:27.25 Entering MASTER STATE.
- Il annonce alors la VIP par ARP gratuit, et la sonde repasse à 200 n2.

L'indisponibilité totale se décompose ainsi :

- détection par le script local : environ 2 s, soit fall × interval après le premier échec ;
- attente de l'expiration côté n2 : environ 3 s ;
- ARP et granularité de la sonde.

Avec weight -20 : 150 − 20 = 130, qui reste supérieur à 100. n1 garderait la VIP alors que son nginx est mort. Le service serait coupé indéfiniment, sans aucune bascule. Le poids doit donc être supérieur à l'écart de priorités (150 − 100 = 50) pour que la sonde serve à quelque chose.

3.2 — Panne brutale : mécanisme

Ici, aucun script n'intervient : n1 disparaît d'un coup et n'émet plus d'annonces VRRP. n2 constate leur absence. Le délai est fixé par l'intervalle master down :

    3 × advert_int + skew = 3 × 1 + (256 − 100)/256 ≈ 3,6 s

S'y ajoutent l'ARP gratuit et la granularité de 0,5 s de la sonde, d'où les 4,0 s mesurées. Journal n2 : 16:45:09.34 Entering MASTER STATE.

Comparaison : dans notre mesure, la panne brutale (4,0 s) est plus rapide que la panne de service (5,5 s).

- En 3.1, deux délais s'additionnent : la détection locale par le script (fall 2 × interval 2), puis la même attente d'expiration côté n2.
- En 3.2, seule l'expiration des annonces (advert_int × 3) compte.

Pour réduire le cas 3.1, on peut baisser interval ou fall, au prix de bascules plus nerveuses.

3.2b — Retour de n1 et préemption

Au redémarrage de n1, keepalived démarre en BACKUP. Il reçoit les annonces de n2 (priorité 100, inférieure à sa propre priorité de 150) et les rejette. Il reprend la VIP à 16:46:19.61 ; n2 repasse en BACKUP à 16:46:19.63.

Ce second basculement est inutile : le service tournait très bien sur n2. Il n'a produit aucune sonde en échec ici, mais il provoque une coupure brève et non nécessaire. C'est le problème de la préemption, qui crée un risque d'oscillation (flapping) si n1 est instable.

Contre-mesure : nopreempt. Elle s'utilise avec state BACKUP sur les deux nœuds, et la VIP reste alors sur n2 jusqu'à la prochaine panne. Variante : preempt_delay pour retarder la reprise.
