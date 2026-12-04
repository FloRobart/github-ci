#!/usr/bin/env bash
#
# Reads and changes on GitHub, through the GitHub CLI, for init-repository.sh. This file
# is sourced, never executed.
#
# Every read answers "not found" while REPOSITORY_EXISTS is false: this only happens in
# dry-run mode, where a missing repository is not created.

#=======#
# Tools #
#=======#

check_required_tools() {
    local tool

    for tool in gh jq; do
        if ! command -v "${tool}" > /dev/null 2>&1; then
            stop_with_error "${tool} n'est pas installé."
        fi
    done

    if ! gh auth status > /dev/null 2>&1; then
        stop_with_error "GitHub CLI n'est pas connecté : lancer « gh auth login »."
    fi
}

read_authenticated_user() {
    gh api user --jq .login
}

#=========#
# Changes #
#=========#

# Runs a command that changes something, then tells it is done. In dry-run mode, only
# tells what it would do.
apply_change() {
    local description="$1"
    shift

    if [ "${DRY_RUN}" = true ]; then
        print_simulation "${description}"
        return 0
    fi

    if ! "$@"; then
        print_error "Échec : ${description}"
        return 1
    fi

    print_success "${description}"
}

#============#
# Repository #
#============#

# Succeeds when the repository exists. Stops on any other error than "not found", so
# that a repository GitHub could not read is never created a second time.
repository_exists() {
    local error_output

    if error_output=$(gh api "repos/${REPOSITORY_FULL_NAME}" --silent 2>&1); then
        return 0
    fi

    if [[ "${error_output}" == *"HTTP 404"* ]]; then
        return 1
    fi

    stop_with_error "Impossible de lire le dépôt ${REPOSITORY_FULL_NAME} : ${error_output}"
}

read_default_branch() {
    gh api "repos/${REPOSITORY_FULL_NAME}" --jq .default_branch
}

#==========#
# Branches #
#==========#

branch_exists() {
    local branch="$1"

    if [ "${REPOSITORY_EXISTS}" = false ]; then
        return 1
    fi

    gh api "repos/${REPOSITORY_FULL_NAME}/branches/${branch}" --silent > /dev/null 2>&1
}

file_exists_on_branch() {
    local branch="$1"
    local file_path="$2"

    if [ "${REPOSITORY_EXISTS}" = false ]; then
        return 1
    fi

    gh api "repos/${REPOSITORY_FULL_NAME}/contents/${file_path}?ref=${branch}" --silent > /dev/null 2>&1
}

# Prints the content of a file on a branch, or nothing when it cannot be read.
read_file_on_branch() {
    local branch="$1"
    local file_path="$2"

    if [ "${REPOSITORY_EXISTS}" = false ]; then
        return 0
    fi

    gh api "repos/${REPOSITORY_FULL_NAME}/contents/${file_path}?ref=${branch}" \
        --header 'Accept: application/vnd.github.raw' 2> /dev/null || true
}

create_branch_from() {
    local source_branch="$1"
    local new_branch="$2"

    local commit_sha
    commit_sha=$(gh api "repos/${REPOSITORY_FULL_NAME}/git/ref/heads/${source_branch}" --jq .object.sha)

    gh api --method POST "repos/${REPOSITORY_FULL_NAME}/git/refs" --silent \
        -f "ref=refs/heads/${new_branch}" \
        -f "sha=${commit_sha}"
}

#=========#
# Secrets #
#=========#

# Prints the names of the secrets of one application ("actions" or "dependabot"), one
# per line.
list_existing_secret_names() {
    local secret_application="$1"

    if [ "${REPOSITORY_EXISTS}" = false ]; then
        return 0
    fi

    gh secret list --repo "${REPOSITORY_FULL_NAME}" --app "${secret_application}" --json name --jq '.[].name'
}

# The value comes from the standard input: a command line can be read by the other users
# of the machine, a pipe cannot.
set_secret_from_standard_input() {
    local secret_name="$1"
    local secret_application="$2"

    gh secret set "${secret_name}" --repo "${REPOSITORY_FULL_NAME}" --app "${secret_application}" > /dev/null
}

#==========#
# Rulesets #
#==========#

# Prints the id of the ruleset with this name, or nothing when there is none. Prints
# nothing either when GitHub refuses to list the rulesets: creating one then fails with
# GitHub's own explanation.
find_ruleset_id() {
    local ruleset_name="$1"

    if [ "${REPOSITORY_EXISTS}" = false ]; then
        return 0
    fi

    gh api "repos/${REPOSITORY_FULL_NAME}/rulesets" \
        --jq ".[] | select(.name == \"${ruleset_name}\") | .id" 2> /dev/null || true
}
