TP2 — Réponses aux questions

Mission 1.3 — Que fait two_node: 1 ?

Elle abaisse le quorum à 1 vote sur 2 (Quorum: 1, flag 2Node) : le nœud survivant reste quorate quand l'autre tombe. Sans elle, il faudrait 2 votes sur 2 et le service s'arrêterait à la première panne. Elle active aussi wait_for_all : au démarrage à froid, il faut avoir vu les deux nœuds avant de devenir quorate.

Elle est nécessaire, car c'est le seul moyen pour un cluster de deux votes de survivre à une panne. Elle est dangereuse, car lors d'une partition chaque côté garde le quorum et démarre le service (split-brain). Seul le fencing, désactivé ici, ou un troisième vote (qdevice, TP5) peut trancher. L'explication complète est dans tp2-two-node.md.

Mission 2.4 — Quelle exigence du TP1 chaque élément satisfait-il ?

| Élément | Exigence du tableau des limites du TP1 | Preuve dans ce TP |
|---|---|---|
| Le groupe oreade_web | « Rien ne garantit l'ordre VIP après service » : le groupe impose l'ordre de démarrage (oreade_vip puis oreade_nginx), l'arrêt en ordre inverse et la colocalisation sur un même nœud. | pcs constraint --full ne contient aucune contrainte explicite, et pourtant VIP et nginx sont toujours Started sur le même nœud. |
| resource-stickiness=100 | « La préemption fait basculer le service inutilement » : une ressource reste sur le nœud où elle tourne. | Après unstandby, et après le redémarrage de n1 en 3.3, le groupe ne revient pas. |
| migration-threshold=2 (avec failure-timeout=120s) | « Aucun compteur d'échec, aucune politique de retentative » : Pacemaker compte les échecs, relance sur place au 1er échec et migre au 2e. Il oublie ensuite le compteur après 120 s. | failcount n2: 1 puis restart sur place ; failcount n2: 2 puis migration vers n1. |

Le quorum (« aucune notion de quorum ») est désormais calculé par Corosync, mais il est neutralisé en lab par two_node et no-quorum-policy=ignore sans fencing. L'état applicatif non répliqué (uploads) n'est toujours pas traité.

Mission 3.1 — Pourquoi move-with-constraint et ban doivent toujours être suivis d'un clear ?

pcs resource move-with-constraint oreade_web n1 ne déplace pas directement la ressource : il crée une contrainte de localisation permanente cli-prefer-oreade_web (score INFINITY sur n1), visible dans pcs constraint --full. pcs resource ban crée de même une contrainte cli-ban (score -INFINITY sur un nœud). Ces contraintes restent dans la CIB tant qu'on ne les supprime pas avec pcs resource clear oreade_web.

Si on oublie le clear :
- avec un move, le groupe est cloué sur n1 : si n1 tombe, il part sur n2, mais il revient sur n1 dès son retour (INFINITY écrase la stickiness). On recrée la préemption inutile du TP1 ;
- avec un ban, le nœud reste interdit à la ressource : le jour où l'autre nœud tombe, le service ne peut plus démarrer nulle part, alors que le nœud banni est sain.

Dans les deux cas, la politique de reprise est faussée sans que rien ne le signale dans pcs status. C'est pour cela que le critère de réussite exige un pcs constraint --full sans contrainte résiduelle (vérifié après chaque clear). Depuis pcs 0.11, pcs resource move retire lui-même sa contrainte une fois le déplacement fait (vu dans le bonus : « Location constraint created to move resource 'oreade_web' has been removed »).

Bonus — Préférence n1=50 face à une stickiness de 100

Prédiction : la stickiness d'un groupe s'additionne sur ses membres, 2 × 100 = 200. Sur n2, le groupe vaut donc 200, contre 50 sur n1 : il reste sur n2.

Vérification avec crm_simulate -Ls (scores d'allocation) : oreade_vip vaut 200 sur n2 et 50 sur n1. crm_simulate -LS renvoie un Transition Summary vide : aucun déplacement.

Réponse : non, avec prefers n1=50 et resource-stickiness=100, le groupe ne revient pas sur n1. Il faut un poids strictement supérieur à 200. Simulation à froid sur une copie de la CIB (pcs cluster cib, puis pcs -f, puis crm_simulate -x, sans toucher à la production) avec prefers n1=201 : « Move oreade_vip ( n2 -> n1 ) » et « Move oreade_nginx ( n2 -> n1 ) ». La contrainte n1=50 est conservée en production, comme le souhaite Oréade : n1 est préféré, sans bascule automatique au retour de n1.

Ce qui manque encore pour la production

- Fencing (STONITH) réel et stonith-enabled=true : c'est le prérequis absolu.
- Un troisième vote (qdevice) ou un troisième nœud, pour retirer two_node et no-quorum-policy=ignore.
- Un second anneau Corosync sur un réseau distinct : aujourd'hui, un seul lien knet passe par enp0s8, le même réseau que les clients.
- Un stockage partagé ou répliqué pour /var/www/oreade/uploads : l'état applicatif n'est toujours pas répliqué.
- Une supervision et des alertes sur les failcounts et les bascules, et une configuration nginx synchronisée entre les nœuds.
