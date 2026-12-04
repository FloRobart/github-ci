#!/usr/bin/env bash
#
# Branch protections of the repository, for init-repository.sh. This file is sourced,
# never executed. They are the rulesets of gitflow/rulesets/, see GUIDE.md, step 7.
#
# Applied last: once they are active, nobody can push directly on main and dev any more.

readonly RULESETS_DIRECTORY="${GITHUB_CI_DIRECTORY}/gitflow/rulesets"

# Every protected branches ruleset: only one of them fits a repository.
readonly PROTECTED_BRANCHES_RULESET_FILES=(
    "${RULESETS_DIRECTORY}/protected-branches.json"
    "${RULESETS_DIRECTORY}/protected-branches-type-ci.json"
    "${RULESETS_DIRECTORY}/protected-branches-gitflow-only.json"
)

configure_rulesets() {
    print_step 'Protections de branches (Settings → Rules → Rulesets)'

    local protected_branches_ruleset
    protected_branches_ruleset=$(protected_branches_ruleset_file)

    apply_ruleset "${protected_branches_ruleset}"
    apply_ruleset "${RULESETS_DIRECTORY}/branch-names.json"
    warn_about_other_protected_branches_rulesets "${protected_branches_ruleset}"
}

# The names of the checks depend on what ci.yml calls, and each naming has its own ruleset:
#
#   auto.yml                         →  "ci / Project / …"  protected-branches.json
#   a type CI directly (--type-ci)   →  "ci / …"            protected-branches-type-ci.json
#   gitflow-checks.yml (gitflow)     →  "ci / Checks"       protected-branches-gitflow-only.json
protected_branches_ruleset_file() {
    if is_gitflow_only_type "${PROJECT_TYPE}"; then
        echo "${RULESETS_DIRECTORY}/protected-branches-gitflow-only.json"
        return 0
    fi

    if [ "${USE_TYPE_CI}" = true ]; then
        echo "${RULESETS_DIRECTORY}/protected-branches-type-ci.json"
        return 0
    fi

    echo "${RULESETS_DIRECTORY}/protected-branches.json"
}

read_ruleset_name() {
    local ruleset_file="$1"

    jq --raw-output .name "${ruleset_file}"
}

# Creates the ruleset, or updates the one with the same name: running the script again
# brings the repository back to the files of gitflow/rulesets/.
apply_ruleset() {
    local ruleset_file="$1"

    local ruleset_name ruleset_id
    ruleset_name=$(read_ruleset_name "${ruleset_file}")
    ruleset_id=$(find_ruleset_id "${ruleset_name}")

    if [ -n "${ruleset_id}" ]; then
        apply_change "Ruleset « ${ruleset_name} » mis à jour" \
            gh api --method PUT "repos/${REPOSITORY_FULL_NAME}/rulesets/${ruleset_id}" --silent --input "${ruleset_file}" \
            || explain_ruleset_failure
        return 0
    fi

    apply_change "Ruleset « ${ruleset_name} » créé" \
        gh api --method POST "repos/${REPOSITORY_FULL_NAME}/rulesets" --silent --input "${ruleset_file}" \
        || explain_ruleset_failure
}

explain_ruleset_failure() {
    HAS_FAILED_STEPS=true
    print_info 'Sur un compte GitHub Free, les rulesets ne marchent que sur un dépôt public : le rendre public, ou passer à GitHub Pro.'
}

# Two protected branches rulesets together would wait for checks that never come: only
# one of the namings exists. The other ones are never deleted by the script.
warn_about_other_protected_branches_rulesets() {
    local applied_ruleset_file="$1"

    local ruleset_file ruleset_name
    for ruleset_file in "${PROTECTED_BRANCHES_RULESET_FILES[@]}"; do
        if [ "${ruleset_file}" = "${applied_ruleset_file}" ]; then
            continue
        fi

        ruleset_name=$(read_ruleset_name "${ruleset_file}")

        if [ -z "$(find_ruleset_id "${ruleset_name}")" ]; then
            continue
        fi

        print_warning "Le ruleset « ${ruleset_name} » existe aussi : il attend des vérifications qui ne viendront jamais. Le supprimer dans Settings → Rules → Rulesets."
    done
}
