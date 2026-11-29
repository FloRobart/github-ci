#!/usr/bin/env bash
#
# Creation and settings of the repository, for init-repository.sh. This file is sourced,
# never executed. The settings are the ones of GUIDE.md, step 4.

#============#
# Repository #
#============#

# Creates the repository when it does not exist, after asking. Sets REPOSITORY_EXISTS.
ensure_repository_exists() {
    print_step "Dépôt ${REPOSITORY_FULL_NAME}"

    REPOSITORY_EXISTS=true
    if repository_exists; then
        print_success 'Le dépôt existe sur GitHub.'
        return 0
    fi

    REPOSITORY_EXISTS=false
    print_warning "Le dépôt n'existe pas encore sur GitHub."

    if [ "${DRY_RUN}" = true ]; then
        print_simulation "Créer le dépôt ${REPOSITORY_FULL_NAME} (${REPOSITORY_VISIBILITY})"
        return 0
    fi

    if ! ask_yes_no "Le créer, en ${REPOSITORY_VISIBILITY} ?" yes; then
        stop_with_error 'Arrêt : le dépôt doit exister pour être configuré.'
    fi

    apply_change "Dépôt ${REPOSITORY_FULL_NAME} créé (${REPOSITORY_VISIBILITY})" \
        gh repo create "${REPOSITORY_FULL_NAME}" "--${REPOSITORY_VISIBILITY}"
    REPOSITORY_EXISTS=true
}

#===============#
# Pull requests #
#===============#

# Merge commits only: the git flow compares the histories of main and dev, that a squash
# or a rebase would rewrite.
configure_merge_settings() {
    print_step 'Pull requests (Settings → General)'

    apply_change 'Merge commits uniquement, auto-merge autorisé, branches supprimées après merge' \
        gh api --method PATCH "repos/${REPOSITORY_FULL_NAME}" --silent \
            -F allow_merge_commit=true \
            -F allow_squash_merge=false \
            -F allow_rebase_merge=false \
            -F allow_auto_merge=true \
            -F delete_branch_on_merge=true
}

#=========#
# Actions #
#=========#

configure_actions_permissions() {
    print_step 'GitHub Actions (Settings → Actions → General)'

    # The CI opens the release and back-merge pull requests itself. The default token stays
    # read-only: the ci.yml of the project asks for the permissions it needs.
    apply_change 'Jeton par défaut en lecture seule, Actions autorisées à créer des pull requests' \
        gh api --method PUT "repos/${REPOSITORY_FULL_NAME}/actions/permissions/workflow" --silent \
            -f default_workflow_permissions=read \
            -F can_approve_pull_request_reviews=true

    apply_change "Actions autorisées : celles de GitHub, de ${REPOSITORY_OWNER}, et les actions tierces de la CI" \
        allow_selected_actions

    local action_pattern
    list_third_party_action_patterns | while read -r action_pattern; do
        print_info "• ${action_pattern}"
    done
}

# "selected" allows the actions of GitHub and of the owner of the repository. The other
# ones are allowed one by one.
#
# Explicit "return": run by apply_change inside an "if", where errexit does not apply.
allow_selected_actions() {
    gh api --method PUT "repos/${REPOSITORY_FULL_NAME}/actions/permissions" --silent \
        -F enabled=true \
        -f allowed_actions=selected \
        || return 1

    list_third_party_action_patterns \
        | jq --raw-input --slurp '{
              github_owned_allowed: true,
              verified_allowed: false,
              patterns_allowed: (split("\n") | map(select(length > 0)))
          }' \
        | gh api --method PUT "repos/${REPOSITORY_FULL_NAME}/actions/permissions/selected-actions" --silent --input -
}

# Prints the actions used by the workflows of this repository that are neither GitHub's
# nor the owner's, as "owner/action@*". Read from their "uses:" lines, so that the list
# follows the workflows by itself.
list_third_party_action_patterns() {
    grep --no-filename --only-matching --extended-regexp 'uses: [A-Za-z0-9_.-]+/[A-Za-z0-9_./-]+@' \
            "${GITHUB_CI_DIRECTORY}"/.github/workflows/*.yml \
            "${GITHUB_CI_DIRECTORY}"/gitflow/scripts/action.yml \
        | sed --regexp-extended 's/^uses: //; s/@$/@*/' \
        | { grep --invert-match --ignore-case --extended-regexp "^(actions|github|${REPOSITORY_OWNER})/" || true; } \
        | sort --unique
}
