Post-mortem ORE-2042 : split-brain du cluster oreade-ha (18/12/2026)

Ce post-mortem est écrit sans chercher de coupable : chacun a fait au mieux avec ce qu'il savait. Ce qu'on corrige, c'est l'environnement.

1. Résumé

Le 18/12/2026 à 10:33, une règle de pare-feu sur n2 a coupé le seul lien Corosync entre n1 et n2, sans arrêter aucun des deux. Chaque nœud s'est cru seul, a gardé le quorum grâce à two_node et, en l'absence de fencing, a démarré le service : la VIP 192.168.56.100 a été portée par deux machines pendant 5 min 30 s. Le lien a été rétabli à 10:38:26 sans redémarrage, et Pacemaker a ramené le service sur un seul nœud à 10:38:46, au prix d'une coupure totale d'environ 7 s.

2. Impact

- Durée du split-brain : 10:33:09 (VIP démarrée sur n2) → 10:38:40 (VIP arrêtée sur n2), environ 5 min 30 s.
- Coupure totale pendant le rétablissement : environ 7 s (10:38:39 → 10:38:46), mesurée 000 côté client à 10:38:44.
- Périmètre : tous les clients de la VIP. Chacun était servi par n1 ou par n2 selon son cache ARP ; adm a basculé sur n2 dès 10:33:36.
- Visibilité client : les pages servies étaient identiques (version 1.1), donc rien de visible pour la consultation. Les exports déposés dans /uploads/ pendant ces 5 min 30 s ont pu aller sur l'un ou l'autre disque : données potentiellement incohérentes (aucun dépôt constaté dans le lab).
- Pendant toute la durée, il n'y avait plus aucune redondance réelle : une vraie panne d'un nœud n'aurait été ni détectée par le cluster ni rattrapée.

3. Chronologie (heure de Paris, chaque ligne sourcée)

| Heure | Événement | Source |
|---|---|---|
| 10:32:59 | État sain : VIP sur n1 seulement, client 200/n1, n1 voit Online: [ n1 n2 ] | chronologie adm (tp5-chrono) |
| 10:33:01 | Table nftables inet ore2042 créée sur n2 : udp dport 5405 drop en entrée et en sortie | sortie de tp5-inject (nft list table) |
| 10:33:03.52 | n1 et n2 : « Token has not been received in 2250 ms » | journalctl -u corosync (n1, n2) |
| 10:33:04.27 | n1 et n2 : « A processor failed, forming new configuration: token timed out (3000ms), waiting 3600ms for consensus » | journalctl -u corosync (n1, n2) |
| 10:33:07.89 | n1 : « A new membership (1.fb) was formed. Members left: 2 », « Members[1]: 1 » | journalctl -u corosync (n1) |
| 10:33:08.08 | n2 : « A new membership (2.fb) was formed. Members left: 1 » | journalctl -u corosync (n2) |
| 10:33:08.11 | n2 : « Node n1 state is now lost », « Stonith/shutdown of node n1 was not expected » | journalctl -u pacemaker (n2) |
| 10:33:09.24 | n2 : « On loss of quorum: Ignore » | journalctl -u pacemaker (n2) |
| 10:33:09.92 | n2 : « Result of start operation for oreade_vip on n2: ok » : début du split-brain | journalctl -u pacemaker (n2) |
| 10:33:14.34 | n2 : « Result of start operation for oreade_nginx on n2: ok » | journalctl -u pacemaker (n2) |
| 10:33:22 | Zabbix : PROBLEM Cluster oreade-ha degrade (n1 voit 1 nœud) | alerts.log, ligne de 10:33:25 |
| 10:33:23 | Zabbix : PROBLEM Split-brain suspecte (somme des porteurs = 2) | alerts.log, ligne de 10:33:25 |
| 10:33:36 | VIP n1=1 n2=1 ; client 200/n2 ; MAC vue de adm passée de b3:c9:4b (n1) à 88:6a:71 (n2) ; n1 voit OFFLINE: [ n2 ] | chronologie adm |
| 10:35:32 | arping depuis adm : réponses de deux MAC pour 192.168.56.100 | relevé 2042-diagnostic |
| 10:35:42 | n1 : nodeid 2 disconnected, Quorate: Yes, Total votes 1, Flags 2Node | relevé 2042-diagnostic |
| 10:36:01 | n2 : table ore2042 trouvée dans nft list ruleset ; tcpdump : paquets 5405 de n1 reçus, aucun retour | relevé 2042-diagnostic |
| 10:38:26 | Correction : nft delete table inet ore2042 sur n2 | sortie de la correction |
| 10:38:32.53 | n1 et n2 : « A new membership (1.103) was formed. Members joined », « Members[2]: 1 2 » | journalctl -u corosync |
| 10:38:34.53 | n2 : « oreade_vip might be active on 2 nodes (attempting recovery) », idem oreade_nginx | journalctl -u pacemaker (n2) |
| 10:38:36.96 → 10:38:40.47 | Arrêt de nginx puis de la VIP sur n2 et sur n1 | journalctl -u pacemaker (n1, n2) |
| 10:38:37 | Zabbix : RESOLVED Cluster degrade | alerts.log |
| 10:38:41.74 | n1 : start oreade_vip ok | journalctl -u pacemaker (n1) |
| 10:38:44 | Client : 000 x4 (coupure du rétablissement) | chronologie adm |
| 10:38:46.15 | n1 : start oreade_nginx ok : un seul porteur | journalctl -u pacemaker (n1) |
| 10:38:53 | Zabbix : RESOLVED Split-brain suspecte | alerts.log |
| 10:38:56 | Client 200/n1, VIP n1=1 n2=0 | chronologie adm |
| 10:39:42 | Vérification : une seule MAC, Quorate 2 votes, No failcounts, ansible --check changed=0 | relevé 2042-verification |

4. Cause racine

Cause déclenchante : une règle nftables sur n2 a bloqué UDP 5405, le port de Corosync, dans les deux sens. Dans ce lab, c'est l'injection du scénario. En exploitation, c'est typiquement un durcissement de pare-feu appliqué à la main, ou une règle mal ciblée.

Cause racine : le cluster est construit de sorte qu'une simple coupure de son unique lien interne suffise à produire deux maîtres. Rien ne départage deux moitiés vivantes :
- deux nœuds seulement, avec two_node: 1 (chaque nœud a le quorum seul) ;
- aucun arbitre : ni fencing (stonith-enabled=false), ni troisième vote (qdevice) ;
- no-quorum-policy=ignore ;
- un seul anneau Corosync, sur le réseau partagé avec les clients ;
- un pare-feu des nœuds qui n'est pas géré par le code.

Les cinq pourquoi :
1. Pourquoi la VIP était-elle sur deux nœuds ? Parce que n1 et n2 ont chacun décidé de porter le groupe oreade_web.
2. Pourquoi chacun l'a-t-il décidé ? Parce que chacun a vu l'autre « lost » et pensait avoir le droit d'agir : il gardait le quorum avec 1 vote (two_node) et la politique en cas de perte de quorum était ignore.
3. Pourquoi aucun des deux n'a-t-il été empêché d'agir ? Parce qu'il n'existe ni fencing ni arbitre externe : aucun mécanisme ne peut éteindre l'autre ou donner la majorité à un seul côté. C'est un choix assumé pour le lab VirtualBox au TP2, jamais revu depuis.
4. Pourquoi un seul filtrage de port a-t-il suffi à couper le cluster ? Parce que Corosync n'a qu'un lien (link 0 sur enp0s8), sans second anneau ni réseau dédié. Et parce que le pare-feu des nœuds n'est ni décrit dans Ansible ni surveillé : la règle a été posée sans contrôle ni revue, et ansible --check restait à changed=0.
5. Pourquoi ces manques n'ont-ils pas été traités avant la mise en exploitation ? Parce que le risque était connu et noté dès le TP2 (« interdit en production », « cause du split-brain du TP5 »), mais il n'y avait ni critère de passage en production qui l'interdise, ni responsable désigné pour le lever. C'est une lacune de processus, pas une erreur individuelle.

5. Détection

- La supervision Zabbix a vu l'incident en environ 22 s : PROBLEM Split-brain (High) et Cluster degrade (Average) à 10:33:22–23, notifiés dans alerts.log à 10:33:25. C'est le déclencheur multi-hôtes (somme de cluster.vip.local sur n1 et n2) qui a donné le bon diagnostic d'emblée.
- Le contrôle client (VIP indisponible) est resté vert, à juste titre : le service répondait, mais depuis deux nœuds.
- Le cluster, lui, n'a rien « vu » comme anormal : chaque moitié a appliqué ses règles. Seul un regard extérieur aux deux nœuds (adm) pouvait constater le doublon.

6. Ce qui a bien ou mal fonctionné

Bien :
- l'alerte split-brain conçue jeudi s'est déclenchée en 22 s et nommait le bon problème ;
- la fiche runbook a donné l'ordre de diagnostic et interdit le redémarrage : cause trouvée en environ 3 min (relevé complet à 10:35:32, table nftables identifiée à 10:36:01) ;
- la chronologie tenue en direct et les journaux à la milliseconde ont permis de reconstituer chaque étape ;
- le rétablissement s'est fait sans redémarrage, et Pacemaker a résolu seul le doublon.

Mal :
- rien n'empêchait le doublon : 5 min 30 s avec deux maîtres ;
- le retour à la normale coûte une coupure totale d'environ 7 s (politique multiple-active stop_start), non annoncée dans le runbook ;
- la règle réseau en cause était invisible pour l'outil de conformité (Ansible ne gère pas nftables) ;
- la notification ne part que dans un fichier : un humain réel n'aurait été prévenu que s'il regardait.

7. Actions correctives

| # | Action | Type | Propriétaire | Échéance |
|---|---|---|---|---|
| 1 | Ajouter un troisième vote : corosync-qnetd sur adm, corosync-qdevice sur n1/n2 (algorithme ffsplit), retirer two_node et passer no-quorum-policy=stop. Le côté minoritaire s'arrête au lieu de démarrer. | technique | Équipe exploitation (N. Bouvier) | 08/01/2027 |
| 2 | Mettre en place le fencing (STONITH) adapté à la cible de production (IPMI/iLO, ou fence_virsh/fence_vmware si virtualisé) et stonith-enabled=true ; tester une extinction réelle en préproduction. | technique | Équipe exploitation + hébergeur | 22/01/2027 |
| 3 | Second anneau Corosync sur un réseau dédié (link 1, knet), distinct du réseau clients. | technique | Équipe réseau | 22/01/2027 |
| 4 | Décrire le pare-feu des nœuds dans le dépôt Ansible (rôle firewall, ports 5405/2224 explicitement autorisés entre n1 et n2) pour que toute règle posée à la main apparaisse au --check. | technique | Équipe exploitation | 15/01/2027 |
| 5 | Supervision : un contrôle « nombre de MAC répondant pour la VIP » depuis adm, un contrôle planifié de conformité (ansible --check), et une vraie notification d'astreinte (messagerie ou SMS) en plus du fichier. | technique | Équipe exploitation | 15/01/2027 |
| 6 | Processus de changement : toute modification réseau ou pare-feu sur un nœud du cluster passe par une demande revue et par le dépôt Git, jamais à la main ; et une liste de critères de passage en production (fencing actif, quorum à 3 votes) signée avant tout contrat client. | non technique | Responsable technique Oréade | 08/01/2027 |
| 7 | Mettre à jour le runbook (coupure d'environ 10 s au rétablissement, vérification des /uploads/ des deux nœuds) et faire un exercice de split-brain mensuel. | non technique | Équipe exploitation | 31/12/2026 puis mensuel |

8. Leçons pour l'architecture répartie

- Un cluster à deux nœuds n'a pas de majorité : sans arbitre (fencing ou troisième vote), une partition réseau ne produit pas une panne, mais deux maîtres. Le système préfère alors « disponible et faux » à « arrêté et juste ».
- La redondance d'un service répartit aussi ses risques : le lien entre nœuds est lui-même un composant critique, à doubler et à protéger comme le service.
- Seul un observateur extérieur voit un split-brain : chaque moitié est cohérente avec elle-même. La supervision doit combiner plusieurs nœuds et un point de vue client.
- Ce qui n'est pas décrit dans le code ne peut pas être contrôlé : la conformité Ansible n'a vu ni la règle réseau (ORE-2042) ni le contenu servi (ORE-2041) tant qu'ils n'étaient pas dans son périmètre.
