TP2 — La directive two_node: 1

Extrait de /etc/corosync/corosync.conf, écrit par pcs cluster setup :

    quorum {
        provider: corosync_votequorum
        two_node: 1
    }

corosync-quorumtool -s confirme l'effet : Expected votes 2, Total votes 2, Quorum 1, Flags 2Node Quorate WaitForAll.

Ce que la directive change au calcul du quorum

Sans option, votequorum exige une majorité stricte : floor(n/2) + 1 votes. Avec 2 nœuds, il faut donc 2 votes sur 2. Dès qu'un nœud tombe, le survivant n'a plus qu'un vote : il perd le quorum et doit arrêter ses ressources. Un cluster de 2 nœuds sans two_node ne survit donc à aucune panne, ce qui retire tout l'intérêt de la redondance.

two_node: 1 abaisse le quorum à 1 vote : le nœud survivant reste quorate et garde le service. C'est ce qu'on observe en Mission 3.3 : après l'extinction de n1, n2 reste « partition with quorum » et reprend le groupe.

La directive active aussi wait_for_all automatiquement (flag WaitForAll). Au démarrage à froid, le cluster ne devient quorate qu'après avoir vu les deux nœuds au moins une fois. Un nœud qui démarre seul, par exemple après une coupure générale, ne prend donc pas les ressources de lui-même.

Pourquoi elle est nécessaire

C'est le seul moyen de faire fonctionner un cluster à deux votes : sans elle, la perte de n'importe quel nœud arrête le service, ce qui est l'inverse du but recherché.

Pourquoi elle est dangereuse

Avec un quorum à 1, chaque nœud a le quorum à lui seul. En cas de partition réseau (lien Corosync coupé mais les deux nœuds vivants), chacun voit l'autre disparaître, reste quorate et démarre le groupe. On obtient deux VIP 192.168.56.100 et deux nginx actifs : c'est le split-brain, exactement la limite « deux maîtres » du TP1.

Le quorum ne peut plus départager les deux côtés : two_node suppose qu'un mécanisme de fencing tranche. Le premier nœud qui réussit à éteindre l'autre (course au fencing) garde les ressources. Dans ce lab, stonith-enabled=false et no-quorum-policy=ignore suppriment ce garde-fou : rien n'empêche le split-brain. Le journal de la Mission 3.3 le montre (Stonith/shutdown of node n1 was not expected, On loss of quorum: Ignore) : n2 a repris le service sans aucune garantie que n1 était réellement arrêté.

Contre-mesures

- Fencing (STONITH) : IPMI, PDU pilotable, fence_virsh ou fence_vbox, ou SBD avec watchdog.
- Ou un troisième vote externe (corosync-qdevice sur adm, TP5) : il redonne une vraie majorité (2 sur 3) et permet de retirer two_node.
