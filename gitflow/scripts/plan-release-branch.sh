#!/usr/bin/env bash
#
# Decides which release branch the button creates on a "gitflow only" project: a project
# that follows the gitflow without building nor publishing anything (no type CI). Prints
# "key=value" lines meant for $GITHUB_OUTPUT. Nothing is written: this script only reads
# the git history.
#
#   Button on dev  →  release/vX.Y.Z to create from dev, then its pull request towards main
#   Anywhere else  →  refused
#
# Such a project never tags a version, so the version is always the first one, 1.0.0:
# it does not matter, the release branch only keeps the same flow as the other projects.
# A project that has version tags gets the version computed from its commits, the one
# that gitflow-checks.yml expects on its release branch.
#
# Printed keys:
#
#   version         "1.0.0"
#   release-branch  "release/v1.0.0"
#
# Usage: EVENT_NAME=<github event> BRANCH_NAME=<branch> plan-release-branch.sh
# The remote branches ("origin/...") and every tag must have been fetched.

set -o errexit -o nounset -o pipefail

SCRIPTS_DIRECTORY="$(cd "$(dirname "$0")" && pwd)"
readonly SCRIPTS_DIRECTORY

source "${SCRIPTS_DIRECTORY}/common.sh"

main() {
    if [ "${EVENT_NAME}" != 'workflow_dispatch' ] || [ "${BRANCH_NAME}" != 'dev' ]; then
        fail 'Bouton refusé' "La branche de release se crée avec le bouton (Run workflow) sur dev, pas sur « ${EVENT_NAME} » de ${BRANCH_NAME}."
    fi

    refuse_when_dev_has_nothing_new

    local version
    version=$("${SCRIPTS_DIRECTORY}/compute-next-version.sh")

    local release_branch="release/v${version}"
    refuse_when_a_release_is_in_progress "${release_branch}"

    echo "version=${version}"
    echo "release-branch=${release_branch}"
}

#===============#
# Gitflow rules #
#===============#

# A release must bring something to main. Merge commits do not count: a back-merge
# main → dev alone brings nothing new.
refuse_when_dev_has_nothing_new() {
    local new_commit_count
    new_commit_count=$(git rev-list --count --no-merges origin/main..HEAD)

    if [ "${new_commit_count}" -gt 0 ]; then
        return
    fi

    fail 'Rien à publier' "dev ne contient aucun commit absent de main : il n'y a rien à mettre dans une release."
}

# Only one release at a time, as on the other projects.
#
#   Release branch already merged into main  →  ignored, unless it has the name of the
#                                               branch to create: it must be deleted first
#   Branch to create, already holding dev    →  accepted: a re-run of the same button
#   Any other release branch                 →  refused: a release is in progress
refuse_when_a_release_is_in_progress() {
    local new_release_branch="$1"

    local release_branch
    for release_branch in $(git branch --remotes --list 'origin/release/*' --format='%(refname:lstrip=3)'); do
        if git merge-base --is-ancestor "origin/${release_branch}" origin/main; then
            if [ "${release_branch}" = "${new_release_branch}" ]; then
                fail 'Ancienne branche de release' "${release_branch} est déjà mergée dans main mais n'a pas été supprimée. Supprimez-la, puis relancez le bouton. Pour que GitHub la supprime tout seul au merge : Settings → General → Automatically delete head branches."
            fi

            continue
        fi

        if [ "${release_branch}" = "${new_release_branch}" ] && git merge-base --is-ancestor HEAD "origin/${release_branch}"; then
            continue
        fi

        fail 'Release déjà en cours' "${release_branch} n'est pas encore mergée dans main. Mergez sa pull request, ou fermez-la et supprimez la branche pour l'abandonner, puis relancez le bouton."
    done
}

main "$@"
