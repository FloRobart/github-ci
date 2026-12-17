#!/usr/bin/env bash
#
# Turns on auto-merge for a pull request. GitHub then merges it by itself, with a merge
# commit, as soon as every required check of the ruleset passes. When the pull request can
# already be merged, it is merged right away. Running it again on the same pull request
# changes nothing.
#
# A refusal from GitHub only gives a warning: the pull request can still be merged by hand.
#
# Usage: enable-pull-request-auto-merge.sh <pull request number>
# Needs GH_TOKEN and GH_REPO ("owner/repository").

set -o errexit -o nounset -o pipefail

main() {
    local pull_request_number="$1"

    # "--merge" keeps a merge commit: the version is computed from the commits as they are,
    # and dev and main must share their history.
    if gh pr merge "${pull_request_number}" --auto --merge; then
        echo "Auto-merge activé sur la pull request #${pull_request_number}."
        return
    fi

    echo "::warning title=Auto-merge non activé::GitHub a refusé l'auto-merge de la pull request #${pull_request_number}. Vérifier que Settings → General → Allow auto-merge est coché, puis la merger à la main."
}

main "$@"
