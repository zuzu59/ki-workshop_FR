#!/bin/sh
# brcmd.sh – Exécuter une expression Berry dans l'émulateur ou sur le gPlug.
#   ./brcmd.sh 'tasmota.memory("heap_free")'
# Ohne GPLUG/.gplug wird localhost:8080 verwendet.
# Die Sperrliste ist eine Leitplanke gegen Versehen, kein Sicherheitsmechanismus.
set -eu

dev="${GPLUG:-}"
[ -n "$dev" ] || { [ ! -f "$(dirname "$0")/.gplug" ] || dev=$(tr -d ' \r\n' < "$(dirname "$0")/.gplug"); }
case "$dev" in
  ""|localhost:8080|http://localhost:8080|127.0.0.1:8080|http://127.0.0.1:8080) H=${EMU_URL:-http://localhost:8080} ;;
  http://*) H=$dev ;;
  *) H="http://$dev" ;;
esac
[ $# -eq 0 ] && { echo "Usage : $0 '<expression-berry>'" >&2; exit 2; }
expr="$*"

# Gesperrt: Neustart/Reset, Firmware, WLAN/Passwörter, Pins/Modul, gPlug-Script, Backlog, Dateien löschen.
# Auch BrRestart: aus Berry heraus aufgerufen stürzt das Gerät ab.
check=$(printf '%s' "$expr" | tr 'A-Z' 'a-z')
if printf '%s' "$check" | grep -Eq '(^|[^a-z0-9_])(reset|restart|brrestart|upgrade|otaurl|ssid[0-9]*|password[0-9]*|webpassword|wifi[a-z]*|module|template|gpio[a-z0-9]*|script|backlog|ufsdelete|ufsrename|setoption[0-9]*)([^a-z0-9_]|$)'; then
  echo "BLOQUÉ : l'expression contient une commande interdite (voir AGENTS.md). Demander à l'utilisateur." >&2
  exit 3
fi

curl -s -m 15 -G "$H/cm" --data-urlencode "cmnd=Br $expr" \
  || { echo "ERREUR : $H est inaccessible" >&2; exit 1; }
echo
