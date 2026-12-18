Projet J4, lot 3 : mes réponses

Question 1 : quelles sont les deux situations que détecte le déclencheur split-brain ?

Mon déclencheur s'appelle « Split-brain suspecte : VIP portee par 0 ou 2 noeuds » (sévérité High). Son expression :

    last(/n1/cluster.vip.local)+last(/n2/cluster.vip.local)<>1
      and nodata(/n1/cluster.vip.local,2m)=0 and nodata(/n2/cluster.vip.local,2m)=0

Sur chaque nœud, la sonde cluster.vip.local renvoie 1 si le nœud porte la VIP 192.168.56.100, sinon 0. En temps normal, la somme vaut donc 1. Le déclencheur réagit dans deux cas qui n'ont rien à voir entre eux.

Premier cas, la somme vaut 0 : plus personne ne porte la VIP. Par exemple, la ressource a été désactivée (pcs resource disable), elle a échoué sur les deux nœuds, ou les deux nœuds sont en standby. Le service est alors coupé, et l'alerte « VIP indisponible » part en même temps. C'est ce que j'ai vu pendant mon test de jeudi (voir tp4-alerts.log).

Deuxième cas, la somme vaut 2 : la VIP est sur les deux nœuds en même temps. C'est le vrai split-brain. Le lien Corosync est coupé mais les deux machines tournent. Chacune garde le quorum à cause de two_node et de no-quorum-policy=ignore, et comme il n'y a pas de fencing, chacune démarre le service. Les clients tombent sur l'un ou l'autre selon leur cache ARP. Vu de adm, tout peut sembler normal, et c'est pour ça qu'il faut un contrôle qui regarde les deux nœuds à la fois. Je l'ai vérifié vendredi pendant ORE-2042.

J'ai ajouté la condition nodata(…,2m)=0 pour éviter une fausse alerte. Si un nœud s'éteint d'un coup, Zabbix garde sa dernière valeur (par exemple 1). Quand l'autre nœud prend la VIP, la somme passerait à 2 alors qu'il n'y a pas de split-brain. Ce cas-là est déjà couvert par l'alerte « Cluster dégradé ».

Question 2 : quelle différence entre enabled pour l'agent Zabbix et enabled pour nginx ?

Dans mon rôle monitoring, zabbix-agent2 est en enabled: true. Dans le rôle web, nginx est en enabled: false. Le mot est le même (démarrage automatique par systemd au boot), mais les deux services ne sont pas gérés par la même chose.

L'agent Zabbix est propre à chaque machine. Il doit tourner sur n1 et sur n2 tout le temps, que le nœud soit actif ou passif, puisque c'est lui qui dit si le nœud voit son voisin et s'il porte la VIP. S'il ne redémarrait pas au boot, un nœud relancé deviendrait muet, et je ne saurais pas faire la différence entre un nœud absent et un agent arrêté.

nginx, au contraire, est une ressource du cluster. C'est Pacemaker qui décide sur quel nœud et à quel moment il démarre : sur un seul nœud, après la VIP. S'il était enabled, systemd le lancerait au boot sur les deux nœuds, Pacemaker perdrait la main sur le placement, et le nœud passif se mettrait à servir des requêtes.

Pour résumer : enabled pour ce qui doit tourner partout (l'agent qui observe), disabled pour ce que le cluster place lui-même (nginx). La commande ansible cluster -m shell -a 'systemctl is-enabled zabbix-agent2; systemctl is-enabled nginx' renvoie bien enabled puis disabled sur les deux nœuds (voir tp4-agents.txt).
