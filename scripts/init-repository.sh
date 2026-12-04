#!/usr/bin/env bash
#
# Sets up a GitHub repository for the CI of FloRobart/github-ci, from its project type:
# repository settings, secrets, ci.yml file, dev branch and branch protections. It does
# what GUIDE.md describes step by step, in the same order.
#
# It can run again at any time: the settings and the rulesets are applied again, the
# secrets already defined are only replaced on demand.
#
# Requirements: GitHub CLI installed and authenticated ("gh auth login"), and jq.
#
# Usage: scripts/init-repository.sh [options] <project type> <repository>
#        scripts/init-repository.sh --help

set -o errexit -o nounset -o pipefail

GITHUB_CI_DIRECTORY="$(cd "$(dirname "$0")/.." && pwd)"
readonly GITHUB_CI_DIRECTORY

readonly GITHUB_CI_REPOSITORY='FloRobart/github-ci'
readonly DOCUMENTATION_URL="https://github.com/${GITHUB_CI_REPOSITORY}/blob/main"

# Every part of the script, one domain per file.
readonly PARTS_DIRECTORY="${GITHUB_CI_DIRECTORY}/scripts/init-repository"
source "${PARTS_DIRECTORY}/output.sh"
source "${PARTS_DIRECTORY}/project-types.sh"
source "${PARTS_DIRECTORY}/github-api.sh"
source "${PARTS_DIRECTORY}/repository-settings.sh"
source "${PARTS_DIRECTORY}/secrets.sh"
source "${PARTS_DIRECTORY}/secret-groups.sh"
source "${PARTS_DIRECTORY}/ci-file.sh"
source "${PARTS_DIRECTORY}/rulesets.sh"

#===========#
# Arguments #
#===========#

# Set by parse_arguments.
PROJECT_TYPE=''
REPOSITORY_ARGUMENT=''
PROJECT_DIRECTORY=''
USE_TYPE_CI=false
REPOSITORY_VISIBILITY=private
SKIP_SECRETS=false
DRY_RUN=false

# Set by resolve_repository.
REPOSITORY_OWNER=''
REPOSITORY_NAME=''
REPOSITORY_FULL_NAME=''

# Set by ensure_repository_exists.
REPOSITORY_EXISTS=false

# Set by the steps that fail without stopping the script.
HAS_FAILED_STEPS=false

print_usage() {
    local script_name
    script_name=$(basename "$0")

    cat <<EOF
Usage : ${script_name} [options] <type> <dépôt>

Configure un dépôt GitHub pour la CI de ${GITHUB_CI_REPOSITORY} : réglages, secrets, fichier
ci.yml, branche dev et protections de branches. Peut être relancé à tout moment.

Types :
$(print_project_types)

Dépôt :
  « nom » ou « propriétaire/nom », par exemple econoris-api ou FloRobart/econoris-api.
  Sans propriétaire, c'est le compte connecté à GitHub CLI. Le dépôt est créé s'il
  n'existe pas encore.

Options :
  --project-directory <dossier>  Copie ci.yml dans <dossier>/${CI_FILE_PATH}
  --type-ci                      ci.yml qui appelle directement la CI du type, au lieu de auto.yml (sauf gitflow)
  --public                       Crée le dépôt en public (privé par défaut)
  --skip-secrets                 Ne demande aucun secret
  --dry-run                      Affiche ce qui serait fait, sans rien modifier
  -h, --help                     Affiche cette aide

Exemples :
  ${script_name} nodejs-api econoris-api --project-directory ~/projets/econoris-api
  ${script_name} --dry-run flutter-app floraccess-app
  ${script_name} gitflow documentations --project-directory ~/projets/documentations
EOF
}

print_project_types() {
    local project_type

    for project_type in "${PROJECT_TYPES[@]}"; do
        printf '  %-12s %s\n' "${project_type}" "$(describe_project_type "${project_type}")"
    done
}

parse_arguments() {
    local positional_arguments=()

    while [ "$#" -gt 0 ]; do
        case "$1" in
            -h | --help) print_usage && exit 0 ;;
            --project-directory) require_option_value "$@" && PROJECT_DIRECTORY="$2" && shift ;;
            --type-ci) USE_TYPE_CI=true ;;
            --public) REPOSITORY_VISIBILITY=public ;;
            --skip-secrets) SKIP_SECRETS=true ;;
            --dry-run) DRY_RUN=true ;;
            -*) stop_with_error "Option inconnue : $1 (voir --help)." ;;
            *) positional_arguments+=("$1") ;;
        esac
        shift
    done

    if [ "${#positional_arguments[@]}" -ne 2 ]; then
        print_usage >&2
        exit 1
    fi

    PROJECT_TYPE="${positional_arguments[0]}"
    REPOSITORY_ARGUMENT="${positional_arguments[1]}"
}

# A "gitflow only" project has no type CI to call directly.
check_options_fit_project_type() {
    if is_gitflow_only_type "${PROJECT_TYPE}" && [ "${USE_TYPE_CI}" = true ]; then
        stop_with_error "--type-ci ne s'applique pas au type gitflow : il n'a pas de CI de type, son ci.yml appelle directement les workflows gitflow."
    fi
}

# Stops when the option is not followed by its value.
require_option_value() {
    local option="$1"

    if [ "$#" -lt 2 ] || [[ "$2" == -* ]]; then
        stop_with_error "L'option ${option} attend une valeur."
    fi
}

# Makes the project directory absolute, after checking it.
resolve_project_directory() {
    if [ -z "${PROJECT_DIRECTORY}" ]; then
        return 0
    fi

    PROJECT_DIRECTORY="${PROJECT_DIRECTORY/#\~/${HOME}}"

    if [ ! -d "${PROJECT_DIRECTORY}" ]; then
        stop_with_error "Dossier du projet introuvable : ${PROJECT_DIRECTORY}"
    fi

    PROJECT_DIRECTORY=$(cd "${PROJECT_DIRECTORY}" && pwd)

    if [ "${PROJECT_DIRECTORY}" = "${GITHUB_CI_DIRECTORY}" ]; then
        stop_with_error "Le dossier du projet est ${GITHUB_CI_REPOSITORY} lui-même : donner celui du nouveau projet."
    fi
}

# Splits "owner/name", or "name" alone, into REPOSITORY_OWNER and REPOSITORY_NAME.
resolve_repository() {
    REPOSITORY_NAME="${REPOSITORY_ARGUMENT##*/}"
    REPOSITORY_OWNER="${REPOSITORY_ARGUMENT%/*}"

    if [ "${REPOSITORY_OWNER}" = "${REPOSITORY_ARGUMENT}" ]; then
        REPOSITORY_OWNER=$(read_authenticated_user)
    fi

    REPOSITORY_FULL_NAME="${REPOSITORY_OWNER}/${REPOSITORY_NAME}"

    if [[ ! "${REPOSITORY_FULL_NAME}" =~ ^[A-Za-z0-9-]+/[A-Za-z0-9._-]+$ ]]; then
        stop_with_error "Dépôt invalide : « ${REPOSITORY_ARGUMENT} »."
    fi
}

# The CI reads the suffix on the normalized name, "FlorAccess_App" becoming
# "floraccess-app": the same normalization is used here.
check_repository_name() {
    local project_name
    project_name=$("${GITHUB_CI_DIRECTORY}/gitflow/scripts/to-image-name.sh" "${REPOSITORY_NAME}")

    check_repository_name_fits_type "${PROJECT_TYPE}" "${project_name}"
}

#==========#
# Messages #
#==========#

print_plan() {
    print_step "Initialisation de ${REPOSITORY_FULL_NAME}"
    print_info "Type : ${PROJECT_TYPE} — $(describe_project_type "${PROJECT_TYPE}")"
    print_info "ci.yml : $(ci_file_source)"

    if [ "${DRY_RUN}" = true ]; then
        print_warning 'Simulation : rien ne sera modifié, ni sur GitHub ni dans le projet.'
    fi
}

print_final_reminders() {
    print_step 'Reste à faire à la main'
    print_type_reminders "${PROJECT_TYPE}"

    # A "gitflow only" project never publishes a version: its tags do not matter.
    if ! is_gitflow_only_type "${PROJECT_TYPE}"; then
        print_info 'Projet qui a déjà une version : créer son tag vX.Y.Z sur main (GUIDE.md, étape 8).'
    fi

    print_info 'Dependabot, si utilisé : target-branch dev et prefix chore(deps) (GUIDE.md, étape 9).'
    print_info "Tester toute la chaîne : ${DOCUMENTATION_URL}/GUIDE.md (étape 10)."
}

print_outcome() {
    echo >&2

    if [ "${HAS_FAILED_STEPS}" = true ]; then
        print_error 'Terminé avec des erreurs : voir les messages ci-dessus, puis relancer le script.'
        exit 1
    fi

    if [ "${DRY_RUN}" = true ]; then
        print_success "Simulation terminée : rien n'a été modifié."
        return 0
    fi

    print_success "Dépôt ${REPOSITORY_FULL_NAME} prêt."
}

# A hidden question (a token) may have turned off the echo of the terminal.
stop_on_interruption() {
    stty echo 2> /dev/null || true
    echo >&2
    print_warning 'Interrompu : relancer le script pour reprendre, chaque étape déjà faite est simplement revérifiée.'
    exit 130
}

#======#
# Main #
#======#

main() {
    trap stop_on_interruption INT

    parse_arguments "$@"
    check_project_type_is_known "${PROJECT_TYPE}"
    check_options_fit_project_type
    resolve_project_directory
    check_required_tools
    resolve_repository
    check_repository_name
    print_plan

    ensure_repository_exists
    configure_merge_settings
    configure_actions_permissions
    configure_secrets

    deliver_ci_file
    ensure_ci_file_is_on_main
    check_default_branch_is_main
    ensure_dev_branch

    configure_rulesets

    print_final_reminders
    print_outcome
}

main "$@"
