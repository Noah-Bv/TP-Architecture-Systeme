TP2 — Les trois bascules et leur coût (Mission 3.4)

Mesures prises depuis adm avec /home/oreade/watch-vip.sh (une sonde toutes les 0,5 s). Indisponibilité = grep -c ' 000\| 50[0-9]' /tmp/tp2-scénario.log × 0,5 s. Les cinq logs sont dans le dossier logs.

| Scénario | RTO mesuré | Mécanisme de détection | Visible du client ? |
|---|---|---|---|
| 3.1 standby | 3,0 s (6 sondes) | Aucun : la bascule est demandée par l'administrateur (pcs node standby n2). Pacemaker arrête nginx puis la VIP sur n2 et les redémarre dans l'ordre VIP puis nginx sur n1. | Oui, brièvement : 3 s de connexions refusées |
| 3.1 move | 3,0 s (6 sondes) | Aucun : pcs resource move-with-constraint oreade_web n1 crée une contrainte cli-prefer-oreade_web (INFINITY sur n1), que le scheduler applique immédiatement. | Oui, brièvement : 3 s |
| 3.2 1er kill | 6,5 s (13 sondes) | Moniteur de oreade_nginx (interval=15s) : « monitor on n2 returned 'not running' » à 15:25:40. Failcount = 1, inférieur à migration-threshold=2 : redémarrage sur place, sur n2. | Oui : 6,5 s, qui dépendent du moment où passe le moniteur (jusqu'à 15 s + redémarrage) |
| 3.2 2e kill | 7,5 s (15 sondes) | Même moniteur (échec à 15:26:30). Failcount = 2, égal à migration-threshold : n2 est interdit pour oreade_nginx, et le groupe entier (VIP + nginx) part sur n1. | Oui : 7,5 s (détection + arrêt sur n2 + démarrage sur n1) |
| 3.3 poweroff | 8,0 s (16 sondes) | Corosync : le jeton totem n'arrive plus (token 3000 ms + consensus 3600 ms), n1 est déclaré « lost » à 15:27:29, puis n2 démarre le groupe. | Oui : 8 s |

Tous les cas restent sous la barre des 15 s attendue pour le standby. La bascule planifiée est la plus rapide (aucune détection). La panne matérielle est la plus longue (temporisations du jeton Corosync, puis démarrage).

Lecture des mesures

- Standby et move : le coût n'est que celui d'un arrêt ordonné suivi d'un démarrage ordonné. Après pcs node unstandby n2, le groupe est resté sur n1 grâce à resource-stickiness=100.
- 1er kill : le processus maître nginx tué avec kill -9 fait passer l'unité systemd en échec. Pacemaker ne le voit qu'au monitor suivant (interval 15 s), d'où un RTO variable. pcs resource failcount show oreade_nginx affiche n2: 1, et le service revient sur le même nœud.
- 2e kill : failcount n2: 2, le seuil est atteint et le groupe migre. pcs resource cleanup oreade_nginx remet le compteur à zéro (No failcounts). Sans cleanup, failure-timeout=120s l'aurait oublié tout seul après 2 min.
- Poweroff : détection par la couche d'appartenance, et non par un moniteur de ressource.

Extrait de journal de la Mission 3.3 (n2, survivant)

    $ journalctl -u corosync -u pacemaker --since '-3 min' --no-pager | grep -iE 'lost|fenc|stonith|quorum|token'
    15:27:25 n2 corosync[7795]:   [TOTEM ] Token has not been received in 2250 ms
    15:27:25 n2 corosync[7795]:   [TOTEM ] A processor failed, forming new configuration: token timed out (3000ms), waiting 3600ms for consensus.
    15:27:29 n2 corosync[7795]:   [QUORUM] Sync left[1]: 1
    15:27:29 n2 corosync[7795]:   [QUORUM] Members[1]: 2
    15:27:29 n2 pacemaker-controld[7811]:  notice: Node n1 state is now lost
    15:27:29 n2 pacemaker-controld[7811]:  warning: Stonith/shutdown of node n1 was not expected
    15:27:30 n2 pacemaker-schedulerd[7810]:  notice: On loss of quorum: Ignore

Ce journal montre trois choses :
- n2 attend 3 s sans jeton, puis 3,6 s de consensus, avant de déclarer n1 perdu ;
- aucun fencing n'est tenté (stonith-enabled=false) : Pacemaker constate seulement une disparition « not expected » ;
- n2 continue grâce à two_node (et no-quorum-policy=ignore).

Retour du nœud éteint

n1 a été redémarré (VBoxManage startvm "oreade-n1" --type headless) et a rejoint le cluster (Online: [ n1 n2 ]). Le groupe est resté sur n2 : la stickiness empêche le retour automatique. C'est l'inverse de la préemption VRRP du TP1, où n1 reprenait la VIP dès son retour.
