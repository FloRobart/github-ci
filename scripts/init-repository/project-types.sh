#!/usr/bin/env bash
#
# The project types init-repository.sh knows, and what each one needs. This file is
# sourced, never executed.
#
# A type is finer than a type CI: "nodejs-api" and "nodejs-lib" both run nodejs.yml, but
# need neither the same repository name nor the same secrets.

readonly PROJECT_TYPES=(nodejs-api nodejs-lib astro extension flutter-app flutter-lib database debian gitflow)

#=======#
# Types #
#=======#

describe_project_type() {
    local project_type="$1"

    case "${project_type}" in
        nodejs-api) echo 'API Node.js, publiée en image Docker (package.json + Dockerfile)' ;;
        nodejs-lib) echo 'Librairie Node.js, publiée sur npm (nom en -lib)' ;;
        astro) echo 'Site Astro, publié en image Docker (package.json + Dockerfile)' ;;
        extension) echo 'Extension navigateur, Chrome Web Store et Firefox (nom en -extension)' ;;
        flutter-app) echo 'Application Flutter : Android, Google Play, F-Droid, web, Debian' ;;
        flutter-lib) echo 'Librairie Flutter, publiée sur pub.dev (nom en -lib)' ;;
        database) echo 'Migrations de base de données dbmate, en image Docker (nom en -database)' ;;
        debian) echo 'Paquet Debian .deb (DEBIAN/control)' ;;
        gitflow) echo 'Gitflow seul : rien à construire ni à publier (documentation, configuration…)' ;;
    esac
}

# A "gitflow only" project has no type CI: its ci.yml calls the gitflow workflows directly,
# and its checks have their own ruleset. See gitflow/README.md → "Projet gitflow seul".
is_gitflow_only_type() {
    local project_type="$1"

    [ "${project_type}" = gitflow ]
}

check_project_type_is_known() {
    local project_type="$1"
    local known_type

    for known_type in "${PROJECT_TYPES[@]}"; do
        if [ "${known_type}" = "${project_type}" ]; then
            return 0
        fi
    done

    stop_with_error "Type inconnu : « ${project_type} ». Types possibles : ${PROJECT_TYPES[*]}."
}

# Prints the folder of this repository that owns the type CI of a project type.
type_ci_folder() {
    local project_type="$1"

    case "${project_type}" in
        nodejs-api | nodejs-lib) echo 'nodejs' ;;
        flutter-app | flutter-lib) echo 'flutter' ;;
        *) echo "${project_type}" ;;
    esac
}

# Prints the secret groups of a project type, in the order they are asked. Each group
# is a "configure_<group>_secrets" function of secret-groups.sh.
secret_groups_of_type() {
    local project_type="$1"

    case "${project_type}" in
        nodejs-api | astro | database) echo 'docker_hub' ;;
        nodejs-lib) echo 'npm' ;;
        extension) echo 'chrome_web_store firefox' ;;
        flutter-app) echo 'android_signing google_play f_droid docker_hub' ;;
        flutter-lib) echo 'pub_dev' ;;
        debian | gitflow) echo '' ;;
    esac
}

#=================#
# Repository name #
#=================#

# The CI tells the type of a project from its files and from the suffix of its name: a
# wrong suffix gives a refused, or wrongly published, project. The full rules are in
# gitflow/README.md → "Type de projet".
check_repository_name_fits_type() {
    local project_type="$1"
    local project_name="$2"

    case "${project_type}" in
        nodejs-lib | flutter-lib) require_name_suffix "${project_name}" '-lib' ;;
        extension) require_name_suffix "${project_name}" '-extension' ;;
        database) require_name_suffix "${project_name}" '-database' ;;
        nodejs-api | astro) refuse_name_suffixes "${project_name}" '-lib' '-extension' '-database' ;;
        flutter-app) check_flutter_application_name "${project_name}" ;;
        debian) refuse_name_suffixes "${project_name}" '-database' ;;
    esac
}

require_name_suffix() {
    local project_name="$1"
    local suffix="$2"

    if [[ "${project_name}" == *"${suffix}" ]]; then
        return 0
    fi

    stop_with_error "Pour ce type, le nom du dépôt doit finir par « ${suffix} » (nom lu par la CI : « ${project_name} »)."
}

refuse_name_suffixes() {
    local project_name="$1"
    shift
    local suffix

    for suffix in "$@"; do
        if [[ "${project_name}" == *"${suffix}" ]]; then
            stop_with_error "Un dépôt en « ${suffix} » ne peut pas être de ce type : la CI le prendrait pour un autre (nom lu par la CI : « ${project_name} »)."
        fi
    done
}

check_flutter_application_name() {
    local project_name="$1"

    refuse_name_suffixes "${project_name}" '-lib' '-extension' '-database'

    if [[ "${project_name}" == *-app ]]; then
        return 0
    fi

    print_warning "Sans le suffixe « -app », la CI ne voit une application que s'il y a un Dockerfile ou un DEBIAN/control à la racine. Sinon, elle la traite comme une librairie."
}

#===========#
# Reminders #
#===========#

# Prints what stays to do by hand for a project type: the code needs the prerequisites
# of its type, and the stores never accept a first version from the CI.
print_type_reminders() {
    local project_type="$1"

    local type_folder
    type_folder=$(type_ci_folder "${project_type}")

    if is_gitflow_only_type "${project_type}"; then
        print_info "Projet gitflow seul : bouton Run workflow sur dev pour créer release/v1.0.0 et sa pull request vers main. Voir ${DOCUMENTATION_URL}/gitflow/README.md#projet-gitflow-seul"
        return 0
    fi

    print_info "Prérequis du code (scripts npm, Dockerfile, tests…) : ${DOCUMENTATION_URL}/${type_folder}/README.md"

    case "${project_type}" in
        nodejs-lib) print_info 'npmjs.com : publier la première version à la main, puis activer le trusted publishing.' ;;
        extension) print_info 'Chrome Web Store et Firefox : publier la première version à la main sur chaque store.' ;;
        flutter-app) print_info "Google Play : envoyer la première version à la main. F-Droid : inscrire l'application une fois." ;;
        flutter-lib) print_info 'pub.dev : publier la première version à la main (flutter pub publish), dépôt public uniquement.' ;;
    esac
}
