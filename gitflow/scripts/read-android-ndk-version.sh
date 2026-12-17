#!/usr/bin/env bash
#
# Prints the version of the Android NDK that the build of a Flutter project needs, read in
# android/app/build.gradle.kts or android/app/build.gradle. Run from the root of the project,
# with the Flutter SDK on the PATH.
#
#   ndkVersion = flutter.ndkVersion  →  the NDK version of the Flutter SDK on the PATH
#   ndkVersion = "28.2.13676358"     →  that version
#   anything else (no ndkVersion, a variable, several values)
#                                    →  nothing, with a warning
#
# The android job of flutter.yml installs this NDK before the build, as F-Droid does from
# the "ndk" field of its recipe. Left to the Android Gradle plugin, the NDK is downloaded in
# the middle of the build, in a single attempt: a broken download then stops the build
# ("Archive is not a ZIP archive").
#
# Usage: read-android-ndk-version.sh

set -o errexit -o nounset -o pipefail

readonly GRADLE_FILES=(android/app/build.gradle.kts android/app/build.gradle)
readonly NDK_VERSION_PATTERN='[0-9]+(\.[0-9]+)+'

main() {
    local ndk_version
    ndk_version=$(read_declared_ndk_version)

    if [ "${ndk_version}" = 'flutter.ndkVersion' ]; then
        ndk_version=$(read_flutter_ndk_version)
    fi

    if [[ ! "${ndk_version}" =~ ^${NDK_VERSION_PATTERN}$ ]]; then
        warn_about_unknown_ndk_version
        return
    fi

    echo "${ndk_version}"
}

# Prints every distinct value given to ndkVersion, without quotes, one per line: either
# 'ndkVersion = flutter.ndkVersion', or a plain version such as 'ndkVersion = "28.2.13676358"'
# (Kotlin) or 'ndkVersion "28.2.13676358"' (Groovy).
read_declared_ndk_version() {
    local gradle_file
    for gradle_file in "${GRADLE_FILES[@]}"; do
        if [ -f "${gradle_file}" ]; then
            sed --quiet --regexp-extended \
                "s/^[[:space:]]*ndkVersion[[:space:]]*=?[[:space:]]*[\"']?([^\"'[:space:]]+).*/\1/p" \
                "${gradle_file}"
        fi
    done | sort --unique
}

# Prints the NDK version that the Flutter Gradle plugin gives as flutter.ndkVersion, read in
# the sources of the Flutter SDK on the PATH: 'val ndkVersion: String = "28.2.13676358"'.
read_flutter_ndk_version() {
    local flutter_executable
    flutter_executable=$(command -v flutter) || return 0

    local flutter_root
    flutter_root=$(readlink --canonicalize "${flutter_executable}")
    flutter_root=$(dirname "$(dirname "${flutter_root}")")

    local plugin_sources="${flutter_root}/packages/flutter_tools/gradle/src/main"
    if [ ! -d "${plugin_sources}" ]; then
        return
    fi

    find "${plugin_sources}" -name '*.kt' -exec sed --quiet --regexp-extended \
        's/^[[:space:]]*val ndkVersion[^=]*=[[:space:]]*"([^"]+)".*/\1/p' {} + \
        | sort --unique
}

warn_about_unknown_ndk_version() {
    echo "::warning title=Version du NDK introuvable::android/app/build.gradle(.kts) ne donne pas un seul ndkVersion lisible (ndkVersion = flutter.ndkVersion, ou une version en toutes lettres) : le NDK n'est pas installé avant le build. Le plugin Android le télécharge alors lui-même, en plein build et en un seul essai : un téléchargement raté arrête le build." >&2
}

main "$@"
