#!/usr/bin/env bash
#
# Asking and storing the secrets of the repository, for init-repository.sh. This file is
# sourced, never executed. The groups of secrets themselves are in secret-groups.sh.
#
# A secret is described by one "NAME|kind|question|default value" line, where the kind
# tells how its value is asked:
#
#   text     typed and shown on the screen
#   hidden   typed without being shown: passwords and tokens
#   file     the content of a file, for example a JSON key
#   base64   the content of a binary file, encoded in base64, for example a keystore
#   boolean  true or false
#
# The values only go through variables and the standard input of "gh secret set", never
# through a command line that the other users of the machine could read.

readonly QUESTION_CONFIGURE_ONE_SECRET='Le configurer maintenant ?'
readonly QUESTION_CONFIGURE_SECRETS='Les configurer maintenant ?'

# Names of the Actions secrets the repository already has, one per line.
EXISTING_SECRET_NAMES=''

# Filled by collect_secret_values, in the same order.
COLLECTED_SECRET_NAMES=()
COLLECTED_SECRET_VALUES=()

#======#
# Step #
#======#

configure_secrets() {
    print_step 'Secrets (Settings → Secrets and variables → Actions)'

    if [ "${SKIP_SECRETS}" = true ]; then
        print_skip 'Ignorés (--skip-secrets).'
        return 0
    fi

    EXISTING_SECRET_NAMES=$(list_existing_secret_names actions)

    configure_gitflow_token_secrets

    local secret_groups secret_group
    read -r -a secret_groups <<< "$(secret_groups_of_type "${PROJECT_TYPE}")"

    for secret_group in "${secret_groups[@]}"; do
        "configure_${secret_group}_secrets"
    done
}

#=======#
# Group #
#=======#

print_secret_group() {
    local title="$1"
    local documentation_url="$2"

    echo >&2
    echo "  ${COLOR_BOLD}${title}${COLOR_RESET} ${COLOR_GREY}${documentation_url}${COLOR_RESET}" >&2
}

# Asks the secrets of one group, then stores them all, or none of them when a value is
# left empty: the CI fails on an incomplete group, a signing key without its password
# for example.
#
# Usage: configure_secret_group <applications> <question> <default answer> <secret>...
#   applications    "actions", or "actions dependabot" for the secrets that the pull
#                   requests of Dependabot need too
#   default answer  "yes" or "no"
configure_secret_group() {
    local secret_applications="$1"
    local question="$2"
    local default_answer="$3"
    shift 3

    if all_secrets_exist "$@"; then
        print_success "Déjà définis : $(list_secret_names "$@")."
        question='Les remplacer ?'
        default_answer=no
    fi

    if [ "${DRY_RUN}" = true ]; then
        print_simulation "Demander « ${question} », puis $(list_secret_names "$@")"
        return 0
    fi

    if ! ask_yes_no "${question}" "${default_answer}"; then
        print_skip 'Ignorés : relancer le script pour les ajouter plus tard.'
        return 0
    fi

    if ! collect_secret_values "$@"; then
        print_skip "Valeur vide : rien n'est enregistré pour ce groupe."
        return 0
    fi

    store_collected_secrets "${secret_applications}"
}

all_secrets_exist() {
    local secret_specification

    for secret_specification in "$@"; do
        if ! grep --quiet --line-regexp --fixed-strings "${secret_specification%%|*}" <<< "${EXISTING_SECRET_NAMES}"; then
            return 1
        fi
    done

    return 0
}

# Prints the names of the secrets, separated by commas.
list_secret_names() {
    local secret_specification
    local secret_names=()

    for secret_specification in "$@"; do
        secret_names+=("${secret_specification%%|*}")
    done

    printf '%s, ' "${secret_names[@]}" | sed 's/, $//'
}

#========#
# Values #
#========#

# Fails as soon as one value is left empty.
collect_secret_values() {
    COLLECTED_SECRET_NAMES=()
    COLLECTED_SECRET_VALUES=()

    local secret_specification secret_value
    for secret_specification in "$@"; do
        secret_value=$(ask_secret_value "${secret_specification}")

        if [ -z "${secret_value}" ]; then
            return 1
        fi

        COLLECTED_SECRET_NAMES+=("${secret_specification%%|*}")
        COLLECTED_SECRET_VALUES+=("${secret_value}")
    done
}

# Prints the value of one secret, asked as its kind says.
ask_secret_value() {
    local secret_specification="$1"

    local secret_name kind question default_value
    IFS='|' read -r secret_name kind question default_value <<< "${secret_specification}"

    local full_question="${secret_name} — ${question}"

    case "${kind}" in
        text) ask_text "${full_question}" "${default_value}" ;;
        hidden) ask_hidden_text "${full_question}" ;;
        file) read_file_content "$(ask_file_path "${full_question}")" ;;
        base64) read_file_as_base64 "$(ask_file_path "${full_question}")" ;;
        boolean) ask_boolean "${full_question}" "${default_value}" ;;
        *) stop_with_error "Genre de secret inconnu : « ${kind} » pour ${secret_name}." ;;
    esac
}

# Prints nothing for an empty path: the user left the question empty.
read_file_content() {
    local file_path="$1"

    if [ -z "${file_path}" ]; then
        return 0
    fi

    cat "${file_path}"
}

read_file_as_base64() {
    local file_path="$1"

    if [ -z "${file_path}" ]; then
        return 0
    fi

    base64 < "${file_path}" | tr -d '\n'
}

#=========#
# Storage #
#=========#

store_collected_secrets() {
    local secret_applications
    read -r -a secret_applications <<< "$1"

    local secret_index secret_application
    for secret_index in "${!COLLECTED_SECRET_NAMES[@]}"; do
        for secret_application in "${secret_applications[@]}"; do
            store_secret "${COLLECTED_SECRET_NAMES[secret_index]}" "${COLLECTED_SECRET_VALUES[secret_index]}" "${secret_application}"
        done
    done
}

store_secret() {
    local secret_name="$1"
    local secret_value="$2"
    local secret_application="$3"

    printf '%s' "${secret_value}" \
        | apply_change "Secret ${secret_name} enregistré (${secret_application})" \
            set_secret_from_standard_input "${secret_name}" "${secret_application}"
}
