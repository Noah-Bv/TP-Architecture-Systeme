TP3 — Réponses aux questions

Mission 2.2 — Écarts révélés par ansible-playbook site.yml --check --diff

Le --check --diff, lancé avant toute application, compare l'état réel (posé à la main au TP1) à l'état décrit par le rôle web. Sur n2, il révèle les écarts suivants :

1. Configuration du site /etc/nginx/sites-available/oreade : deux lignes manquent.
   + # Fichier gere par Ansible - toute modification locale sera ecrasee
   + add_header X-App-Version "1.0" always;
2. Page /var/www/oreade/index.html : une ligne manque.
   + <p>Deploye par Ansible</p>
3. Paquets : arping (installé au TP1) serait retiré au profit de iputils-arping, demandé par le rôle (les deux paquets sont en conflit).

Le réglage worker_connections est déjà conforme (768 est la valeur par défaut de Debian), tout comme le lien sites-enabled, l'absence du site default et nginx disabled dans systemd.

Dans ce lab, n1 présente exactement les mêmes écarts : les deux nœuds avaient été préparés par le même script au TP1. Le --check --diff le prouve sans rien modifier. L'écart de « deux lignes » se trouve dans la configuration du site, entre l'état posé à la main et l'état de référence décrit par le code.

Mission 3.3 — serial: 1 et max_fail_percentage: 0

Ce qu'apporte serial: 1 : le play est joué par lots d'un seul hôte. Toutes les tâches (standby, déploiement, unstandby, contrôle de la VIP) se terminent sur n1 avant que n2 soit touché. Il reste donc à tout moment un nœud en service pour porter le groupe oreade_web. Sans serial, Ansible traite n1 et n2 en parallèle : les deux nœuds passent en standby en même temps, le cluster n'a plus aucun nœud éligible et le service s'arrête complètement.

Ce qu'apporte max_fail_percentage: 0 : le moindre échec arrête tout le play, et les lots suivants ne sont pas lancés. Avec serial: 1, Ansible s'arrêterait déjà si l'unique hôte du lot échouait. Ce réglage rend l'intention explicite et reste valable si l'on passe à serial: 2 avec un troisième nœud. Si n1 échoue (cluster dégradé, nginx -t en erreur, VIP KO), n2 n'est jamais mis en standby : il continue de servir l'ancienne version, au lieu d'être cassé à son tour.

En résumé : serial limite combien de nœuds sont touchés à la fois ; max_fail_percentage décide si l'on continue après un échec. L'un ne remplace pas l'autre : serial sans max_fail_percentage peut propager une erreur nœud après nœud, et max_fail_percentage sans serial ne protège pas contre la mise hors service simultanée.

Sans crm_resource --wait : pcs node standby rend la main dès que la demande est écrite dans la CIB, alors que Pacemaker est encore en train d'arrêter nginx et la VIP puis de les démarrer sur l'autre nœud. Trois problèmes en découlent :
- la vérification « nginx ne tourne plus » peut échouer, parce que nginx est encore en cours d'arrêt ;
- le contrôle de la VIP peut réussir sur l'ancien nœud avant la bascule, donc sans rien prouver ;
- surtout, le nœud suivant peut être mis en standby alors que le groupe n'a pas fini de redémarrer sur le premier : plus aucun nœud ne porte le service, et la coupure devient longue.

Avec --wait, chaque étape attend que le cluster soit stable : la mesure n'a relevé qu'une seule bascule (6 sondes en 000, soit environ 3 s) et aucune erreur 5xx.

Résultat de la mise à jour

- Moniteur de VIP : 149 sondes, dont 143 en 200, 6 en 000 et 0 en 5xx.
- Une seule coupure : de 13:27:43.7 à 13:27:46.7, lors de la mise en standby de n2, qui portait le groupe. Le groupe est passé sur n1.
- Le standby de n1, fait en premier, n'a provoqué aucune coupure : n1 ne portait pas le service.
- Après unstandby, le groupe est resté sur n1 grâce à resource-stickiness : pas de seconde bascule.
- La VIP renvoie X-App-Version: 1.1, et les deux index.html contiennent « version 1.1 ».
- pcs status nodes : Online n1 n2, aucun nœud en standby.
- nginx reste disabled sur les deux nœuds.
- pcs constraint --full ne montre aucune contrainte laissée par un move. La seule contrainte présente, prefers n1=50, est la préférence de nœud voulue par Oréade au bonus du TP2.

Bonus — Secret et dérive

Secret : le mot de passe hacluster est chiffré dans group_vars/cluster_vault.yml, dont la première ligne est $ANSIBLE_VAULT;1.1;AES256. Il est lisible uniquement avec le mot de passe du coffre (le debug affiche Oreade2026! sur n1 et n2). Ce mot de passe du coffre est stocké hors du dépôt, dans ~/.vault-pass (droits 600), et n'est jamais committé. Le paramètre --vault-password-file remplace --ask-vault-pass pour l'automatisation. git grep sur tout l'historique ne trouve aucune occurrence de Oreade2026 en clair.

Dérive : worker_connections a été modifié à la main sur n2 (768 → 64).
- ansible-playbook site.yml --check --diff --limit n2 la détecte : - worker_connections 64; / + worker_connections 768; (changed=1) ;
- l'application la corrige (changed=1) ;
- un nouveau --check donne changed=0.

Pourquoi --check --diff est le bon outil d'audit de conformité : il compare l'état réel à l'état de référence versionné, sans rien modifier. Il indique exactement quelle ligne de quel fichier, sur quel hôte, s'écarte du code. Comme les modules sont idempotents, tout « changed » signale une dérive. On peut donc le lancer régulièrement, et même en production, comme un rapport de conformité.

Sa limite : il ne voit que ce que le code décrit.
- Un fichier, un paquet, un service ou une ligne de configuration que le rôle ne gère pas peut être modifié sans être détecté : par exemple un autre site ajouté dans sites-enabled, ou un paramètre de nginx.conf autre que worker_connections.
- Les tâches command et shell sont sautées en mode check : nginx -t n'est pas exécuté, et un problème d'exécution n'est pas vu.
- Il ne vérifie pas l'état d'exécution (processus, cluster, VIP).
- C'est une photo à un instant donné : une dérive entre deux audits passe inaperçue, d'où l'intérêt de le planifier ou de le coupler à la supervision (TP4).

Remarques sur le déroulement

- Mission 1.1 : l'image cloud Debian impose PasswordAuthentication no. ssh-copy-id par mot de passe est donc impossible. La clé publique d'oreade@adm a été déposée dans /home/ansible/.ssh/authorized_keys par le compte d'administration existant ; le résultat est le même qu'avec ssh-copy-id. Le compte ansible garde un mot de passe verrouillé : seule la clé permet de se connecter.
- python3-apt a été installé d'emblée sur n1 et n2, puisque le mode --check en a besoin.
- Les VM avaient été restaurées depuis un état sauvegardé : la carte réseau de n1 était bloquée (redémarrage à froid nécessaire), et les horloges de adm et n2 avaient 20 h de retard. Résultat : apt refusait les dépôts sur n2 lors de la première application (Release file … not valid yet). Après recalage des horloges, l'application a été rejouée. C'est pourquoi tp3-idempotence.txt montre n1 déjà conforme (changed=0) et n2 changed=4 lors de l'application, puis changed=0 sur les deux nœuds aux deuxième et troisième passages.
