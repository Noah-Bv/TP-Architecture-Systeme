# TP1 — Bonus : répartition de charge ou bascule

Le répartiteur nginx est monté sur adm, sur le port 8080, avec le fichier oreade-lb de l'annexe.

```
$ for i in $(seq 1 6); do curl -s http://127.0.0.1:8080/ | grep -o 'Servi par.*'; done
n1 / n2 / n1 / n2 / n1 / n2          (round-robin)
# nginx arrêté sur n1 :
200 n2  (×6, aucune erreur vue par le client)
```

Ce que la répartition apporte et que la bascule n'apporte pas :

- Les deux nœuds travaillent en même temps : en actif/actif, la capacité est doublée et rien n'est gaspillé à attendre.
- La panne d'un nœud ne coûte aucune requête : grâce à proxy_next_upstream error timeout http_502 http_503, une requête en échec est rejouée sur l'autre backend. max_fails et fail_timeout écartent ensuite le nœud mort quelques secondes. Il n'y a pas de RTO de plusieurs secondes comme avec la VIP.

Nouveau point unique de défaillance : adm lui-même, c'est-à-dire le répartiteur. S'il tombe, plus rien n'est servi sur le port 8080, même si n1 et n2 sont sains. En production, on le rend redondant, typiquement par deux répartiteurs derrière… une VIP keepalived. Les deux approches se combinent donc. Autre point : la répartition rend le problème d'état non partagé encore plus visible, puisqu'un upload sur n1 n'est pas vu par la requête suivante servie par n2.
