# Mission : intégrer l’émulateur gPlug à `ki-workshop_FR`

## Objectif

Permettre de suivre et tester l’atelier Smart Energy en français avec l’émulateur local Tasmota/Berry, sans boîtier physique, tout en conservant le déploiement sur gPlug physique. L’émulateur est accessible sur `http://localhost:8080` depuis l’hôte et sur `http://emulator:8080` depuis les conteneurs du projet.

## Dépôts et limites

Le dépôt cible est `ki-workshop_FR`. Le dépôt source de l’émulateur se trouve dans `~/dev/glue-workshop-smart-energy` (à côté du dépôt cible dans `~/dev/`) et contient notamment `emulator/`, `docker/`, `docker-compose.yml` et `build.sh`. Vérifie ce chemin et examine les fichiers nécessaires ; ne conclus pas que les sources sont indisponibles simplement parce qu’elles ne figurent pas dans le dépôt cible.

Respecte les instructions `AGENTS.md` du dépôt cible concernant l’accès hors du projet. Si elles interdisent la lecture du dépôt source, arrête-toi et demande explicitement l’autorisation de lire les seuls fichiers nécessaires dans `~/dev/glue-workshop-smart-energy`. Ne modifie jamais le dépôt source. Ne copie aucun secret, identifiant ni fichier local sensible. Respecte les licences des composants copiés et conserve/complète les avis de copyright et liens d’origine nécessaires.

## Travail demandé

### 1. Examiner le dépôt cible et l’émulateur

- Lire les consignes du dépôt, `app/autoexec.be`, `app/spot.be`, `upload.sh`, `brcmd.sh`, `log.sh`, la configuration Docker existante et la documentation.
- Examiner dans le dépôt source le `build.sh`, les fichiers Docker, l’émulateur et les endpoints HTTP réellement exposés.
- Avant toute modification, résumer le plan, les points d’intégration et les contraintes ou informations manquantes.
- Préserver les modifications déjà présentes dans le dépôt cible, notamment `app/spot.be` et `app/steps/`. Ne remplace pas un travail de participant par une version de référence.

### 2. Intégrer l’infrastructure

- Intégrer dans le dépôt cible uniquement les fichiers nécessaires de l’émulateur (`emulator/`, le Dockerfile adapté, `build.sh` et les services requis de Compose). Le dépôt source reste inchangé.
- Fusionner avec la configuration existante sans supprimer ni casser les services et volumes utiles. Le flux OpenCode doit partager le réseau Compose avec l’émulateur ; démarrer OpenCode ne doit pas nécessiter de Docker imbriqué. Ne monte pas le socket Docker et ne rends pas le client Docker nécessaire dans OpenCode.
- Préserver les lanceurs hôte Linux et Windows, la sélection des images et variables déjà utilisées, ainsi que le volume persistant de données/sessions. Depuis OpenCode, utiliser `EMU_URL=http://emulator:8080` ; depuis l’hôte, utiliser `http://localhost:8080`.
- Ajouter à `.gitignore` les artefacts générés (`build/`, `.tmp_build/` et le système de fichiers simulé de l’émulateur).
- L’émulateur doit démarrer vide : aucun processus Berry et aucun fichier simulé restant d’une session précédente. Son panneau `/emu` est en français et son action « Vider » appelle `POST /emu/api/vider`, arrête Berry et efface l’état simulé, sans supprimer les sources ni les builds.
- Préserver les attributions MIT et les liens vers les dépôts d’origine ; ne jamais inclure de secrets.

### 3. Compiler et charger l’application dans l’émulateur

- Vérifier comment `build.sh` assemble les fichiers Berry, produit `build/autoexec.be` et `build/gplug.tapp`, puis charge le résultat via l’API de l’émulateur.
- En mode émulateur, préparer une source propre dans `.tmp_build/spot-src/` qui ne contient que l’application `app/spot.be`, copiée sous le nom `main.be`. Ne jamais inclure `app/steps/` ni compiler `app/autoexec.be` : ce dernier est le lanceur du gPlug physique, tandis que `build/autoexec.be` est généré par `build.sh`.
- Garder l’invocation documentée `./upload.sh app/spot.be app/autoexec.be` compatible si elle est utilisée : l’argument `app/autoexec.be` peut être accepté pour cette invocation, mais il ne doit pas être inclus dans la compilation de l’émulateur. Refuser explicitement les autres arguments non pris en charge.
- Depuis OpenCode, ne pas appeler `docker compose` pour compiler. `upload.sh` doit envoyer `POST /emu/api/build` à `${EMU_URL:-http://localhost:8080}` ; l’émulateur exécute alors `build.sh` dans son propre conteneur, avec Berry/Tasmota 15.3, et le build charge l’application via `POST /emu/api/laden`. Vérifier la réponse de compilation puis `/emu/api/state` et `load_ok`.
- Ne modifier `app/spot.be` ou `app/autoexec.be` que si une incompatibilité réelle est établie. Si une API Tasmota documentée manque dans le mock, corriger le mock local en s’appuyant sur la documentation, plutôt que d’inventer une API ou de modifier l’application sans preuve. Présenter le heap de l’émulateur comme virtuel, jamais comme une mesure du gPlug.

### 4. Préserver le fonctionnement avec un gPlug physique

- Sans adresse dans `.gplug` ou `$GPLUG`, les scripts utilisent l’émulateur local. `localhost:8080` désigne aussi l’émulateur ; toute autre adresse désigne le gPlug physique.
- Conserver pour le gPlug physique le transfert de fichiers, la vérification de taille, `BrRestart`, les diagnostics et le contrôle du heap selon les scripts existants.
- Sur un appareil physique, `app/autoexec.be` reste le fichier de démarrage à téléverser si nécessaire. Ne confonds pas ce fichier avec celui généré par le build de l’émulateur.
- `brcmd.sh` doit utiliser l’endpoint Berry réellement exposé (`/cm?cmnd=Br ...`) et garder les protections contre les commandes dangereuses. `log.sh` doit utiliser `GET /emu/api/log?seit=0&format=text` en mode local et la console Tasmota (`/cs?c2=0`) sur un appareil physique.
- Ne teste aucune commande interdite sur le gPlug. N’effectue pas de test matériel si aucun appareil n’est disponible.

### 5. Mettre à jour la documentation

Mettre à jour les consignes allemandes et françaises (`AGENTS.md`, `AGENTS_FR.md`), les README, runbooks et instructions Windows concernés. Expliquer :

- le démarrage depuis l’hôte et les commandes à utiliser dans OpenCode ;
- les URL `http://localhost:8080/` et `http://localhost:8080/emu` depuis l’hôte ;
- l’URL interne `http://emulator:8080/` depuis OpenCode ;
- le démarrage vide, l’action « Vider » et le caractère virtuel du heap ;
- le mode de compilation HTTP depuis OpenCode, sans Docker imbriqué ;
- la configuration `.gplug`/`GPLUG` pour revenir au gPlug physique.

Évite les instructions qui contredisent `AGENTS.md` ou les commandes réellement prises en charge.

### 6. Valider et rendre compte

Si l’environnement et les dépendances sont disponibles :

1. Vérifier la syntaxe des scripts et `docker compose config --quiet`, puis construire les images nécessaires.
2. Démarrer l’émulateur et vérifier qu’il est sain, vide et sans processus Berry actif ; confirmer que son état et son panneau de contrôle répondent.
3. Depuis le flux OpenCode, vérifier que le conteneur n’a pas besoin du client/socket Docker, puis lancer `./upload.sh` (et l’invocation à deux fichiers si elle est documentée). Confirmer la compilation, `load_ok: true`, les journaux sans erreurs Berry (`BRY:`) et les résultats attendus des commandes de diagnostic.
4. Vérifier que `/` et `/spot.svg` répondent une fois l’application chargée, et tester l’action « Vider » : l’application doit s’arrêter et les fichiers simulés être effacés.
5. Vérifier que le chemin gPlug physique reste présent dans les scripts ; signaler clairement s’il n’a pas pu être testé sur un appareil.
6. Exécuter `git diff --check` et s’assurer qu’aucun secret, artefact généré, fichier `app/steps/` ni modification non autorisée de l’application n’est inclus.

Ne prétends pas qu’une validation a réussi si elle n’a pas été exécutée. Si une étape échoue deux fois avec la même erreur, arrête-toi, rapporte l’erreur exacte et demande conseil.

Termine par un résumé concis des fichiers modifiés, des vérifications réalisées, des commandes de l’atelier et des points non testés.
