# Architecture technique — atelier gPlug « Prix spot »

## 1. Objet et périmètre

Ce dépôt contient une application Berry pour le gPlug (Tasmota 15.3.0+, ESP32-C3), ainsi que l’environnement de développement et l’émulateur utilisés pendant l’atelier. L’application récupère les prix d’injection publiés par BKW, mesure l’énergie injectée par quarts d’heure, estime la rémunération correspondante et présente ces informations dans la WebUI Tasmota.

Le dépôt sert aussi de support pédagogique : le point de départ est volontairement incomplet et les participantes et participants le font évoluer par petites étapes avec un agent de codage. L’émulateur permet de compiler et d’essayer ces changements sans appareil physique. Le chemin de téléversement vers un gPlug réel reste disponible.

Cette documentation décrit l’état présent du dépôt, pas un comportement théorique. En particulier, `app/spot.be` est actuellement le starter de l’étape 0 : le pipeline énergie/rémunération existe déjà, mais le graphique principal n’affiche que le prix et le repère « maintenant ». Les étapes suivantes sont des exemples de référence, pas l’application active.

## 2. Vue d’ensemble

```text
                         ┌──────────────────────────────────────────┐
                         │ Hôte Linux / Windows                     │
                         │ docker-run.sh / docker-run.ps1           │
                         └────────────────────┬─────────────────────┘
                                              │ Docker Compose
                  ┌───────────────────────────┴──────────────────────────┐
                  │                                                      │
       ┌──────────▼──────────┐                              ┌────────────▼─────────┐
       │ OpenCode             │ HTTP : emulator:8080         │ emulator             │
       │ agent + outils       ├─────────────────────────────►│ HTTP + Berry 15.3    │
       │ pas de Docker socket │                              │ mocks Tasmota        │
       └──────────┬──────────┘                              └────────────┬─────────┘
                  │ volume du projet                                    │
                  └──────────────────────┬──────────────────────────────┘
                                         │
                               app/spot.be (source active)
                                         │
                     ┌───────────────────┴────────────────────┐
                     │                                        │
              build émulateur                         upload matériel
              HTTP + Berry compiler                   /ufsd, /ufsu, BrRestart
                                                       vers le gPlug physique
```

Le même dossier projet est monté dans les conteneurs. Depuis l’hôte, l’émulateur se trouve par défaut à `http://localhost:8080`; depuis OpenCode, son nom DNS Compose est `http://emulator:8080`. OpenCode n’a besoin ni du client Docker ni du socket Docker : il demande le build à l’émulateur par HTTP.

## 3. Composants du dépôt

| Chemin | Responsabilité | À envoyer sur le gPlug ? |
|---|---|---:|
| `app/spot.be` | Application Berry active | Oui |
| `app/autoexec.be` | Lanceur Tasmota : `load("spot")` | Si le démarrage automatique doit être installé/actualisé |
| `app/steps/spot_0.be` à `app/steps/spot_5.be` | Instantanés pédagogiques des étapes | Non, sauf si l’un d’eux est copié manuellement comme `app/spot.be` |
| `app/desktop_harness.be` | Banc de test Berry sur ordinateur | Non |
| `app/persist.be`, `app/path.be`, `app/webserver.be` | Stubs locaux pour le banc de test | Non |
| `emulator/` | Serveur HTTP, runner Berry, compilation et interface de l’émulateur | Non |
| `emulator/mock/` | Implémentations partielles des API Tasmota requises pour l’émulateur | Non |
| `build.sh`, `upload.sh`, `brcmd.sh`, `log.sh` | Compilation, transfert et diagnostics | Non |
| `docker-compose.yml`, `docker/`, `Dockerfile` | Services et images de développement | Non |
| `tools/make_steps.py` | Outil de préparation des versions pédagogiques | Non |
| `reference/` | Exemples JSON de compteurs | Non |
| `README*`, `EXERCISES*`, `RUNBOOK*`, `SETUP*`, `WINDOWS_POWERSHELL*`, `AGENTS*` | Installation, exercices, consignes de travail et exploitation | Non |
| `docs/` | Site statique, illustrations, diapositives et PDF des exercices | Non |

Les fichiers de `build/`, `.tmp_build/`, `emulator/fs/` et `emulator/fs-*/` sont des artefacts ou des données simulées générés localement. Ils sont ignorés par Git. `tools/make_steps.py --write` réécrit `app/spot.be` : cet outil est destiné à la préparation de l’atelier, pas au cycle quotidien de développement.

## 4. Application Berry

### 4.1 Démarrage et cycle de vie

`app/autoexec.be` charge le module `spot`. L’application construit une instance `SpotApp`, l’enregistre comme driver Tasmota et déclare les commandes `SpotPrices`, `SpotFetch`, `SpotTick` et `SpotStatus`.

Le chargement répété de `spot` pendant le développement commence par retirer l’ancien driver ainsi que les crons et minuteries identifiés (`spot_q`, `spot_h`, `spot_t`, `spot_f`). Cette étape évite les doubles callbacks après `load("spot")`. Les commandes sont ensuite reliées à l’instance courante.

À l’initialisation, l’application restaure uniquement le dernier état de compteur et son horodatage via `persist`; les tableaux de prix et d’énergie ne sont pas restaurés comme un historique durable. Les prix sont récupérés ou simulés, les mesures restent dans des tampons en mémoire, et les totaux quotidiens sont archivés en CSV au changement de jour.

### 4.2 Configuration et temps

La configuration par défaut, dans `spot_cfg` de `app/spot.be`, utilise :

- `sim: true` : compteur solaire simulé au lieu du compteur lu dans les capteurs Tasmota ;
- `meter_path: ["z", "Eo"]` : chemin JSON utilisé lorsque la simulation applicative est désactivée ;
- l’API BKW `https://api.bkw.ch/api/dyntariffs/v1/Tariffs/energyreturn` ;
- `sim_tick: 15` minutes, `days: 4`, répertoire CSV `/`, fichier de téléchargement `/spot_dl.json` et seuil de heap HTTPS de 70 kB.

Les calculs de l’application utilisent l’heure locale Tasmota. Un jour est identifié par sa minuit locale et un slot par quart d’heure. BKW fournit des horodatages UTC : chaque valeur est convertie individuellement en date et slot locaux, ce qui évite d’appliquer un décalage fixe aux transitions d’heure d’été/hiver. La configuration Tasmota doit donc gérer correctement l’heure d’été (`Timezone 99`, règles suisses CET/CEST) ; sinon la WebUI signale le fuseau fixe.

Les slots sont numérotés de 0 à 99 afin de pouvoir représenter les journées DST de 23 ou 25 heures (92 ou 100 quarts d’heure). Le graphique de l’étape 0 est toutefois dimensionné à 96 valeurs ; les slots excédentaires d’une journée de 25 heures ne sont pas affichés dans ce graphique.

`sim_tick` différent de 15 active le mode accéléré : chaque callback simulateur fait avancer l’heure de l’application au prochain quart d’heure. Ce temps accéléré est distinct de l’horloge de l’émulateur, qui possède également son propre contrôle de vitesse.

### 4.3 Représentation des données

`SpotStore` est un tampon circulaire fixe de quatre jours (valeur par défaut), avec un tableau de clés de jours et deux buffers compacts de bytes : un pour les prix, un pour l’énergie. Chaque slot occupe deux octets. `0x7FFF` signifie « aucune valeur ».

- Prix : entier en unités de 1/10 000 CHF/kWh ; l’affichage en Rp/kWh divise cette valeur par 100.
- Énergie : entier en centièmes de kWh (0,01 kWh).
- Rémunération : accumulation du produit prix × énergie, convertie ensuite en CHF ; un prix négatif produit une rémunération négative.

Une nouvelle date prend la place de la clé de jour la plus ancienne et efface ses slots. Les lectures de longues séries calculent d’abord l’offset du jour et accèdent ensuite directement au buffer : cela réduit le coût CPU sur le C3.

`SpotApp.day_sums()` produit énergie totale, rémunération et nombre de slots avec mesure. Un slot d’énergie reste compté même si son prix manque ; dans ce cas il ne contribue pas au total de rémunération. Le total du jour courant est mis en cache, puis invalidé par `data_changed()` quand prix ou énergie changent.

### 4.4 Prix BKW — F1

Les tâches planifiées sont un callback de quart d’heure et un callback horaire à la minute 5. Une notification réseau programme aussi des essais toutes les deux secondes pour attendre que NTP fournisse une heure valide après un démarrage à froid. Le prix n’est téléchargé que si un slot utile manque : prix actuel, prix dans six heures, ou prix du lendemain vers midi après 17 h (BKW publie généralement le jour suivant en fin d’après-midi).

Avant HTTPS, l’application déclenche le garbage collector et vérifie le heap disponible. Si le seuil configuré n’est pas atteint, le téléchargement est sauté plutôt que de risquer un crash pendant l’allocation TLS. La réponse HTTP est écrite dans `/spot_dl.json` au lieu d’être gardée intégralement en RAM. Le parseur lit ensuite des blocs de 2048 octets avec `readbytes`, conserve la fin incomplète entre blocs et extrait les champs `start_timestamp` et `value` sans `json.load`.

En mode simulation, les prix manquants sont complétés pour que l’interface reste utile hors réseau : prix synthétiques proches du profil réel, données de jours précédents et creux négatif autour de midi. `SpotFetch file` permet de parser `/bkw.json` pour un scénario hors ligne.

### 4.5 Énergie — F2

En mode par défaut `sim: true`, `SpotApp` utilise son propre compteur synthétique : courbe solaire de puissance `Po`, accumulation des kWh, historique de jours précédents et remplissage des slots antérieurs au démarrage. La simulation du compteur de l’émulateur et son panneau de réglage ne sont utilisés par cette application que si `spot_cfg["sim"]` est désactivé.

En mode réel, l’application lit `tasmota.read_sensors()`, parcourt le chemin `meter_path` et interprète sa valeur comme un compteur cumulatif en kWh. Un relevé absent ou nul est traité comme indisponible. À chaque quart d’heure, elle calcule la différence avec le relevé précédent, la ramène à 0,01 kWh, borne les valeurs anormales et l’associe au slot qui vient de se terminer. Le compteur et son horodatage sont sauvegardés dans `persist`.

Au changement de jour, le callback ferme la journée précédente : calcul des totaux, ajout d’une ligne à `spot_YYYY-MM.csv` et conservation des deux fichiers mensuels les plus récents. L’écriture CSV est volontairement peu fréquente pour limiter l’usure de la flash.

### 4.6 Commandes et télémétrie — F4/F5

- `SpotPrices` renvoie les prix à venir agrégés par heure ; `SpotPrices 15` renvoie les valeurs au quart d’heure (jusqu’à 40 valeurs, soit dix heures).
- `SpotFetch` demande un téléchargement différé par timer pour éviter de faire l’HTTPS dans un handler de commande Berry imbriqué ; résultat consultable avec `SpotStatus` et dans le journal. `SpotFetch file` lit le fichier `/bkw.json`.
- `SpotTick` exécute le callback de mesure manuellement.
- `SpotStatus` expose simulation, compteur, heure, dernier téléchargement, avertissement de fuseau, heap et occupation des jours du tampon.

`json_append()` ajoute un objet `Spot` à la télémétrie Tasmota (`Price`, `EnergyToday`, `RevenueToday`, et `Po` en simulation). L’extension des intégrations supplémentaires est indiquée dans le code, mais n’est pas implémentée dans le starter.

### 4.7 WebUI et SVG — F3

Le bloc capteurs Tasmota est rafraîchi par AJAX environ toutes les 2,3 secondes. Générer tout le graphique dans ce callback coûterait environ 1,2 seconde Berry à chaque rafraîchissement et a déjà posé un problème de charge sur gPlug. L’application sépare donc la page en deux flux :

1. `web_sensor()` envoie les valeurs résumées, le marqueur `#spotchart` portant `data-v`, la légende et le pied de page ;
2. la route GET `/spot.svg` génère le graphique SVG à la demande.

Le script de curseur est rendu en dehors de la partie remplacée par AJAX. Il observe les rafraîchissements, remet le SVG dans le placeholder et ne recharge `/spot.svg` que si `data-v` (génération des données) a changé. Les listes de valeurs SVG sont écrites par petits blocs avec `tasmota.web_send` ; aucune grande chaîne complète n’est construite en mémoire. La courbe active est une ligne de prix et un repère vertical « maintenant », avec axe de prix à droite.

Les principaux points d’extension commentés dans `app/spot.be` sont `chart_curves()`, `value_range()`, `nice_range()`, `y_scale()`, `send_polyline()`, les axes et les attributs de données SVG. Les étapes ajoutent notamment barres d’énergie, mise en évidence des prix négatifs, vue multi-jours/horaires et graphique de rémunération. Respecter les conventions SVG et les limites d’axes définies dans `AGENTS.md`.

## 5. Émulateur Tasmota/Berry

### 5.1 Processus et démarrage

`emulator/server.py` est le serveur HTTP Python. Il héberge une page Tasmota simplifiée, le panneau français `/emu`, les API de contrôle et un unique processus Berry. Les requêtes Berry sont sérialisées par un verrou : il n’y a qu’une application et un ordre d’exécution à la fois.

Au démarrage, le serveur vide l’état simulé, arrête tout processus Berry et annonce que l’émulateur est vide. Les sources du dépôt et les répertoires de build ne sont pas effacés. Les données du système de fichiers simulé sont isolées dans `emulator/fs/` pour le build standard, ou `emulator/fs-<build>/` pour un autre répertoire de build.

`emulator/runner.be` charge les mocks, règle l’horloge et le filesystem virtuel, puis charge `build/autoexec.be` comme une application Tasmota. Il distribue commandes, callback capteur, pages web, timers/cron simulés et états. Le protocole entre Python et Berry utilise une requête JSON par ligne sur stdin/stdout : `\x01` préfixe une réponse JSON ; `\x02FETCH ` annonce une requête HTTP initiée par `webclient`, dont Python renvoie le résultat au processus Berry.

Le panneau `/emu` contrôle l’heure, la vitesse, le compteur simulé, le mode BKW, les commandes, le redémarrage, l’effacement et l’inspection des journaux/fichiers. « Vider » appelle `POST /emu/api/vider` : le processus Berry s’arrête, l’état et les fichiers simulés sont effacés, mais ni les sources ni le build ne le sont.

### 5.2 Routes HTTP principales

| Route | Fonction |
|---|---|
| `/` | Page d’accueil Tasmota simplifiée ; récupère le bloc capteurs via `/?m=1` |
| `/cm?cmnd=…` | Exécute une commande comme l’endpoint Tasmota simulé ; les expressions Berry passent dans la forme `Br …` |
| `/emu` | Panneau de contrôle en français |
| `/emu/api/state` | État de l’émulateur, application, heap simulé et `load_ok` ; utilisé comme healthcheck Compose |
| `/emu/api/gen` | Génération de l’application et heure utilisée pour actualiser la page |
| `/emu/api/log?seit=N` | Journaux JSON après le numéro `N` ; avec `format=text`, flux texte pour `log.sh` |
| `/emu/api/files`, `/emu/fs/<nom>` | Liste et accès aux fichiers simulés |
| `POST /emu/api/build` | Lance `build.sh` à l’intérieur du conteneur émulateur |
| `POST /emu/api/laden` | Signale au serveur le build produit et déclenche/reporte le rechargement |
| `POST /emu/api/vider` | Arrête Berry et vide l’état simulé |
| `POST /emu/api/restart`, `/reset`, `/cmd`, `/meter`, `/bkw`, `/speed`, `/advance` | Commandes de contrôle destinées au panneau |
| `/spot.svg` | Route enregistrée par l’application Berry, pas une route statique du serveur Python |

Les erreurs de compilation sont remappées par `emulator/quelle.py` vers les fichiers source grâce aux marqueurs `#@@` injectés par le build.

### 5.3 Mocks et limites

`emulator/mock/emu.be` reproduit les API Tasmota utilisées par l’application : horloge locale/UTC, crons et timers, capteurs/compteur, filesystem virtuel, drivers, commandes, webserver, webclient et scénarios BKW. Les modules `persist`, `path`, `webserver` et `mqtt` ont leurs propres fichiers de mock.

Le mode BKW peut fournir une fixture synthétique, proxifier une requête vers BKW ou simuler une erreur. `BKW_MODE=auto` choisit fixture ou proxy en fonction de la proximité de l’heure réelle, de la vitesse de l’horloge et des sauts temporels. La fixture génère un profil de quarts d’heure au format de l’API ; le mode proxy fait transiter la requête `webclient` par le serveur Python.

L’émulateur n’est pas une preuve de compatibilité matérielle. Les mocks sont partiels ; certaines API comme `urlfetch` et certains comportements Tasmota ne sont pas reproduits. Le Berry de bureau est en 64 bits, les mesures de heap sont virtuelles et ne prédisent pas la mémoire libre du C3. Toute validation finale d’interface et de mémoire doit tenir compte du gPlug réel, sans exécuter les commandes interdites listées dans `AGENTS.md`.

## 6. Compilation et déploiement

### 6.1 Build de l’émulateur

Le chemin normal depuis OpenCode est `./upload.sh app/spot.be` :

1. Sans cible `.gplug`/`GPLUG`, `upload.sh` sélectionne l’émulateur local (`EMU_URL`, sinon `http://localhost:8080`).
2. Le script recrée `.tmp_build/spot-src/` et copie uniquement `app/spot.be` sous le nom `main.be`. Il refuse les stubs Desktop et les autres fichiers. `app/autoexec.be` peut être accepté comme argument documenté, mais n’est pas compilé ni copié pour l’émulateur ; les fichiers de `app/steps/` ne sont jamais inclus.
3. Il envoie `POST /emu/api/build`. `emulator/server.py` exécute `bash build.sh .tmp_build/spot-src build` dans son conteneur.
4. `build.sh` assemble les modules Berry alphabétiquement, place `main.be` en dernier, copie les éventuels fichiers non-Berry, détecte plusieurs erreurs courantes et des API qui ne sont pas disponibles sur l’appareil, puis lance le compilateur Berry de Tasmota 15.3 contre les mocks.
5. Le build produit `build/autoexec.be` et `build/gplug.tapp`. Le `.tapp` est un ZIP sans compression contenant `autoexec.be` et les autres fichiers du build. `build.sh` signale le build à `/emu/api/laden` si un émulateur correspondant est accessible.
6. `upload.sh` contrôle la réponse du build puis `GET /emu/api/state` et exige `load_ok: true`.

L’absence d’émulateur correspondant ne rend pas nécessairement `build.sh` seul fatal ; c’est pourquoi, dans le flux upload, la vérification `load_ok` est indispensable. `upload.sh --no-restart` n’est pas disponible pour l’émulateur : celui-ci recharge l’application après le build.

### 6.2 gPlug physique

Une adresse dans la variable `GPLUG` ou dans `.gplug` sélectionne l’appareil physique ; sans adresse, les scripts utilisent l’émulateur local. Sur le matériel, `app/autoexec.be` sert de lanceur Berry, et `app/spot.be` est l’application chargée par `load("spot")`.

La branche matérielle de `upload.sh` utilise l’upload Tasmota (`/ufsd`, puis `/ufsu`), vérifie la taille des fichiers déposés, puis envoie `BrRestart` sauf avec `--no-restart`. Après redémarrage, elle contrôle le heap ; si celui-ci est sous `MIN_HEAP` (100 kB par défaut), le script peut redémarrer le système et refaire le contrôle. Après chaque upload matériel, consulter `./log.sh` et vérifier les résultats avec `./brcmd.sh` selon les procédures de `AGENTS.md`.

`brcmd.sh` envoie une expression Berry via `/cm?cmnd=Br …`. Sa liste de mots interdits est une protection contre les erreurs de manipulation, pas une barrière de sécurité. Ne pas contourner cette liste. `log.sh` lit les journaux texte de l’émulateur ou la console Tasmota (`/cs?c2=0`) ; par défaut, il filtre la télémétrie répétitive.

## 7. Environnement Docker et OpenCode

`docker-compose.yml` définit trois services :

- **`emulator`** : serveur HTTP et runtime Berry, port hôte `${EMU_PORT:-8080}`, endpoint de santé `/emu/api/state`, timezone `Europe/Zurich` ; reçoit le projet monté et utilise `.tmp_build/spot-src`/`build`.
- **`tools`** : image de compilation avec Berry et Python, même bind mount du projet ; utile pour les tâches de build/debug depuis un shell, mais le flux `upload.sh` depuis OpenCode passe par HTTP.
- **`opencode`** : agent dans le répertoire `/work`, même bind mount, accès réseau à `http://emulator:8080` et volume nommé `gplug-workshop-data` pour les données persistantes OpenCode. Aucun socket Docker n’est monté.

`docker/Dockerfile.emulator` compile le Berry provenant de Tasmota v15.3.0, puis le place dans une image Python 3.12 pour le serveur et le build. `docker/Dockerfile.opencode` ajoute Node 22, Playwright, MCP et Chromium à l’image OpenCode choisie. `docker-run.sh` et `docker-run.ps1` sélectionnent l’image atelier ou de base, préparent le volume, construisent le surcouche OpenCode, démarrent l’émulateur et ouvrent OpenCode. `docker-run-zf.sh` est un lanceur historique direct avec des montages spécifiques, pas le chemin Compose principal. Le `Dockerfile` racine sert à construire l’image OpenCode standalone.

`opencode.playwright.json` configure l’outil MCP de navigateur pour l’inspection visuelle de l’interface ; ce n’est pas le navigateur du firmware Tasmota. Les paramètres ou jetons de fournisseur LLM ne doivent pas être copiés dans cette documentation ni dans un commit.

**Sécurité réseau :** le serveur de l’émulateur n’authentifie pas ses routes de commande et il est publié par Compose sur le port configuré. Ne pas le rendre accessible à un réseau non fiable. La configuration Compose définit également `NODE_TLS_REJECT_UNAUTHORIZED=0` pour Node dans le conteneur OpenCode ; cette option désactive la validation des certificats TLS côté Node et doit être considérée comme une concession de l’environnement atelier, pas comme une configuration de production.

## 8. Tests et validation

Il n’existe pas de suite générale de tests unitaires. Les vérifications sont complémentaires :

1. **Banc Berry local** — `cd app && berry desktop_harness.be`. Le harness crée le scénario simulé, appelle les commandes, produit le HTML/SVG et vérifie notamment la rétention CSV et le rejet d’un fetch lorsque le heap simulé est trop faible ; résultat attendu : `HARNESS OK`. Il utilise des stubs de bureau, pas le runtime ESP32. Selon le scénario, il faut fournir `app/bkw.json`.
2. **Compilation Tasmota** — via `./upload.sh app/spot.be` ou `build.sh` dans le service `tools`. Cela vérifie la compilation avec le compilateur Berry ciblé et les globals mockés.
3. **Intégration émulateur** — l’upload vérifie `load_ok`; le panneau `/emu` expose l’état, commandes, journaux et fichiers. Vérifier la page `/`, le bloc capteurs et `/spot.svg` après chargement.
4. **Validation matérielle** — seulement sur un gPlug disponible : vérifier les logs, les prix, les mesures et le heap après upload. Une réussite dans l’émulateur ne remplace pas cette étape.
5. **Documentation et changements** — `git diff --check`; ne pas ajouter `.gplug`, secrets, fichiers JSON de réponse BKW, artefacts de build, captures temporaires ni modifications involontaires de `app/steps/`.

## 9. Contraintes de conception et limites à préserver

- Berry bloque le firmware : un callback doit rester court (objectif <50 ms). Découper le travail long avec `tasmota.set_timer` ; ne pas attendre ou boucler longtemps.
- La mémoire libre sur le gPlug est limitée. Collecter le garbage avant les opérations TLS, surveiller le heap et éviter les grosses listes/chaînes. Pour les fichiers, préférer `readbytes()` ou `readline()` ; `f.read(n)` peut consommer du heap de façon disproportionnée sur Tasmota 15.3.
- Ne pas parser la réponse BKW entière avec `json.load` et ne pas conserver toute la réponse HTTP en RAM : transfert vers fichier puis parse incrémental.
- Les callbacks qui envoient le WebUI doivent respecter la séparation entre `web_sensor()`, `/spot.svg` et les helpers autorisés ; ne pas insérer de scripts dans le bloc capteurs AJAX.
- Respecter le mode strict Berry : déclarer les globals et les membres de classe ; conserver les identifiants fixes de cron/timer pour que `load("spot")` ne multiplie pas les enregistrements.
- Limiter les écritures flash : CSV au changement de jour, rotation courte ; les données détaillées en mémoire ne sont pas un stockage historique persistant.
- Le mock et l’émulateur n’implémentent qu’un sous-ensemble de l’API Tasmota. Toute API non documentée dans `TASMOTA_BERRY_API.md` ou absente des sources ne doit pas être supposée disponible sur l’appareil.
- Le starter et les snapshots sont distincts : l’exercice demande de faire évoluer le fichier actif par petits changements. Ne pas copier automatiquement une étape de référence sur le travail en cours.

## 10. Documentation associée

- `README_FR.md` / `README.md` : présentation et démarrage rapide.
- `EXERCISES_FR.md` / `EXERCISES.md` : déroulé pédagogique et critères d’acceptation des étapes.
- `RUNBOOK_FR.md` / `RUNBOOK.md` : préparation d’une session et installation sur site.
- `SETUP_OPENCODE_FR.md` / `SETUP_OPENCODE.md` : modèles et fournisseur LLM.
- `SETUP_OHNE_KI_FR.md` / `SETUP_OHNE_KI.md` : travail sans agent IA.
- `WINDOWS_POWERSHELL_FR.md` / `WINDOWS_POWERSHELL.md` : procédures Windows.
- `TASMOTA_BERRY_API_FR.md` / `TASMOTA_BERRY_API.md` : contrat d’API et contraintes Berry/Tasmota.
- `AGENTS_FR.md` / `AGENTS.md` : règles de sécurité et de contribution pour les agents.
- `PROMPT.md` / `PROMPT2.md` : prompts de travail pour les missions d’intégration.

Les fichiers en français et en allemand sont des documents parallèles destinés aux participantes et participants ; lors d’un changement de procédure, vérifier si les deux versions et le site/PDF correspondant doivent être actualisés.