#!/bin/sh
# log.sh – Lire les dernières lignes de l'émulateur local ou de la console Tasmota.
#   ./log.sh        dernières 40 lignes, sans télémétrie SENSOR/STATE périodique
#   ./log.sh 100    dernières 100 lignes
#   ./log.sh -a     tout afficher, sans filtre
# Ohne GPLUG/.gplug wird localhost:8080 verwendet.
set -eu

dev="${GPLUG:-}"
[ -n "$dev" ] || { [ ! -f "$(dirname "$0")/.gplug" ] || dev=$(tr -d ' \r\n' < "$(dirname "$0")/.gplug"); }
local=0
case "$dev" in
  ""|localhost:8080|http://localhost:8080|127.0.0.1:8080|http://127.0.0.1:8080)
    local=1; H=http://localhost:8080 ;;
  http://*) H=$dev ;;
  *) H="http://$dev" ;;
esac

n=40 all=0
case "${1:-}" in
  -a) all=1 ;;
  '') ;;
  *)  n=$1 ;;
esac

if [ "$local" -eq 1 ]; then
  # L’émulateur expose ses lignes structurées via GET /emu/api/log (server.py).
  raw=$(curl -fsS -m 10 "$H/emu/api/log?seit=0") || { echo "ERREUR : $H/emu/api/log est inaccessible" >&2; exit 1; }
  lines=$(printf '%s' "$raw" | docker compose exec -T emulator python3 -c 'import json,sys; print("\n".join(x["t"] for x in json.load(sys.stdin)))')
else
  # /cs?c2=0 liefert den Tasmota-Konsolenpuffer.
  raw=$(curl -s -m 10 "$H/cs?c2=0") || { echo "ERREUR : $H est inaccessible" >&2; exit 1; }
  lines=$(printf '%s\n' "$raw" | sed -e '1s/^[0-9]*}1[0-9]*}1//' -e '$s/}1$//')
fi

if [ $all -eq 1 ]; then
  printf '%s\n' "$lines"
else
  printf '%s\n' "$lines" | grep -Ev 'RSL: (SENSOR|STATE) = ' | tail -n "$n"
fi
