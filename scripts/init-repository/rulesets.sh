#!/usr/bin/env bash
#
# Branch protections of the repository, for init-repository.sh. This file is sourced,
# never executed. They are the rulesets of gitflow/rulesets/, see GUIDE.md, step 7.
#
# Applied last: once they are active, nobody can push directly on main and dev any more.

readonly RULESETS_DIRECTORY="${GITHUB_CI_DIRECTORY}/gitflow/rulesets"

configure_rulesets() {
    print_step 'Protections de branches (Settings → Rules → Rulesets)'

    apply_ruleset "$(protected_branches_ruleset_file "${USE_TYPE_CI}")"
    apply_ruleset "${RULESETS_DIRECTORY}/branch-names.json"
    warn_about_other_protected_branches_ruleset
}

# The checks are named "ci / Project / …" when ci.yml calls auto.yml, and "ci / …" when
# it calls a type CI directly: each naming has its own ruleset.
#
# Usage: protected_branches_ruleset_file <"true" when ci.yml calls a type CI directly>
protected_branches_ruleset_file() {
    local calls_type_ci="$1"

    if [ "${calls_type_ci}" = true ]; then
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

# Both protected branches rulesets together would wait for checks that never come: only
# one of the two namings exists.
warn_about_other_protected_branches_ruleset() {
    local other_ruleset_file
    other_ruleset_file=$(protected_branches_ruleset_file true)

    if [ "${USE_TYPE_CI}" = true ]; then
        other_ruleset_file=$(protected_branches_ruleset_file false)
    fi

    local other_ruleset_name
    other_ruleset_name=$(read_ruleset_name "${other_ruleset_file}")

    if [ -z "$(find_ruleset_id "${other_ruleset_name}")" ]; then
        return 0
    fi

    print_warning "Le ruleset « ${other_ruleset_name} » existe aussi : il attend des vérifications qui ne viendront jamais. Le supprimer dans Settings → Rules → Rulesets."
}
