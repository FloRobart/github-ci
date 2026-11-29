#!/usr/bin/env bash
#
# The groups of secrets that init-repository.sh asks, one function per group. This file
# is sourced, never executed. See GUIDE.md, steps 5 and 6.
#
# Every secret is optional: without it, the CI skips the step that needs it, with a
# message. How a group is described is told in secrets.sh → configure_secret_group.

# Same default as scripts/set-dockerhub-username.sh.
readonly DEFAULT_DOCKERHUB_USERNAME='florobart'

#=========#
# Gitflow #
#=========#

# Without it, GitHub runs no check on the pull requests that the CI opens itself.
configure_gitflow_token_secrets() {
    print_secret_group 'Gitflow' "${DOCUMENTATION_URL}/GUIDE.md"
    print_info 'Fortement recommandé : sans lui, aucune vérification ne démarre sur les pull requests de release et de back-merge.'
    print_info "1. Ouvrir ce lien, qui préremplit le token : $(build_gitflow_token_creation_url)"
    print_info "2. Repository access → Only select repositories → ${REPOSITORY_NAME}, puis choisir l'expiration."
    print_info '3. Generate token, puis le coller ci-dessous. Un même token peut servir à plusieurs dépôts.'

    configure_secret_group actions "${QUESTION_CONFIGURE_ONE_SECRET}" yes \
        'GITFLOW_TOKEN|hidden|Fine-grained token, Contents et Pull requests en écriture|'
}

# Link to the creation form of a fine-grained token, with its name, owner and
# permissions filled in. GitHub cannot fill in the repository: it is picked in the form.
build_gitflow_token_creation_url() {
    local token_name="gitflow-${REPOSITORY_NAME}"

    # GitHub accepts 40 characters at most for the name.
    echo "https://github.com/settings/personal-access-tokens/new?name=${token_name:0:40}&target_name=${REPOSITORY_OWNER}&contents=write&pull_requests=write"
}

#========#
# Docker #
#========#

configure_docker_hub_secrets() {
    print_secret_group 'Docker Hub' "${DOCUMENTATION_URL}/gitflow/README.md#2-les-secrets-tous-facultatifs"
    print_info "L'image est toujours publiée sur GHCR : ces secrets la publient aussi sur Docker Hub."
    print_info 'Obligatoires si le Dockerfile utilise FROM dhi.io/… : ils sont donc aussi enregistrés pour Dependabot.'
    print_info 'Token : hub.docker.com → Account settings → Personal access tokens, en Read & Write.'

    configure_secret_group 'actions dependabot' "${QUESTION_CONFIGURE_SECRETS}" no \
        "DOCKERHUB_USERNAME|text|Nom d'utilisateur Docker Hub|${DEFAULT_DOCKERHUB_USERNAME}" \
        'DOCKERHUB_TOKEN|hidden|Token Docker Hub|'
}

#=====#
# npm #
#=====#

# The trusted publishing of npmjs.com needs no secret: NPM_TOKEN is only the fallback.
configure_npm_secrets() {
    print_secret_group 'npmjs.com' "${DOCUMENTATION_URL}/nodejs/README.md#le-paquet-npm"
    print_info 'Le paquet est toujours publié sur GitHub Packages, et sur npmjs.com si le dépôt est public.'
    print_info 'Méthode recommandée, sans secret : publier la première version à la main, puis'
    print_info 'npmjs.com → le paquet → Settings → Trusted publishing → GitHub Actions, workflow ci.yml.'

    configure_secret_group actions 'Utiliser plutôt un token npm (NPM_TOKEN) ?' no \
        'NPM_TOKEN|hidden|Granular access token npm, en écriture|'
}

#=========#
# Flutter #
#=========#

configure_android_signing_secrets() {
    print_secret_group 'Signature Android' "${DOCUMENTATION_URL}/flutter/README.md#signature"
    print_info "Sans eux, l'APK est signé avec la clé de debug : refusé par les stores et par F-Droid."
    print_info 'La clé se crée une fois, et se sauvegarde hors du dépôt avec ses mots de passe :'
    print_commands 'keytool -genkeypair -v -keystore release-keystore.jks -storetype PKCS12 -keyalg RSA -keysize 4096 -validity 10000 -alias release'

    configure_secret_group actions "${QUESTION_CONFIGURE_SECRETS}" no \
        'ANDROID_KEYSTORE_BASE64|base64|Fichier .jks du keystore, encodé en base64 par le script|' \
        'ANDROID_KEYSTORE_PASSWORD|hidden|Mot de passe du keystore|' \
        'ANDROID_KEY_ALIAS|text|Alias de la clé|release' \
        'ANDROID_KEY_PASSWORD|hidden|Mot de passe de la clé, le même que celui du keystore en PKCS12|'
}

configure_google_play_secrets() {
    print_secret_group 'Google Play' "${DOCUMENTATION_URL}/flutter/README.md#google-play"
    print_info "Nécessite la signature Android, et une première version envoyée à la main dans la Play Console."

    configure_secret_group actions "${QUESTION_CONFIGURE_ONE_SECRET}" no \
        'GOOGLE_PLAY_SERVICE_ACCOUNT_JSON|file|Clé JSON du compte de service Google Cloud|'
}

configure_f_droid_secrets() {
    print_secret_group 'F-Droid' "${DOCUMENTATION_URL}/flutter/README.md#f-droid"
    print_info 'À true, la CI exige la signature Android et vérifie que F-Droid reconstruit le même APK.'

    configure_secret_group actions "${QUESTION_CONFIGURE_ONE_SECRET}" no \
        'F_DROID_ENABLE|boolean|Publier sur F-Droid|true'
}

configure_pub_dev_secrets() {
    print_secret_group 'pub.dev' "${DOCUMENTATION_URL}/flutter/README.md#pubdev"
    print_info "Dépôt public uniquement. Publier d'abord la première version à la main : flutter pub publish."
    print_info 'Puis pub.dev → le paquet → Admin → Automated publishing, avec le compte de service.'

    configure_secret_group actions "${QUESTION_CONFIGURE_ONE_SECRET}" no \
        'PUB_DEV_SERVICE_ACCOUNT_JSON|file|Clé JSON du compte de service Google Cloud|'
}

#===========#
# Extension #
#===========#

configure_chrome_web_store_secrets() {
    print_secret_group 'Chrome Web Store' "${DOCUMENTATION_URL}/extension/README.md#les-stores"
    print_info "Les cinq sont obligatoires. Publier d'abord la première version à la main."
    print_info 'Pour générer les identifiants OAuth : https://github.com/fregante/chrome-webstore-upload-keys'

    configure_secret_group actions "${QUESTION_CONFIGURE_SECRETS}" no \
        "CHROME_EXTENSION_ID|text|ID de l'extension, dans son URL sur la console développeur|" \
        'CHROME_PUBLISHER_ID|text|ID du publisher, console développeur → compte|' \
        'CHROME_CLIENT_ID|text|Client ID OAuth de Google Cloud|' \
        'CHROME_CLIENT_SECRET|hidden|Client secret OAuth|' \
        'CHROME_REFRESH_TOKEN|hidden|Refresh token de ce client OAuth|'
}

configure_firefox_secrets() {
    print_secret_group 'Firefox (addons.mozilla.org)' "${DOCUMENTATION_URL}/extension/README.md#les-stores"
    print_info "Publier d'abord la première version à la main. Clés : addons.mozilla.org → Outils → Gérer les clés d'API."

    configure_secret_group actions "${QUESTION_CONFIGURE_SECRETS}" no \
        'FIREFOX_API_KEY|text|JWT issuer|' \
        'FIREFOX_API_SECRET|hidden|JWT secret|'
}
