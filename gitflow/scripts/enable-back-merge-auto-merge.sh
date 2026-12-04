#!/usr/bin/env bash
#
# Turns on auto-merge for the open back-merge pull request main → dev. GitHub then merges
# it by itself, with a merge commit, as soon as every required check of the ruleset passes.
# When the pull request can already be merged, it is merged right away.
#
# Nothing to do when no back-merge pull request is open: dev already contains main, or dev
# does not exist yet. A refusal from GitHub only gives a warning: the version is already
# published at this point, and the pull request can still be merged by hand.
#
# Usage: enable-back-merge-auto-merge.sh
# Needs GH_TOKEN and GH_REPO ("owner/repository").

set -o errexit -o nounset -o pipefail

readonly HEAD_BRANCH='main'
readonly BASE_BRANCH='dev'

main() {
    local pull_request_number
    pull_request_number=$(find_open_back_merge_pull_request)

    if [ -z "${pull_request_number}" ]; then
        echo "Aucune pull request ${HEAD_BRANCH} → ${BASE_BRANCH} ouverte : rien à merger."
        return
    fi

    # "--merge" keeps a merge commit: dev and main must share their history.
    if gh pr merge "${pull_request_number}" --auto --merge; then
        echo "Auto-merge activé sur la pull request #${pull_request_number}."
        return
    fi

    echo "::warning title=Auto-merge non activé::GitHub a refusé l'auto-merge de la pull request #${pull_request_number} ${HEAD_BRANCH} → ${BASE_BRANCH}. Vérifier que Settings → General → Allow auto-merge est coché, puis la merger à la main."
}

# Prints the number of the open pull request main → dev, or nothing when there is none.
find_open_back_merge_pull_request() {
    gh pr list --head "${HEAD_BRANCH}" --base "${BASE_BRANCH}" --state open --json number --jq '.[0].number // empty'
}

main "$@"
