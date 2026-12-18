#!/bin/bash
# Sonde la VIP toutes les 0,5 s (cadence fixe). Sortie : HH:MM:SS.mmm CODE NOEUD  (000 = echec)
URL="${1:-http://192.168.56.100/}"
next=$(date +%s%N)
while true; do
  r=$(curl -s -o /dev/null --connect-timeout 0.4 -m 0.45 -w '%{http_code} %header{x-served-by}' "$URL")
  [ -z "$r" ] && r="000 -"
  set -- $r
  echo "$(date +%H:%M:%S.%3N) ${1:-000} ${2:--}"
  next=$((next + 500000000)); now=$(date +%s%N)
  [ $next -gt $now ] && sleep "$(awk -v d=$((next-now)) 'BEGIN{printf "%.3f", d/1e9}')" || next=$now
done
