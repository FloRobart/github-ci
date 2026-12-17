#!/usr/bin/env bash
#
# Installs a version of the Android NDK in $ANDROID_HOME/ndk/<version>, with the sdkmanager on
# the PATH, in up to three attempts. Meant for the image of F-Droid, whose sdkmanager is the
# one of F-Droid (gitlab.com/fdroid/sdkmanager), not the one of Google.
#
# The sdkmanager of F-Droid tries again when a connection fails, but not when a download is
# cut short: the archive is then broken, and the installation stops ("Archive is not a ZIP
# archive"), even though the same download works a moment later. Between two attempts, the
# NDK archive left in its cache is deleted, so that the next attempt downloads it again
# instead of unzipping the broken one. A failed attempt never leaves a half installed NDK:
# sdkmanager unzips in a temporary folder, then moves the result.
#
# Usage: install-android-ndk.sh <NDK version, for example "28.2.13676358">
#
#   NDK_INSTALL_RETRY_DELAY_SECONDS   wait between two attempts, 30 seconds by default

set -o errexit -o nounset -o pipefail

readonly MAXIMUM_ATTEMPT_COUNT=3
readonly RETRY_DELAY_SECONDS="${NDK_INSTALL_RETRY_DELAY_SECONDS:-30}"

# Where the sdkmanager of F-Droid keeps the archives it downloads, for example
# android-ndk-r28c-linux.zip.
readonly SDKMANAGER_CACHE_DIRECTORY="${HOME}/.cache/sdkmanager"

main() {
    local ndk_version="$1"

    local attempt
    for attempt in $(seq 1 "${MAXIMUM_ATTEMPT_COUNT}"); do
        if sdkmanager "ndk;${ndk_version}"; then
            return
        fi

        if [ "${attempt}" -eq "${MAXIMUM_ATTEMPT_COUNT}" ]; then
            report_failed_installation "${ndk_version}"
            exit 1
        fi

        warn_about_failed_attempt "${attempt}"
        delete_cached_ndk_archives
        sleep "${RETRY_DELAY_SECONDS}"
    done
}

delete_cached_ndk_archives() {
    rm -f "${SDKMANAGER_CACHE_DIRECTORY}"/android-ndk-*.zip
}

warn_about_failed_attempt() {
    local attempt="$1"

    echo "::warning title=Installation du NDK ratée::Essai ${attempt} sur ${MAXIMUM_ATTEMPT_COUNT} raté (voir les messages de sdkmanager ci-dessus) : nouvel essai dans ${RETRY_DELAY_SECONDS} secondes." >&2
}

report_failed_installation() {
    local ndk_version="$1"

    echo "::error title=NDK non installé::sdkmanager n'a pas installé le NDK ${ndk_version} en ${MAXIMUM_ATTEMPT_COUNT} essais : voir ses messages ci-dessus. Le build n'est pas lancé." >&2
}

main "$@"
