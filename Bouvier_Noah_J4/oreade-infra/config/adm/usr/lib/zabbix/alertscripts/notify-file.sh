#!/bin/sh
# Notification Zabbix par fichier : une ligne horodatee par alerte dans /var/log/zabbix/alerts.log
# $1 = destinataire, $2 = sujet, $3 = message (mis sur une seule ligne)
printf '%s | %s | %s | %s\n' "$(date '+%F %T')" "$1" "$2" "$(printf '%s' "$3" | tr '\r\n' '  ')" >> /var/log/zabbix/alerts.log
