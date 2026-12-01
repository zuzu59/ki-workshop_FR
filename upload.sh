#!/bin/sh
# upload.sh – Spot-App in den lokalen Emulator bauen oder Dateien aufs gPlug laden.
#   ./upload.sh [app/spot.be [app/autoexec.be]]
#   ./upload.sh --no-restart app/spot.be       (nur gPlug)
# Gerät: GPLUG oder .gplug (IP/Hostname). Ohne Adresse wird localhost:8080 verwendet.
set -eu

root=$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)
cd "$root"
dev="${GPLUG:-}"
[ -n "$dev" ] || { [ ! -f .gplug ] || dev=$(tr -d ' \r\n' < .gplug); }
local=0
case "$dev" in
  ""|localhost:8080|http://localhost:8080|127.0.0.1:8080|http://127.0.0.1:8080)
    local=1; H=${EMU_URL:-http://localhost:8080} ;;
  http://*) H=$dev ;;
  *) H="http://$dev" ;;
esac

restart=1
if [ "${1:-}" = "--no-restart" ]; then restart=0; shift; fi

if [ "$local" -eq 1 ]; then
  [ "$restart" -eq 1 ] || { echo "FEHLER: --no-restart n’est pas disponible avec l’émulateur, qui recharge l’application après compilation." >&2; exit 2; }
  spot=
  autoexec=
  if [ "$#" -eq 0 ]; then
    spot=app/spot.be
  else
    for f in "$@"; do
      [ -f "$f" ] || { echo "ERREUR : fichier introuvable : $f" >&2; exit 1; }
      case "$(basename "$f")" in
        spot.be) [ -z "$spot" ] || { echo "ERREUR : plusieurs fichiers spot.be fournis" >&2; exit 2; }; spot=$f ;;
        autoexec.be) [ -z "$autoexec" ] || { echo "ERREUR : plusieurs fichiers autoexec.be fournis" >&2; exit 2; }; autoexec=$f ;;
        *) echo "ERREUR : pour l’émulateur, seuls spot.be et autoexec.be sont acceptés (reçu : $f)" >&2; exit 2 ;;
      esac
    done
  fi
  [ -n "$spot" ] || { echo "ERREUR : app/spot.be est requis pour construire l’application" >&2; exit 2; }
  case "$(basename "$spot")" in
    persist.be|path.be|webserver.be|desktop_harness.be)
      echo "ERREUR : $spot est un stub Desktop et ne doit pas être envoyé sur le gPlug" >&2; exit 1 ;;
  esac
  rm -rf .tmp_build/spot-src
  mkdir -p .tmp_build/spot-src
  cp "$spot" .tmp_build/spot-src/main.be
  echo "Émulateur : compilation de $spot (app/steps/ et app/autoexec.be ne sont pas inclus)."
  if [ -n "$autoexec" ]; then
    echo "Émulateur : $autoexec est accepté pour préserver l’invocation documentée ; le démarrage de l’émulateur charge directement spot.be."
  fi
  result=$(curl -fsS -m 240 -X POST "$H/emu/api/build") || {
    echo "ERREUR : demande de compilation impossible via $H/emu/api/build" >&2
    echo "Vérifiez que ./docker-run.sh a démarré l’émulateur avec OpenCode." >&2
    exit 1
  }
  printf '%s' "$result" | grep -q '"ok"[[:space:]]*:[[:space:]]*true' || {
    echo "ERREUR : compilation ou chargement échoué dans l’émulateur : $result" >&2
    ./log.sh -a >&2 || true
    exit 1
  }
  state=$(curl -fsS -m 5 "$H/emu/api/state") || {
    echo "ERREUR : émulateur inaccessible à $H" >&2; exit 1;
  }
  printf '%s' "$state" | grep -q '"load_ok"[[:space:]]*:[[:space:]]*true' || {
    echo "FEHLER: l’émulateur n’a pas chargé l’application. État : $state" >&2; exit 1;
  }
  echo "OK  Application chargée dans l’émulateur ($H)"
  exit 0
fi

[ "$#" -gt 0 ] || { echo "Usage : $0 [--no-restart] <fichier> [...]" >&2; exit 2; }
for f in "$@"; do
  [ -f "$f" ] || { echo "ERREUR : fichier introuvable : $f" >&2; exit 1; }
  case "$(basename "$f")" in
    persist.be|path.be|webserver.be|desktop_harness.be)
      echo "ERREUR : $f est un stub Desktop et ne doit pas être envoyé sur le gPlug" >&2; exit 1 ;;
  esac
done

# Upload-Modus Datei (nach jedem Neustart nötig, sonst wird der Upload als Firmware behandelt)
curl -s -m 10 -o /dev/null "$H/ufsd" || { echo "FEHLER: $H nicht erreichbar" >&2; exit 1; }
for f in "$@"; do
  name=$(basename "$f")
  code=$(curl -s -m 30 -o /dev/null -w '%{http_code}' -F "ufsu=@$f" "$H/ufsu")
  [ "$code" = "200" ] || { echo "ERREUR : envoi de $name, réponse HTTP $code" >&2; exit 1; }
  want=$(wc -c < "$f" | tr -d ' ')
  got=$(curl -s -m 10 -G "$H/cm" \
    --data-urlencode "cmnd=Br var f=open(\"/$name\") var n=f.size() f.close() return n" \
    | sed -n 's/.*"Br":"\([0-9]*\)".*/\1/p')
  [ "$got" = "$want" ] || { echo "FEHLER: $name auf Gerät $got Byte, lokal $want Byte" >&2; exit 1; }
  echo "OK  /$name ($want Byte)"
done

if [ "$restart" -eq 1 ]; then
  curl -s -m 15 -o /dev/null "$H/cm?cmnd=BrRestart"
  echo "OK  BrRestart – jetzt ./log.sh lesen"
  sleep 12
  heap=$(curl -s -m 10 -G "$H/cm" --data-urlencode 'cmnd=Br tasmota.gc() return tasmota.memory("heap_free")' \
    | sed -n 's/.*"Br":"\([0-9]*\)".*/\1/p')
  if [ -n "$heap" ] && [ "$heap" -lt "${MIN_HEAP:-100}" ]; then
    echo "!!  heap_free ${heap} kB < ${MIN_HEAP:-100} kB: Gerät wird neu gestartet (Restart 1), ca. 20 s"
    curl -s -m 10 -o /dev/null "$H/cm?cmnd=Restart%201"
    sleep 12
    i=0
    until curl -s -m 3 -o /dev/null "$H/cm?cmnd=Status%2011"; do
      i=$((i + 1)); [ $i -ge 20 ] && { echo "FEHLER: Gerät nach Neustart nicht erreichbar" >&2; exit 1; }
      sleep 2
    done
    sleep 12
    heap=$(curl -s -m 10 -G "$H/cm" --data-urlencode 'cmnd=Br tasmota.gc() return tasmota.memory("heap_free")' \
      | sed -n 's/.*"Br":"\([0-9]*\)".*/\1/p')
    echo "OK  Neustart fertig, heap_free ${heap} kB – ./log.sh lesen"
  else
    echo "OK  heap_free ${heap} kB"
  fi
fi
