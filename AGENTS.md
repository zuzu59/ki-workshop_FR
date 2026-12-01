# AGENTS.md – Regeln für den Coding-Agenten

Projekt: Berry-App `app/spot.be` für den gPlug (Tasmota 15.3.0+, ESP32-C3). Holt BKW-Einspeisepreise,
misst ¼-h-Energie, zeigt Chart in der Tasmota-WebUI. Am Workshop erweitert ihr den Starter in
**kleinen Schritten** (`EXERCISES.md`) zur Referenz-App, keine neue App.

**Nur im Projektordner arbeiten.** Dateien und Ordner ausserhalb des Projekt-Wurzelordners (der Ordner
mit dieser `AGENTS.md`) weder lesen noch schreiben, auch nicht über Shell-Befehle: keine absoluten
Pfade ausserhalb, kein `..` aus dem Projekt hinaus, kein `~`, keine Umgebungs- oder Konfigurationsdateien
des Notebooks. Temporäre Dateien im Projektordner anlegen. Braucht eine Aufgabe etwas von ausserhalb:
anhalten und den Menschen fragen.

## 1. Zuerst lesen

Vor der ersten Änderung lesen, nicht raten:

- `TASMOTA_BERRY_API.md` – die Tasmota-Berry-API. **Nur** Funktionen verwenden, die dort, in
  `app/spot.be` oder in der Berry-Sprachreferenz
  (<https://tasmota.github.io/docs/_media/BERRY_LANGUAGE_REFERENCE.txt>) stehen. Fehlt etwas: sagen,
  nicht erfinden.
- `app/spot.be` – bestehender Code. Ergänzungen an den Kommentaren `# ERWEITERUNGSPUNKT` einhängen.
- `EXERCISES.md` – Aufgabe, Vorgaben und Prüfschritte der Übung.

## 2. Dateien

| Datei | Zweck | Aufs Gerät? |
|---|---|---|
| `app/spot.be` | die App | ja |
| `app/autoexec.be` | lädt `spot` beim Start und bei `BrRestart` | ja, nur bei Bedarf |
| `app/desktop_harness.be`, `app/persist.be`, `app/path.be`, `app/webserver.be` | Desktop-Test, Stubs | **nie** |
| `reference/` | `read_sensors`-Beispiele (Zähler-Pfad) | nein |
| `app/steps/spot_N.be` | fertiger Stand nach Schritt N; nicht ändern, nur der Mensch kopiert einen davon nach `app/spot.be` | nein (nur als `app/spot.be`) |
| `tools/make_steps.py` | Vorbereitung der Kursleitung; nie mit `--write` aufrufen (überschreibt `app/spot.be`) | nein |

## 3. Werkzeuge (Emulator oder Gerät)

Ohne Adresse in `.gplug` oder `$GPLUG` verwenden die Skripte den Emulator. Auf dem Host gilt `http://localhost:8080`, in OpenCode setzt Compose `EMU_URL=http://emulator:8080`. `./docker-run.sh` bzw. `docker-run.ps1` startet OpenCode und Emulator im selben Compose-Projekt; im OpenCode-Container gibt es weder Docker-CLI noch Docker-Socket. `upload.sh` fordert den Build per HTTP beim Emulator an. Emulator einzeln vom Host starten: `docker compose up -d emulator`. Beim Start sind Berry und das simulierte Dateisystem leer. Tasmota-Seite: `http://localhost:8080/`, Bedienfeld (französisch): `http://localhost:8080/emu`. „Vider“ stoppt Berry und leert simulierte Dateien; Quellen und Builds bleiben erhalten. OpenCode stellt den MCP-Browser Playwright mit Chromium bereit; für den Emulator darin `http://emulator:8080/` verwenden (nicht `localhost`).
`localhost:8080` wählt ebenfalls den Emulator; jede andere Adresse bleibt ein physisches gPlug. Der angezeigte Heap im Emulator ist virtuell und bestätigt nicht den freien Speicher auf einem physischen gPlug. Mit dem Gerät **nur** über diese Skripte reden, kein direktes `curl` aufs Gerät.

| Skript | Wirkung |
|---|---|
| `./upload.sh [app/spot.be [app/autoexec.be]]` | ohne Geräteadresse: Spot-App mit Tasmota-Berry kompilieren und in den Emulator laden; mit Geräteadresse: Dateien hochladen und `BrRestart` |
| `./upload.sh --no-restart <datei>` | nur auf einem physischen Gerät hochladen |
| `./brcmd.sh '<berry>'` | Berry-Ausdruck ausführen, Resultat als JSON, z.B. `./brcmd.sh 'tasmota.cmd("SpotStatus")'` |
| `./log.sh [n]` | letzte n Konsolenzeilen (Standard 40, ohne SENSOR/STATE-Telemetrie), `-a` = alles |

Nützliche Prüfungen:

```sh
# Auf dem Host, wenn der Emulator einzeln laufen soll:
docker compose up -d emulator                  # Emulator: http://localhost:8080/ und /emu
# In OpenCode:
./upload.sh                                     # App per HTTP im Emulator bauen und laden
./log.sh                                        # letzte Logzeilen
./brcmd.sh 'tasmota.cmd("SpotStatus")'        # Zustand, Preise, Heap
./brcmd.sh 'tasmota.cmd("SpotPrices")'        # nächste 10 h
./brcmd.sh 'tasmota.gc()'                      # erst aufräumen, dann:
./brcmd.sh 'tasmota.memory("heap_free")'      # freier Heap in kB, soll > 100 bleiben
./brcmd.sh 'load("spot")'                     # App neu laden ohne Upload (erster Reload +20 kB, danach stabil)
```

## 4. Arbeitszyklus

1. Plan in 3–5 Sätzen nennen: Erweiterungspunkt, Datenquelle, erwartetes Resultat, Prüfschritt.
2. Kleine Änderung in `app/spot.be`.
3. Optional Desktop-Test: `cd app && berry desktop_harness.be` (braucht `app/bkw.json`, einmal holen mit
   `curl -s -o app/bkw.json https://api.bkw.ch/api/dyntariffs/v1/Tariffs/energyreturn`). Muss mit
   `HARNESS OK` enden.
4. `./upload.sh app/spot.be`, danach **immer** `./log.sh` lesen. Zeilen mit `BRY:` oder `SPOT:` und
   jede Fehlermeldung wörtlich auswerten.
5. Mit `./brcmd.sh` prüfen, ob das erwartete Resultat da ist. Heap prüfen.
6. Ergebnis kurz melden: was geändert, was geprüft, was offen. Der Mensch prüft selbst in der WebUI.

Schlägt ein Schritt zweimal gleich fehl: anhalten, Fehlermeldung zeigen, Mensch fragen.

## 5. Verboten auf dem Gerät

Nie ausführen, auch nicht über `tasmota.cmd(...)`: `Reset`, `Restart`, `BrRestart` (aus Berry heraus
stürzt das Gerät ab; Neustart der App nur via `./upload.sh` oder `load("spot")`), `Upgrade`, `OtaUrl`,
`Backlog`, WLAN- und Passwort-Kommandos (`Ssid`, `Password`, `WebPassword`, `Wifi…`), `Module`,
`Template`, `Gpio…`, `SetOption…`, `Script` (das gPlug-Script liest den Zähler), Dateien löschen
oder umbenennen ausser eigenen CSV-Testdateien. `brcmd.sh` sperrt die meisten davon; trotzdem selbst
einhalten. Unklar, ob ein Kommando harmlos ist: Mensch fragen.

## 6. Code-Regeln (Berry auf Tasmota)

- Berry blockiert Tasmota: kein Callback länger als 50 ms, kein Warten in Schleifen, lange Arbeit mit
  `tasmota.set_timer` aufteilen.
- `tasmota.web_send` nur in `web_sensor()`, im Handler `page_svg()` (`/spot.svg`) und den `send_*`-Helfern;
  `webserver.on` nur in `web_add_handler()`.
- Strict Mode: keine undeklarierten Globals lesen; Klassen-Member mit `var` deklarieren.
- RAM ist knapp (~110 kB frei): keine grossen Strings oder Listen aufbauen, HTML/SVG stückweise
  senden, BKW-Antwort nie mit `json.load` parsen.
- Heap im Blick behalten: beim Upload auf ein physisches gPlug meldet `upload.sh` `heap_free`; unter 100 kB startet es
  das Gerät selbst neu (jeder `BrRestart` kostet ~1 kB, nur ein Neustart gibt das zurück). Der Emulator-Heap ist virtuell. Fällt der
  Heap nach einer Änderung dauerhaft (gleiche Aktion mehrmals, `tasmota.gc()` davor), ist die
  Änderung schuld: Ursache suchen, nicht weiterbauen.
- Dateien nie mit `f.read(n)` blockweise lesen (leckt in Tasmota 15.3 ~1.5 × n Byte pro Durchlauf):
  `f.readbytes(n).asstring()` oder `f.readline()` verwenden, siehe `parse_file` in `spot.be`.
- Flash schonen: nicht öfter als nötig in Dateien schreiben (CSV einmal pro Tag bzw. Stunde).
- Jeder Callback-Body in `try ... except .. as e, m ... end`, Fehler mit `log("SPOT: ...", 2)`.
- Neue Commands mit `tasmota.add_cmd`, Crons mit fester Id, damit `load("spot")` nichts doppelt
  registriert.
- Chart: neue Kurven nur über `chart_curves()` + `send_polyline` bzw. `send_bars` (Abschnitt
  `F3  Chart`), keine eigene Zeichenschleife, kein `<script>` und keine Checkboxen im Sensorbereich
  (Tasmota ersetzt ihn per AJAX, Scripts darin laufen nicht).
- Achsen: erlaubt sind Preis rechts (Rp./kWh), **eine** Achse links für kWh (Schritt 1) und im
  Vergütungs-Chart eine Achse links für CHF (Schritt 4). Jede weitere Achse nur nach Rückfrage.
- Stil von `spot.be` übernehmen: deutsche Kommentare, kurze Methoden, keine Tricks.

## 7. Git

Funktionierende Stände sichern, wenn der Mensch zustimmt: ist der Projektordner ein git-Repo
(`.git` vorhanden), als kleinen Commit, sonst als Kopie `spot_schrittN.be` im Projektordner. Nie
`.gplug`, API-Keys oder `bkw.json` committen.
