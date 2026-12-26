# Gitflow

La partie commune à tous les types de projets : règles du git flow, auto-merge, calcul de version, image Docker, GitHub Release et back-merge.

Un projet n'utilise jamais ce dossier directement. Il passe par [auto](../auto/README.md), qui choisit la CI de son type ([nodejs](../nodejs/README.md), [astro](../astro/README.md), [flutter](../flutter/README.md), [extension](../extension/README.md), [database](../database/README.md), [debian](../debian/README.md)), ou directement par l'une d'elles. Ce sont elles qui appellent ces briques. Seule exception : un projet qui ne construit et ne publie rien, voir [Projet gitflow seul](#projet-gitflow-seul).

## Les branches

| Branche | Rôle | Créée par |
|---|---|---|
| `main` | Production : chaque merge publie une version finale | — |
| `dev` | Intégration : les fonctionnalités terminées | — |
| `feature/*`, `feat/*` | Une fonctionnalité, mergée dans `dev` | Toi |
| `bugfix/*`, `fix/*` | Un correctif non urgent, mergé dans `dev` | Toi |
| `release/vX.Y.Z` | Une version en préparation, mergée dans `main` | Le bouton, sur `dev` |
| `hotfix/*` | Un correctif urgent de production, parti de `main` et mergé dans `main` | Toi |
| `dependabot/*` | Mises à jour de dépendances, mergées dans `dev` | Dependabot |

### Pull requests autorisées

| Vers | Depuis |
|---|---|
| `dev` | `feature/*`, `feat/*`, `bugfix/*`, `fix/*`, `dependabot/*`, `main` (back-merge) |
| `main` | `release/vX.Y.Z`, `hotfix/*` |
| Autre branche | Libre |

Les pull requests se mergent toujours avec **Create a merge commit** : les commits arrivent tels quels, ce qui permet de calculer la version.

### Auto-merge

Sur chaque pull request, la CI active l'auto-merge : GitHub la merge tout seul, avec un merge commit, dès que toutes les vérifications obligatoires passent. Un conflit ou une vérification en échec la bloque jusqu'à sa correction.

| Pull request | Auto-merge |
|---|---|
| Vers `dev` : `feature/*`, `fix/*`, `dependabot/*`, back-merge `main`… | Oui |
| `release/vX.Y.Z` ou `hotfix/*` → `main` | Oui, si le secret `GITFLOW_TOKEN` existe |
| Brouillon, pull request d'un fork, vers une autre branche | Non |

- **Vers `main`, il faut `GITFLOW_TOKEN`** : GitHub ne lance aucun workflow sur un merge fait au nom du jeton par défaut des Actions. Sans ce secret, la version ne serait jamais publiée : la pull request de release ou de hotfix se merge alors à la main.
- **Une release part dès que ses vérifications passent** : le bouton sur `dev` ouvre la pull request de release, et son merge publie la version finale sans autre intervention. Pour essayer la release candidate avant, passer la pull request en brouillon dès son ouverture (voir ci-dessous).
- **Un hotfix part dès que sa version est écrite** : sa pull request est bloquée tant que le bouton n'a pas écrit la version dans ses fichiers, puis mergée dès que ses vérifications passent. Pour tester sa release candidate avant, ouvrir la pull request en brouillon (voir ci-dessous).
- **Garder une pull request ouverte** : la passer en brouillon (**Convert to draft**). Un brouillon n'est jamais mergé, et la CI n'y active pas l'auto-merge. Une fois prête (**Ready for review**), l'auto-merge revient au push suivant, ou tout de suite avec le bouton **Enable auto-merge**.
- L'auto-merge est réactivé à chaque push sur la pull request : le désactiver à la main ne tient que jusqu'au push suivant.
- Les règles sont dans [plan-pull-request-auto-merge.sh](scripts/plan-pull-request-auto-merge.sh). Il faut **Allow auto-merge** coché dans Settings → General.

### Une seule release à la fois

Le bouton sur `dev` est refusé tant qu'une branche `release/vX.Y.Z` existe sans que sa version soit publiée. Deux releases ouvertes ensemble pourraient être publiées dans le désordre, et `latest` reculerait.

- Pour abandonner une release : fermer sa pull request et supprimer sa branche.
- Pour corriger une release : pousser le correctif directement sur `release/vX.Y.Z`.

Un hotfix peut avancer pendant qu'une release est en cours.

## Le bouton

Onglet **Actions** → **CI** → **Run workflow**. Ce qu'il fait dépend de la branche choisie :

| Branche | Résultat |
|---|---|
| `dev` | Release candidate `vX.Y.Z-rc.1` : image Docker, pre-release GitHub, création de `release/vX.Y.Z` avec la version `X.Y.Z` écrite dans ses fichiers, et de sa pull request vers `main` |
| `release/vX.Y.Z` | Release candidate suivante, `vX.Y.Z-rc.2`, `rc.3`… |
| `hotfix/*` | Release candidate du hotfix, par exemple `v1.4.3-rc.1`, avec la version `1.4.3` écrite dans les fichiers de la branche |
| Autre | Refusé |

Une release candidate n'est publiée que par ce bouton. Sur `dev`, il faut aussi que `main` soit déjà mergée dans `dev` (pull request de back-merge mergée), et que `dev` apporte au moins un commit absent de `main` : un back-merge seul ne compte pas.

## Les fichiers de version

Le `package.json`, le `package-lock.json`, le `pubspec.yaml` et le `DEBIAN/control` suivent les versions publiées : la CI y écrit la version, et `main` la porte dès que la release ou le hotfix y est mergé. Le back-merge la ramène ensuite dans `dev`.

- **Quand** : à chaque bouton, sur la branche qui sera mergée dans `main`. Sur `dev`, c'est la branche `release/vX.Y.Z` créée par le bouton. Sur `release/*` ou `hotfix/*`, c'est cette branche, seulement si ses fichiers ne portent pas encore la version.
- **Comment** : un commit `chore(release): vX.Y.Z` de `github-actions[bot]`, posé sur le commit construit. Le type `chore` ne change jamais la version calculée. La release candidate est taguée sur ce commit.
- **Quelle version** : la version finale `X.Y.Z`, jamais `-rc.N`. Une release candidate porte son suffixe dans la copie construite seulement (paquet npm, extension, paquet Debian en `X.Y.Z~rc.N`).
- **Quels fichiers** : ceux qui existent. `package.json` et `package-lock.json` passent par `npm version`, qui garde l'indentation. Dans `pubspec.yaml`, la version est suivie de son `versionCode` Android en build number : `version: 1.5.0+1005000`, soit `X × 1 000 000 + Y × 1 000 + Z` (voir [flutter/README.md → Fichiers publiés](../flutter/README.md#fichiers-publiés)). Le tag porte ainsi tout ce qu'il faut pour reconstruire l'APK publié, comme le fait F-Droid. pub.dev ne reçoit pas ce build number. Dans `DEBIAN/control`, le champ `Version:` est remplacé, ou ajouté après `Package:` s'il manque.
- **Garde-fou** : une pull request `release/vX.Y.Z` ou `hotfix/*` vers `main` est bloquée tant que ces fichiers ne portent pas la version que son merge publiera, build number du `pubspec.yaml` compris.

Un hotfix doit donc passer par le bouton au moins une fois avant son merge, ou recevoir la version à la main. Le commit de version arrive sur la branche distante : faire `git pull` avant de pousser la suite.

## Calcul de la version

La version vient des messages de commit ajoutés depuis le dernier tag `vX.Y.Z`. Ils suivent [Conventional Commits](https://www.conventionalcommits.org/fr/), et la montée la plus forte l'emporte :

| Message | Montée | Exemple |
|---|---|---|
| `feat!: …`, `fix(api)!: …` ou une ligne `BREAKING CHANGE: …` dans le corps | Majeure | `1.4.2` → `2.0.0` |
| `feat: …`, `feat(ui): …` | Mineure | `1.4.2` → `1.5.0` |
| Tout le reste : `fix`, `perf`, `refactor`, `docs`, `chore`… | Corrective | `1.4.2` → `1.4.3` |

- Types acceptés : `build`, `chore`, `ci`, `docs`, `feat`, `fix`, `perf`, `refactor`, `revert`, `style`, `test`. Un commit qui n'en utilise aucun bloque la pull request.
- La casse du type est libre : `Feat: …` et `FEAT: …` valent `feat: …`. Seul le pied `BREAKING CHANGE: …` doit être écrit en majuscules, sinon il est ignoré.
- Les merge commits sont ignorés.
- Les tags de release candidate (`v1.5.0-rc.2`) sont ignorés.
- Un projet sans aucun tag `vX.Y.Z` commence à `1.0.0`.
- Une branche `release/vX.Y.Z` doit toujours correspondre à la version que donnent ses commits. Elles divergent si un `feat` ou un changement cassant est poussé sur la release après sa création : la pull request vers `main` est alors bloquée.

## Type de projet

[detect-project.sh](scripts/detect-project.sh) lit les fichiers à la racine du projet et le suffixe du nom du dépôt. Il en tire la CI de type à lancer (`flutter`, `nodejs`, `astro`, `extension`, `database` ou `debian`) et ce qu'elle publie (application, librairie, extension, migrations ou paquet Debian). Les règles se lisent de haut en bas, la première qui correspond gagne :

| Fichiers | Nom du dépôt | Résultat |
|---|---|---|
| `Dockerfile` | `…-database` | Migrations de base de données, quels que soient les autres fichiers |
| Pas de `Dockerfile` | `…-database` | Refusé : les migrations sont publiées en image Docker |
| Un dossier `DEBIAN/` sans `DEBIAN/control` | — | Refusé : c'est le fichier `control` qui décrit le paquet |
| `pubspec.yaml` | `…-lib` | Librairie Flutter. Un `Dockerfile` ou un `DEBIAN/control` fait échouer la CI. |
| `pubspec.yaml` | `…-app` | Application Flutter, mobile seulement s'il n'y a ni `Dockerfile` ni `DEBIAN/control` |
| `pubspec.yaml` | `…-extension` | Refusé : une extension navigateur se construit avec npm |
| `pubspec.yaml` + `Dockerfile` ou `DEBIAN/control` | Autre | Application Flutter |
| `pubspec.yaml` | Autre | Librairie Flutter, avec un avertissement : renommer en `-lib` pour le confirmer, ou en `-app` si c'est une application mobile |
| `DEBIAN/control` | Tous | Paquet Debian. Le `package.json` et le `Dockerfile` sont ignorés. |
| `package.json` | `…-extension` | Extension navigateur. Le `Dockerfile` est ignoré. |
| `package.json` | `…-lib` | Librairie Node.js. Un `Dockerfile` fait échouer la CI. |
| `package.json` + `Dockerfile` | Autre, `-app` compris | Site Astro si `astro` est dans les `dependencies` ou les `devDependencies`, application Node.js sinon |
| `package.json` | `…-app` | Refusé : une application Node.js ou Astro est publiée en image Docker |
| `package.json` | Autre | Refusé : impossible de savoir si c'est une application ou une librairie |
| Aucun de ces fichiers | — | Refusé. Un `debian/control` en minuscules (paquet source Debian) est refusé avec son propre message. |

- `pubspec.yaml` passe avant `package.json` : un projet Flutter peut avoir un `package.json` pour ses outils (husky, commitlint…).
- `pubspec.yaml` passe avant `DEBIAN/control` : une application Flutter avec un `DEBIAN/control` publie aussi son paquet Debian (voir [flutter/README.md → Debian](../flutter/README.md#debian)). Le résultat `has-debian-control` de la détection le dit à la CI Flutter.
- `DEBIAN/control` passe avant `package.json` : un paquet Debian peut avoir un `package.json` pour ses outils.
- Le suffixe passe avant le `Dockerfile`, et `-database` passe avant tout : un projet de base de données peut avoir un `package.json` pour ses outils.
- Le suffixe est lu sur le nom normalisé (voir plus bas) : `FlorAccess_App` devient `floraccess-app`.
- Un script npm nommé `astro` ne compte pas : seule la dépendance fait un site Astro. Une librairie de composants Astro (`…-lib`) reste une librairie npm.

La détection tourne à deux endroits :

1. Dans [auto.yml](../.github/workflows/auto.yml), à chaque run, pour choisir la CI de type.
2. Dans `gitflow-prepare-release.yml`, avant chaque release. Une CI de type refuse de publier un projet détecté comme un autre type, ce qui ne peut arriver qu'avec un import direct mal choisi.

## Ce qui est publié

Le nom vient du dépôt, en minuscules, avec des tirets à la place des autres caractères : `FlorAccess` → `floraccess`, `My_API.Server` → `my-api-server`. Seule exception : l'image d'un projet de base de données remplace le suffixe `-database` par `-migrations` (`econoris-database` → `econoris-migrations`), voir [database/README.md](../database/README.md).

Ce que chaque type publie est décrit dans son README. Le tableau ci-dessous concerne une application publiée en image Docker.

| | Release candidate | Version finale |
|---|---|---|
| Tag git | `v1.5.0-rc.2` | `v1.5.0` |
| GitHub Release | Pre-release | Release, notes générées depuis la version précédente |
| Image GHCR | `ghcr.io/<owner>/<nom>:1.5.0-rc.2` | `ghcr.io/<owner>/<nom>:1.5.0` et `:latest` |
| Image Docker Hub | `<utilisateur>/<nom>:1.5.0-rc.2` | `<utilisateur>/<nom>:1.5.0` et `:latest` |

L'image Docker Hub n'est publiée que si les secrets `DOCKERHUB_USERNAME` et `DOCKERHUB_TOKEN` existent. La version est passée au `Dockerfile` dans l'argument de build `APP_VERSION`.

## Installer dans un projet

À faire une fois par projet, en plus du fichier `ci.yml` décrit dans [auto/README.md](../auto/README.md), ou dans le README du type en cas d'import direct.

### 1. Les réglages du dépôt

| Où | Quoi |
|---|---|
| Settings → General → Pull Requests | Ne garder que **Allow merge commits**. Cocher **Allow auto-merge** et **Automatically delete head branches**. |
| Settings → Actions → General → Workflow permissions | Cocher **Allow GitHub Actions to create and approve pull requests** : la CI ouvre les pull requests de release et de back-merge. |
| Settings → Rules → Rulesets → New ruleset → Import a ruleset | Importer [rulesets/protected-branches.json](rulesets/protected-branches.json) et [rulesets/branch-names.json](rulesets/branch-names.json). Pour un projet qui appelle directement une CI de type, importer [rulesets/protected-branches-type-ci.json](rulesets/protected-branches-type-ci.json) à la place de `protected-branches.json`. |

Les rulesets sont les garde-fous que la CI ne peut pas poser elle-même :

- **protected-branches** : sur `main` et `dev`, plus de push direct ni de suppression, pull request obligatoire, merge commit imposé, vérifications `ci / Project / Gitflow / Checks` et `ci / Project / Quality` obligatoires.
- **protected-branches-type-ci** : les mêmes règles, avec les noms de vérifications d'un import direct, `ci / Gitflow / Checks` et `ci / Quality`.
- **branch-names** : refuse la création de toute branche dont le nom ne fait pas partie du git flow.

### 2. Les secrets, tous facultatifs

Settings → Secrets and variables → Actions :

| Secret | Effet |
|---|---|
| `DOCKERHUB_USERNAME`, `DOCKERHUB_TOKEN` | Publie aussi l'image sur Docker Hub et connecte la CI à `dhi.io`. Le token se crée dans Docker Hub → Account settings → Personal access tokens, en *Read & Write*. **Obligatoires** si le `Dockerfile` utilise `FROM dhi.io/…` : ce registre refuse les pulls anonymes. |
| `GITFLOW_TOKEN` | Voir ci-dessous. |
| `NPM_TOKEN` | Librairie Node.js : publie sur npmjs.com sans trusted publishing. Voir [nodejs/README.md](../nodejs/README.md#le-paquet-npm). |
| `ANDROID_KEYSTORE_BASE64`, `ANDROID_KEYSTORE_PASSWORD`, `ANDROID_KEY_ALIAS`, `ANDROID_KEY_PASSWORD` | Application Flutter : signe l'APK et l'AAB. Voir [flutter/README.md](../flutter/README.md#signature). |
| `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON` | Application Flutter : envoi sur Google Play. Voir [flutter/README.md](../flutter/README.md#google-play). |
| `PUB_DEV_SERVICE_ACCOUNT_JSON` | Librairie Flutter : publication sur pub.dev. Voir [flutter/README.md](../flutter/README.md#pubdev). |
| `CHROME_*`, `FIREFOX_*` | Extension : envoi au Chrome Web Store et sur addons.mozilla.org. Voir [extension/README.md](../extension/README.md#les-stores). |

**Pourquoi `GITFLOW_TOKEN` ?** GitHub ne lance aucun workflow sur une pull request ouverte, ou sur un commit poussé (le commit de version d'un hotfix), avec le jeton par défaut des Actions. Sans ce secret, les vérifications des pull requests de release et de back-merge ne démarrent pas : il faut fermer puis rouvrir la pull request pour les lancer. Pour l'éviter, créer un *fine-grained personal access token* (Settings du compte → Developer settings) limité au projet, avec **Contents** et **Pull requests** en lecture et écriture, et l'enregistrer dans ce secret. Il sert aussi à l'[auto-merge](#auto-merge) des pull requests vers `main` : sans lui, une release ou un hotfix se merge à la main.

### 3. Un projet qui a déjà une version

Pour qu'un projet existant reparte de sa version actuelle, par exemple `2.3.0`, créer une fois le tag `v2.3.0` sur `main` (onglet Releases → Draft a new release). La version suivante sera `2.3.1`, `2.4.0` ou `3.0.0`.

### 4. Dependabot, si utilisé

Ses messages de commit doivent suivre Conventional Commits. Dans `.github/dependabot.yml`, pour chaque écosystème :

```yaml
    target-branch: dev
    commit-message:
      prefix: "chore(deps)"
```

Si le `Dockerfile` utilise `FROM dhi.io/…`, ajouter aussi `DOCKERHUB_USERNAME` et `DOCKERHUB_TOKEN` dans Settings → Secrets and variables → **Dependabot** : ses pull requests ne voient pas les secrets Actions, et le build de l'image échouerait avec `unauthorized`.

## Projet gitflow seul

Un projet qui ne construit et ne publie rien (documentation, configuration…) n'a pas de CI de type : il ne garde que les règles du git flow. Pour qu'il se manipule comme les autres, le bouton sur `dev` y crée aussi la branche de release et sa pull request vers `main`. Rien n'est tagué ni publié.

| Moment | Ce qui se passe |
|---|---|
| Pull request | Règles du git flow et messages de commit ([gitflow-checks.yml](../.github/workflows/gitflow-checks.yml)), puis [auto-merge](#auto-merge), comme ailleurs ([gitflow-auto-merge.yml](../.github/workflows/gitflow-auto-merge.yml)) |
| Bouton **Run workflow** sur `dev` | Branche `release/v1.0.0` créée depuis `dev`, version écrite dans ses fichiers s'il y en a, pull request vers `main` ([gitflow-release-branch.yml](../.github/workflows/gitflow-release-branch.yml)) |
| Bouton sur une autre branche | Refusé |
| Merge sur `main` | Pull request de back-merge `main` → `dev` mergée toute seule (auto-merge), comme ailleurs. Ni version, ni GitHub Release ([gitflow-back-merge.yml](../.github/workflows/gitflow-back-merge.yml)) |

- **La version est toujours `1.0.0`** : sans tag `vX.Y.Z`, c'est la première version (voir [Calcul de la version](#calcul-de-la-version)). Elle n'a pas d'importance, la branche ne sert qu'à garder le même flux partout. Un projet qui a déjà des tags reçoit la version calculée depuis ses commits.
- **Une seule release à la fois**, comme ailleurs : le bouton est refusé tant que la pull request de release n'est pas mergée. Après le merge, GitHub supprime la branche (**Automatically delete head branches**) et le bouton peut recréer `release/v1.0.0`.
- **Back-merge automatique**, comme ailleurs : après une release ou un hotfix, la pull request `main` → `dev` s'ouvre et se merge toute seule dès que ses vérifications passent. Il faut **Allow auto-merge** coché dans Settings → General.

Installation, ou mise à jour d'un projet existant, **en une commande** : `scripts/init-repository.sh gitflow <dépôt> --project-directory <dossier du projet>`. Le script pose le bon `ci.yml` et le ruleset `protected-branches-gitflow-only.json`, ne demande que `GITFLOW_TOKEN`, et prévient si le `ci.yml` de `main` n'a pas encore le bouton.

À la main :

1. Copier [example/ci.yml](example/ci.yml) dans le projet, sous `.github/workflows/ci.yml`. Le job `ci` doit garder ce nom.
2. Faire les [réglages du dépôt](#1-les-réglages-du-dépôt), en important [rulesets/protected-branches-gitflow-only.json](rulesets/protected-branches-gitflow-only.json) (vérification `ci / Checks`) à la place de `protected-branches.json`, et [rulesets/branch-names.json](rulesets/branch-names.json).
3. Facultatif : le secret `GITFLOW_TOKEN` (voir [Les secrets](#2-les-secrets-tous-facultatifs)), sinon fermer puis rouvrir la pull request de release pour lancer ses vérifications, et la merger à la main.

Un projet gitflow seul n'a l'auto-merge qu'avec le `ci.yml` actuel, qui a le job `auto-merge` : pour un projet existant, recopier [example/ci.yml](example/ci.yml).

Le bouton n'apparaît qu'une fois `ci.yml`, avec `workflow_dispatch`, présent sur `main`. Pour un projet qui avait déjà l'ancien `ci.yml` (pull requests seulement), la première mise à jour de `ci.yml` passe donc par une branche `release/v1.0.0` créée à la main depuis `dev`, avec sa pull request vers `main`. Le bouton prend le relais ensuite.

## Au quotidien

1. **Développer** sur `feature/ma-fonctionnalite`, avec des commits du type `feat: ajoute l'export CSV`, puis ouvrir une pull request vers `dev`. Elle se merge toute seule (auto-merge) dès que ses vérifications passent.
2. **Préparer une version** : bouton sur `dev`. La branche `release/vX.Y.Z` et sa pull request sont créées, avec l'image `X.Y.Z-rc.1`. Pour l'essayer avant de publier, passer la pull request en brouillon dès son ouverture.
3. **Corriger si besoin** : pousser sur `release/vX.Y.Z`, puis bouton sur cette branche pour obtenir `rc.2`.
4. **Publier** : la pull request de release se merge toute seule dans `main` (auto-merge, avec `GITFLOW_TOKEN`) dès que ses vérifications passent, ce qui publie la version finale.
5. **Resynchroniser** : la pull request de back-merge `main` → `dev` se merge toute seule (auto-merge) dès que ses vérifications passent. Il ne faut intervenir qu'en cas de conflit ou de vérification en échec.
6. **Déployer** à la main sur le serveur, avec l'image `X.Y.Z`.

Pour un **hotfix** : créer `hotfix/description` depuis `main`, corriger avec des commits `fix: …`, bouton sur la branche (release candidate et version écrite dans les fichiers), puis pull request vers `main`. Elle se merge toute seule dès que ses vérifications passent (avec `GITFLOW_TOKEN`), ce qui publie la version corrective et ouvre le back-merge, qui se merge tout seul aussi. Pour tester la release candidate avant le merge, ouvrir la pull request en brouillon.

Si une publication échoue en cours de route, relancer le run (**Re-run failed jobs**) : chaque étape reprend là où elle s'était arrêtée sans rien dupliquer.

## Contenu du dossier

### Workflows réutilisables

Ils sont dans [.github/workflows](../.github/workflows) à la racine du dépôt, car GitHub l'impose.

| Fichier | Rôle |
|---|---|
| [gitflow-checks.yml](../.github/workflows/gitflow-checks.yml) | Pull request : règles de branches, messages de commit, version d'une release, fichiers de version |
| [gitflow-auto-merge.yml](../.github/workflows/gitflow-auto-merge.yml) | Pull request : active l'[auto-merge](#auto-merge) |
| [gitflow-prepare-release.yml](../.github/workflows/gitflow-prepare-release.yml) | Bouton ou merge sur `main` : décide quoi publier (version, tag, branche à créer, application, librairie, extension, migrations ou paquet Debian). N'écrit rien. |
| [gitflow-docker-image.yml](../.github/workflows/gitflow-docker-image.yml) | Construit l'image d'une application une fois et la pousse sur GHCR et Docker Hub |
| [gitflow-publish-release.yml](../.github/workflows/gitflow-publish-release.yml) | Version écrite dans les fichiers, branche de release et sa pull request, tag et GitHub Release, back-merge avec auto-merge |
| [gitflow-release-branch.yml](../.github/workflows/gitflow-release-branch.yml) | Bouton d'un [projet gitflow seul](#projet-gitflow-seul) : branche de release et sa pull request, sans rien publier. Appelé directement par le `ci.yml` du projet. |
| [gitflow-back-merge.yml](../.github/workflows/gitflow-back-merge.yml) | Merge sur `main` d'un [projet gitflow seul](#projet-gitflow-seul) : back-merge `main` → `dev` avec auto-merge. Appelé directement par le `ci.yml` du projet. |

Ordre d'appel par une CI de type : `gitflow-checks` et `gitflow-auto-merge` en parallèle de la qualité sur une pull request, sinon qualité → `prepare-release` → builds → `publish-release`. Rien n'est tagué ni publié sur GitHub tant que tous les builds n'ont pas réussi.

### Scripts

[scripts/](scripts) est aussi une composite action : `uses: FloRobart/github-ci/gitflow/scripts@main` ajoute les scripts au `PATH` du job, sans checkout de ce dépôt.

| Script | Rôle |
|---|---|
| [common.sh](scripts/common.sh) | Motifs de version et fonctions partagées |
| [check-pull-request-branches.sh](scripts/check-pull-request-branches.sh) | Pull requests autorisées vers `dev` et `main` |
| [check-commit-messages.sh](scripts/check-commit-messages.sh) | Conventional Commits |
| [check-release-branch-version.sh](scripts/check-release-branch-version.sh) | Une `release/vX.Y.Z` correspond à ses commits |
| [compute-next-version.sh](scripts/compute-next-version.sh) | Version suivante depuis les commits |
| [plan-release.sh](scripts/plan-release.sh) | Ce que le run publie |
| [plan-release-branch.sh](scripts/plan-release-branch.sh) | Branche de release à créer par le bouton d'un projet gitflow seul |
| [to-image-name.sh](scripts/to-image-name.sh) | Nom de l'image depuis le nom du dépôt |
| [detect-project.sh](scripts/detect-project.sh) | CI de type à lancer et ce qu'elle publie, depuis le `pubspec.yaml`, le `DEBIAN/control`, le `package.json`, le `Dockerfile` et le suffixe du nom |
| [resolve-flutter-version.sh](scripts/resolve-flutter-version.sh) | Version de Flutter à installer, depuis l'option `flutter-version` et le `pubspec.yaml` |
| [compute-android-version-code.sh](scripts/compute-android-version-code.sh) | `versionCode` Android d'une version : `1.5.2` donne `1005002` |
| [read-android-application-id.sh](scripts/read-android-application-id.sh) | `applicationId` de l'application Android, qui nomme le dossier de build de F-Droid |
| [read-android-ndk-version.sh](scripts/read-android-ndk-version.sh) | Version du NDK Android du build, installée avant lui comme le fait F-Droid |
| [install-android-ndk.sh](scripts/install-android-ndk.sh) | Installe le NDK Android avec le `sdkmanager` de F-Droid, en trois essais au plus |
| [choose-flutter-build-options.sh](scripts/choose-flutter-build-options.sh) | Options de build d'une release Flutter, partagées par Android et Linux |
| [read-debian-build-dependencies.sh](scripts/read-debian-build-dependencies.sh) | `Build-Depends` du `DEBIAN/control`, sur une ligne : les paquets à installer avant le build Linux d'une application Flutter |
| [build-flutter-linux-bundle.sh](scripts/build-flutter-linux-bundle.sh) | Construit la version Linux d'une application Flutter, dans un conteneur de la distribution visée |
| [stage-debian-package.sh](scripts/stage-debian-package.sh) | Copie l'arborescence d'un paquet Debian (`DEBIAN/`, `etc/`, `opt/`, `srv/`, `usr/`, `var/`), sans le reste du dépôt |
| [add-flutter-bundle-to-debian-package.sh](scripts/add-flutter-bundle-to-debian-package.sh) | Ajoute l'application Flutter construite au paquet : `/opt/<paquet>/` et `/usr/bin/<paquet>` |
| [build-debian-package.sh](scripts/build-debian-package.sh) | Complète l'arborescence (version, `Installed-Size`, `conffiles`, `md5sums`, droits, sans `Build-Depends`) et construit le `.deb` |
| [install-and-remove-debian-package.sh](scripts/install-and-remove-debian-package.sh) | Installe un `.deb`, vérifie les bibliothèques de ses exécutables, puis le désinstalle, dans un conteneur jetable |
| [check-debian-package.sh](scripts/check-debian-package.sh) | Vérifie les fichiers `.desktop` d'un `.deb`, et écrit le rapport de lintian pour le résumé du run |
| [run-in-docker-image.sh](scripts/run-in-docker-image.sh) | Lance un de ces scripts dans un conteneur jetable d'une image Docker |
| [write-version-files.sh](scripts/write-version-files.sh) | Écrit une version dans `package.json`, `package-lock.json`, `pubspec.yaml` et `DEBIAN/control` |
| [commit-version-files.sh](scripts/commit-version-files.sh) | Pousse la version écrite sur une branche de release ou de hotfix, en créant la branche si besoin |
| [check-version-files.sh](scripts/check-version-files.sh) | Les fichiers de version portent la version attendue |
| [open-pull-request.sh](scripts/open-pull-request.sh) | Ouvre une pull request si elle n'existe pas encore et si sa branche cible existe |
| [plan-pull-request-auto-merge.sh](scripts/plan-pull-request-auto-merge.sh) | Pull requests qui reçoivent l'auto-merge |
| [enable-pull-request-auto-merge.sh](scripts/enable-pull-request-auto-merge.sh) | Active l'auto-merge sur une pull request |
| [enable-back-merge-auto-merge.sh](scripts/enable-back-merge-auto-merge.sh) | Active l'auto-merge sur la pull request de back-merge `main` → `dev` |
| [create-github-release.sh](scripts/create-github-release.sh) | Tag et GitHub Release |

Tests : `gitflow/tests/run-tests.sh`.

## Dépannage

| Symptôme | Cause |
|---|---|
| Pull request bloquée sur « Expected — Waiting for status to be reported » | Pull request ouverte par la CI sans `GITFLOW_TOKEN` : la fermer puis la rouvrir. Sinon, vérifier que le job du `ci.yml` du projet s'appelle bien `ci`, et que le ruleset importé correspond au `ci.yml` : `protected-branches.json` pour `auto.yml`, `protected-branches-type-ci.json` pour une CI de type. |
| « Message de commit invalide » | Corriger les messages avec `git rebase -i`, puis `git push --force-with-lease`. Un revert fait depuis l'interface de GitHub (« Revert "…" ») est refusé : écrire `revert: …`. |
| « main non mergée dans dev » | La pull request de back-merge `main` → `dev` n'est pas encore mergée : attendre son auto-merge, ou corriger ce qui la bloque, puis relancer le bouton. |
| Pull request non mergée toute seule | Le job **Auto-merge** du run dit pourquoi : brouillon, fork, release ou hotfix sans `GITFLOW_TOKEN`. Avec l'avertissement « Auto-merge non activé » : cocher **Allow auto-merge** dans Settings → General, puis la merger à la main. Si elle modifie des fichiers de `.github/workflows/`, `GITFLOW_TOKEN` doit aussi avoir la permission **Workflows**. |
| « Release déjà en cours » | Publier ou abandonner la release en cours. |
| « Ancienne branche de release » | Projet gitflow seul : `release/v1.0.0` est déjà mergée mais existe encore. La supprimer, puis relancer le bouton. Cocher **Automatically delete head branches** pour ne plus avoir à le faire. |
| « Rien à publier » | Aucun commit depuis la dernière version, ou bouton sur `dev` alors que `dev` n'apporte aucun commit à `main` (un back-merge seul ne compte pas). |
| « Fichiers de version en retard » | La branche vers `main` n'a pas la version dans ses fichiers : lancer le bouton dessus, ou les mettre à jour à la main. Arrive après un hotfix sans bouton, ou une branche de release créée à la main. |
| « Branche modifiée pendant le run » | Un commit a été poussé sur la branche pendant le run, alors que la version devait y être écrite : relancer le bouton sur la branche. |
| « Projet non reconnu » | Ni `pubspec.yaml`, ni `DEBIAN/control`, ni `package.json` à la racine du projet, et pas de suffixe `-database`. |
| « DEBIAN/control manquant » ou « Paquet source Debian » | Un dossier `DEBIAN/` sans son fichier `control`, ou un `debian/control` en minuscules, que la CI ne sait pas construire : voir [debian/README.md](../debian/README.md#reconnaître-un-paquet-debian). |
| « Librairie avec un Dockerfile » | Un dépôt `…-lib` a un `Dockerfile` : le supprimer, ou renommer le dépôt en `…-app`. |
| « Extension Flutter » | Un dépôt `…-extension` a un `pubspec.yaml` : une extension se construit avec npm. |
| « Type de projet ambigu » | Un `package.json` sans `Dockerfile` ni suffixe : ajouter un `Dockerfile` (application), ou renommer le dépôt en `…-lib` ou `…-extension`. |
| « Dockerfile manquant » | Une application Node.js ou Astro (`…-app`), ou un projet de base de données (`…-database`), n'a pas de `Dockerfile` à la racine. |
| « Mauvaise CI de type » | Le `ci.yml` du projet appelle une CI de type qui n'est pas celle du type détecté, par exemple `nodejs.yml` pour un site Astro : appeler `auto.yml`, ou la bonne CI. |
| Avertissement « Librairie Flutter sans suffixe » | Un `pubspec.yaml` sans `Dockerfile` ni suffixe est traité comme une librairie. Renommer le dépôt en `…-lib` pour le confirmer, ou en `…-app` si c'est une application mobile. |
| Avertissement « Version de Flutter non fixée » | `environment.flutter` est absent du `pubspec.yaml` ou n'est pas une version exacte : le job prend la dernière stable. Déclarer `flutter: X.Y.Z`, ou renseigner l'option `flutter-version`. |
| Le bouton **Run workflow** n'apparaît pas | Le fichier `ci.yml` doit exister sur la branche par défaut du dépôt. |
