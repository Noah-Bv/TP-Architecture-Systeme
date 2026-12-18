Projet J4, lot 4 : le contrôle que j'ai conçu

1. La question d'exploitation

J'ai choisi la question « Servez-vous bien la bonne version de l'application ? ».

Dans notre cluster, chaque nœud a sa propre copie de l'application et de la configuration nginx. Le client, lui, ne voit que la VIP, servie par un seul nœud à la fois. Si une copie dérive, aucun de mes trois déclencheurs du lot 3 ne réagit. Ça peut arriver après une modification à la main sur un nœud, un rolling update interrompu, ou un nœud passif resté en 1.0. La VIP répond 200, les deux nœuds sont là, il n'y a qu'un porteur, donc tout est vert, alors que le client reçoit la mauvaise version. Et en plus, ça change à chaque bascule selon le nœud qui sert. Je voulais donc vérifier ce que le client reçoit vraiment, pas seulement que le service répond.

2. L'item et le déclencheur

L'item est sur l'hôte Zabbix server (adm). Il est en dehors du cluster, donc il voit les choses comme un client.
- clé : oreade.vip.version ;
- type : agent Zabbix, via un UserParameter dans /etc/zabbix/zabbix_agent2.d/oreade-vip.conf. Il lance un curl sur http://192.168.56.100/ et récupère l'en-tête X-App-Version, que pose le rôle Ansible web ;
- valeur : texte ;
- intervalle : 15 s.

La version attendue est dans une macro d'hôte, {$OREADE.VERSION} = 1.1. Comme ça, à chaque livraison, je change la macro et pas l'expression.

Le déclencheur s'appelle « OreadeTrack : version servie differente de la version attendue » :

    count(/Zabbix server/oreade.vip.version,#3,"ne","{$OREADE.VERSION}")=3

Je l'ai mis en sévérité Average. Le service répond, donc ce n'est pas une coupure (Disaster), et ce n'est pas non plus un risque immédiat de données incohérentes (High). Par contre, c'est une dégradation que le client voit, à traiter dans l'heure, et souvent le signe d'une dérive qui finira par causer une vraie panne.

Je l'ai rendu dépendant de « OreadeTrack : VIP indisponible pour les clients ». Quand la VIP ne répond plus, l'en-tête est vide, et je ne veux pas recevoir deux alertes pour une seule panne.

3. La preuve qu'il fonctionne (17/12/2026)

| Heure | Ce que j'ai fait ou constaté | Source |
|---|---|---|
| 12:24:14 | Sur n1 (nœud actif), j'ai remplacé X-App-Version "1.1" par "1.0" dans /etc/nginx/sites-available/oreade, puis rechargé nginx | sortie du test |
| 12:24:54 | L'alerte arrive, 40 s après la dérive | alerts.log |
| 12:26:36 | Je corrige par le code : ansible-playbook site.yml --limit n1 (changed=2 : le fichier remis et le rechargement) | sortie Ansible |
| 12:27:09 | RESOLVED, 33 s après la correction | alerts.log |

Extrait de /var/log/zabbix/alerts.log :

    2026-12-17 12:24:54 | astreinte-oreade | PROBLEM [Average] OreadeTrack : version servie differente de la version attendue | debut 2026.12.17 12:24:54 - hote Zabbix server - valeur 1.0 - evenement 133
    2026-12-17 12:27:10 | astreinte-oreade | RESOLVED [Average] OreadeTrack : version servie differente de la version attendue | resolu 2026.12.17 12:27:09 apres 2m 15s - hote Zabbix server - evenement 133

Les captures correspondantes sont captures/07-controle-version-alerte.png (problème en cours) et captures/08-controle-version-resolu.png (résolu).

J'ai aussi vérifié la dépendance. Pendant la panne du lot 3 (de 12:15 à 12:21, VIP absente), ce déclencheur est resté à OK : seules les alertes VIP et split-brain ont sonné.

4. Le risque de faux positif et comment je le limite

- Pendant un rolling update normal (par exemple de 1.1 à 1.2), la VIP sert un moment l'ancienne ou la nouvelle version. Les 3 contrôles d'affilée (45 s) couvrent la bascule. Il faut aussi mettre à jour {$OREADE.VERSION} avant de lancer rolling-update.yml, ou mettre les hôtes en maintenance dans Zabbix pendant la mise à jour.
- Si la VIP est coupée ou très lente, curl ne récupère pas l'en-tête et la valeur est vide. La dépendance au déclencheur VIP évite l'alerte quand la VIP est coupée, et les 3 contrôles d'affilée évitent de réagir à une lenteur passagère.
- Si on oublie de mettre la macro à jour après une livraison, l'alerte sonnera pour rien. Je l'ai noté dans la fiche du runbook : la macro est le seul endroit à modifier.
