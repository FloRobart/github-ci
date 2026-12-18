#!/usr/bin/env bash
#
# Prints the "Build-Depends:" field of DEBIAN/control on one line, for example
# "libsecret-1-dev, libfoo-dev (>= 1.2)": the Debian packages that the Linux build of a
# Flutter application needs beside the build tools of Flutter, such as the libraries of its
# plugins (libsecret-1-dev for flutter_secure_storage). Run from the root of the project.
#
# The field follows the syntax of Depends, versions and alternatives included: the callers
# give it as it is to "apt-get satisfy". It may continue on the next lines, which start with
# a space. Prints nothing when the field, or DEBIAN/control itself, is missing.
#
# The field only serves the build: build-debian-package.sh removes it from the package.
#
# Usage: read-debian-build-dependencies.sh

set -o errexit -o nounset -o pipefail

SCRIPTS_DIRECTORY="$(cd "$(dirname "$0")" && pwd)"
readonly SCRIPTS_DIRECTORY

source "${SCRIPTS_DIRECTORY}/common.sh"

readonly BUILD_DEPENDENCIES_FIELD='Build-Depends'

main() {
    if [ ! -f "${DEBIAN_CONTROL_FILE}" ]; then
        return
    fi

    join_continuation_lines < "${DEBIAN_CONTROL_FILE}" | read_debian_control_field "${BUILD_DEPENDENCIES_FIELD}"
}

# A field may continue on the next lines, which start with a space or a tab: they are put
# back on the line of their field, which can then be read as a one-line field.
join_continuation_lines() {
    sed --null-data --regexp-extended 's/\n[[:blank:]]+/ /g'
}

main "$@"
