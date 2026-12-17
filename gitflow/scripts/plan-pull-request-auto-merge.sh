#!/usr/bin/env bash
#
# Decides whether the CI turns on auto-merge for a pull request. Prints "key=value" lines
# meant for $GITHUB_OUTPUT, and the reason of the decision on the standard error, so that
# it shows in the log of the run. Nothing is called on GitHub: this script only reads its
# environment.
#
#   Towards dev (feature/*, fix/*, dependabot/*, main…)  →  auto-merge
#   hotfix/* → main                                       →  auto-merge, with GITFLOW_TOKEN only
#   release/* → main                                      →  never: merged by hand
#   Towards any other branch                              →  never
#   Draft, or pull request of a fork                      →  never
#
# The branch flow itself is not checked here: a pull request that breaks the gitflow gets
# auto-merge, but its "Gitflow / Checks" fails and GitHub never merges it.
#
# Printed key:
#
#   auto-merge  "true" or "false"
#
# Usage: SOURCE_BRANCH=<branch> TARGET_BRANCH=<branch>
#        SOURCE_REPOSITORY=<owner/repository> TARGET_REPOSITORY=<owner/repository>
#        IS_DRAFT=<true|false> HAS_GITFLOW_TOKEN=<true|false>
#        plan-pull-request-auto-merge.sh

set -o errexit -o nounset -o pipefail

main() {
    # The code of a fork must be read before being merged. Its pull request has neither
    # the secrets nor a token allowed to write anyway.
    if [ "${SOURCE_REPOSITORY}" != "${TARGET_REPOSITORY}" ]; then
        refuse_auto_merge "Pull request d'un fork (${SOURCE_REPOSITORY}) : pas d'auto-merge, elle se relit puis se merge à la main."
        return
    fi

    if [ "${IS_DRAFT}" = true ]; then
        refuse_auto_merge "Pull request en brouillon : pas d'auto-merge. Il s'active au premier push qui suit « Ready for review »."
        return
    fi

    case "${TARGET_BRANCH}" in
        dev) accept_auto_merge ;;
        main) plan_auto_merge_towards_main ;;
        *) refuse_auto_merge "Pull request vers ${TARGET_BRANCH} : pas d'auto-merge. Sans ruleset ni vérification obligatoire, GitHub la mergerait sur-le-champ." ;;
    esac
}

# Merging into main publishes a version, so it needs more care than merging into dev.
plan_auto_merge_towards_main() {
    # Its merge publishes the final version: the release candidates are tested first.
    if [[ "${SOURCE_BRANCH}" == release/* ]]; then
        refuse_auto_merge "Pull request de release : pas d'auto-merge. Son merge publie la version finale, à faire à la main une fois les release candidates validées."
        return
    fi

    # GitHub starts no workflow on a merge done through the default token of the Actions:
    # the version would never be published.
    if [ "${HAS_GITFLOW_TOKEN}" != true ]; then
        refuse_auto_merge "Pull request vers main sans le secret GITFLOW_TOKEN : pas d'auto-merge. Un merge fait par le jeton par défaut des Actions ne lancerait pas la publication de la version."
        return
    fi

    accept_auto_merge
}

accept_auto_merge() {
    echo "Auto-merge : ${SOURCE_BRANCH} → ${TARGET_BRANCH} sera mergée dès que ses vérifications passent." >&2
    echo 'auto-merge=true'
}

refuse_auto_merge() {
    local reason="$1"

    echo "${reason}" >&2
    echo 'auto-merge=false'
}

main "$@"
