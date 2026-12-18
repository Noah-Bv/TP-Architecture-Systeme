Runbook d'astreinte : OréadeTrack

Pour : la personne d'astreinte, qui connaît Linux mais pas ce lab.

Plan du lab :
- n1 (192.168.56.11) et n2 (192.168.56.12) forment le cluster Pacemaker/Corosync oreade-ha ;
- le groupe oreade_web contient la VIP 192.168.56.100 puis nginx, et tourne sur un seul nœud à la fois ;
- adm (192.168.56.10) héberge Zabbix (http://192.168.56.10:8080) et le dépôt Ansible ~/oreade-infra (utilisateur oreade).

Accès : sur adm, utilisateur oreade, puis ssh ansible@n1 ou ssh ansible@n2. Toutes les commandes pcs se lancent avec sudo.

Règle d'or : on mesure avant d'agir. Pas de redémarrage de VM ni de service « pour voir ». Note l'heure (date) avant chaque action.

Ordre de vérification (du client vers le système) : client, ressource cluster, appartenance et quorum, réseau, service local, système, conformité.

---

Alerte : OreadeTrack : VIP indisponible pour les clients, sévérité Disaster

Ce que ça veut dire : depuis adm (donc vu comme un client), http://192.168.56.100/health OU la page d'accueil / ne répond pas 200 lors de deux contrôles de suite (30 s). Depuis ORE-2041, la page / est contrôlée aussi : /health seul restait vert pendant un 403.
Impact client probable : service coupé.
Premières vérifications (dans l'ordre, commande et résultat attendu si tout va bien) :
1. Client, depuis adm, tester les deux : curl -s -o /dev/null -w '%{http_code}' http://192.168.56.100/ et curl -s http://192.168.56.100/health. Les deux doivent répondre 200 / ok. Si /health = 200 mais / ≠ 200, c'est le contenu servi qui est en cause, pas le réseau ni le cluster : aller directement aux points 5 et 7. Ensuite, ip neigh show 192.168.56.100 doit montrer une seule adresse MAC.
2. Ressource cluster, sur n1 : sudo pcs status doit montrer Online: [ n1 n2 ], oreade_vip et oreade_nginx en Started sur le même nœud, sans (disabled) et sans Failed Resource Actions. Puis sudo pcs resource failcount show doit afficher No failcounts.
3. Contraintes : sudo pcs constraint --full ne doit montrer aucune contrainte cli-ban ou cli-prefer. Seule prefers n1=50 est normale.
4. Quorum : sudo corosync-quorumtool -s doit afficher Quorate: Yes et 2 nœuds.
5. Service local, sur le nœud qui porte le groupe : ip -4 -br addr show enp0s8 doit montrer 192.168.56.100. curl -s 127.0.0.1/health doit répondre ok. sudo nginx -t doit afficher syntax is ok.
6. Système : df -h / doit être sous 90 %, et journalctl -p err --since '-1h' ne doit rien montrer de récent sur nginx ou pacemaker. Sur le nœud porteur, sudo tail -5 /var/log/nginx/error.log doit être vide de « Permission denied » ou « not found ».
7. Conformité, sur adm : cd ~/oreade-infra && ansible-playbook site.yml --check --diff doit afficher changed=0 sur n1 et n2. Toute ligne en - ou + désigne le fichier et le nœud en cause (ORE-2041 : droits de index.html ; ORE-2043 : site nginx de la release 1.0).

Actions autorisées sans escalade :
- sudo pcs resource enable oreade_web, si pcs status affiche (disabled) ;
- sudo pcs resource cleanup oreade_web, si un compteur d'échec bloque le démarrage ;
- sudo pcs resource clear oreade_web, si une contrainte cli- oubliée interdit le seul nœud disponible ;
- ansible-playbook site.yml --limit <noeud>, si le --check montre une dérive : on remet l'état de référence par le code, jamais par un chmod ou un sed à la main.

À ne surtout pas faire :
- basculer le service vers l'autre nœud pour « corriger » une dérive : elle reviendra à la prochaine bascule (ORE-2043) ;
- systemctl start nginx : nginx démarrerait hors du cluster ;
- ip addr add 192.168.56.100… à la main ;
- redémarrer une VM ;
- restaurer un snapshot ;
- pcs cluster stop --all.

Escalade : au responsable technique d'Oréade si le service n'est pas rétabli en 15 min. Escalade immédiate si l'alerte split-brain est aussi active.

---

Alerte : Cluster oreade-ha degrade : un noeud manque, sévérité Average

Ce que ça veut dire : un nœud ne voit plus les deux membres du cluster, ou son agent ne répond plus depuis 2 min. Le service tourne encore, mais sans secours.
Impact client probable : aucun pour l'instant. La prochaine panne coupera le service.
Premières vérifications (dans l'ordre, commande et résultat attendu si tout va bien) :
1. Dans Zabbix, Latest data, groupe Oreade : identifier le nœud qui affiche Cluster - noeuds vus en ligne = 1 ou qui n'envoie plus de données.
2. Depuis adm : ping -c2 192.168.56.11 et ping -c2 192.168.56.12 doivent répondre. zabbix_get -s 192.168.56.11 -k agent.ping doit renvoyer 1.
3. Ressource et appartenance, sur le nœud joignable : sudo pcs status nodes ne doit montrer aucun nœud dans Standby ni Offline. sudo crm_node -l doit lister 1 n1 member et 2 n2 member.
4. Réseau du cluster : sudo corosync-cfgtool -s doit montrer l'autre nœud en connected.
5. Sur l'hôte VirtualBox : VBoxManage list runningvms doit lister oreade-n1 et oreade-n2.

Actions autorisées sans escalade :
- sudo pcs node unstandby <noeud>, si un standby de maintenance a été oublié ;
- VBoxManage startvm "oreade-<noeud>" --type headless, si la VM est éteinte ;
- sudo systemctl restart zabbix-agent2, si seul l'agent est arrêté (pcs status sain).

À ne surtout pas faire :
- redémarrer pacemaker ou corosync sur le nœud survivant, qui porte le service ;
- déplacer le groupe « par précaution » ;
- éteindre le survivant.

Escalade : au responsable technique si la redondance n'est pas revenue en 1 h. Escalade immédiate si une alerte VIP ou split-brain s'y ajoute.

---

Alerte : Split-brain suspecte : VIP portee par 0 ou 2 noeuds, sévérité High

Ce que ça veut dire : la VIP n'est portée par aucun nœud (0), ou par les deux à la fois (2). Ce deuxième cas signifie que les deux nœuds se croient seuls.
Impact client probable : service coupé si 0. Si 2, données incohérentes : les clients sont servis au hasard par l'un ou l'autre nœud.
Premières vérifications (dans l'ordre, commande et résultat attendu si tout va bien) :
1. Dans Zabbix, Latest data : Cluster - ce noeud porte la VIP doit valoir 1 sur un seul nœud. Si la somme vaut 0, appliquer la fiche « VIP indisponible ».
2. Sur n1 puis sur n2 : ip -4 -br addr show enp0s8. La VIP doit apparaître sur un seul des deux.
3. Client, depuis adm : arping -c3 -I enp0s8 192.168.56.100 doit obtenir des réponses d'une seule MAC. Deux MAC différentes confirment le split-brain.
4. Appartenance, sur chaque nœud : sudo pcs status et sudo corosync-cfgtool -s. Chaque nœud doit voir l'autre Online / connected. Si chacun voit l'autre OFFLINE, il y a une partition.
5. Réseau, sur chaque nœud : sudo timeout 10 tcpdump -ni enp0s8 udp port 5405 -c 10 doit montrer des paquets dans les deux sens. Puis sudo nft list ruleset ne doit contenir aucune règle drop sur 5405.
6. Conformité, sur adm : cd ~/oreade-infra && ansible-playbook site.yml --check --diff doit afficher changed=0.

Actions autorisées sans escalade :
- noter l'heure, les deux pcs status et les sorties ip addr ; c'est la preuve pour le post-mortem. Sauvegarder aussi la règle en cause avant de la supprimer : sudo nft list ruleset > /root/ruleset-$(date +%F-%H%M).txt ;
- supprimer la cause de la coupure réseau, une fois identifiée (règle nftables, interface down) ;
- vérifier ensuite que Corosync se reforme (corosync-cfgtool -s en connected), que Pacemaker arrête le groupe en double, et qu'il ne reste qu'une VIP (arping : une seule MAC). Prévenir : le rétablissement provoque une coupure totale d'environ 10 s, car Pacemaker arrête le groupe sur les deux nœuds avant de le redémarrer sur un seul (vu le 18/12 : 10:38:39 → 10:38:46). Ce n'est pas une nouvelle panne ;
- après coup, comparer ls -l /var/www/oreade/uploads/ sur n1 et n2 : des exports déposés pendant le split-brain peuvent être sur le mauvais nœud.

À ne surtout pas faire :
- redémarrer un nœud ou une VM ;
- retirer la VIP à la main pendant que la partition dure ;
- relancer corosync des deux côtés ;
- pcs cluster stop --all ;
- restaurer un snapshot avant d'avoir trouvé la cause.

Escalade : immédiate au responsable technique. Deux nœuds actifs, c'est un risque de données incohérentes.

---

Alerte : OreadeTrack : version servie differente de la version attendue, sévérité Average

Ce que ça veut dire : la VIP répond, mais sert une autre version que celle attendue (macro {$OREADE.VERSION}, aujourd'hui 1.1), lors de trois contrôles de suite (45 s).
Impact client probable : dégradé. Mauvaise version, ou version différente selon le nœud qui sert.
Premières vérifications (dans l'ordre, commande et résultat attendu si tout va bien) :
1. Client, depuis adm, répété 3 fois : curl -sI http://192.168.56.100/ | grep -i -e x-app-version -e x-served-by doit renvoyer X-App-Version: 1.1.
2. Mise à jour en cours ? Vérifier git -C ~oreade/oreade-infra log -3 --oneline et demander à l'équipe si un rolling update est lancé. Si oui, attendre sa fin.
3. Sur chaque nœud : grep -H X-App-Version /etc/nginx/sites-available/oreade et grep -o 'version [0-9.]*' /var/www/oreade/index.html doivent indiquer 1.1 partout.
4. Conformité, sur adm : cd ~/oreade-infra && ansible-playbook site.yml --check --diff doit afficher changed=0. Une ligne en - ou en + montre la dérive.
5. Symptôme qui « va et vient » d'une bascule à l'autre : noter à chaque observation le nœud porteur (en-tête X-Served-By). Un symptôme qui suit le porteur désigne une dérive de ce nœud (ORE-2043).

Attention : cette alerte dépend de « VIP indisponible ». Si la page renvoie une erreur ET la mauvaise version, seule l'alerte VIP arrive (ORE-2043) : vérifier aussi l'en-tête X-App-Version dans ce cas.

Actions autorisées sans escalade :
- ansible-playbook site.yml --limit <noeud> pour remettre l'état de référence. Le handler recharge nginx seulement s'il tourne déjà ;
- si une nouvelle version est livrée légitimement, mettre à jour la macro {$OREADE.VERSION} dans Zabbix.

Après correction, faire une bascule de contrôle (sudo pcs node standby <porteur>, puis unstandby) et revérifier : les deux nœuds doivent servir la même version.

À ne surtout pas faire :
- corriger le fichier nginx à la main sur un nœud ; c'est la dérive elle-même ;
- systemctl restart nginx hors cluster ;
- relancer la mise à jour pendant qu'une autre tourne.

Escalade : au responsable applicatif si la version attendue est contestée ou si la dérive revient après correction, au bout de 30 min.

---

Mises à jour après les incidents du 18/12/2026

- ORE-2041 : contrôle de la page d'accueil / ajouté au déclencheur « VIP indisponible » ; vérifications / vs /health, error.log de nginx et ansible --check ajoutées à la fiche VIP.
- ORE-2042 : coupure d'environ 10 s au rétablissement du lien annoncée ; sauvegarde de la règle réseau et contrôle des /uploads/ ajoutés à la fiche split-brain.
- ORE-2043 : méthode pour un symptôme qui suit le nœud porteur, correction par Ansible uniquement, bascule de contrôle après correction.
