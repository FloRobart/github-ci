#!/usr/bin/env bash
#
# Tests of the gitflow scripts, run on throwaway git repositories.
# No network, no GitHub: only the scripts that work with git alone are tested, a local
# bare repository standing for GitHub. Needs jq, npm and dpkg-deb.
#
# Usage: gitflow/tests/run-tests.sh

set -o errexit -o nounset -o pipefail

SCRIPTS_DIRECTORY="$(cd "$(dirname "$0")/../scripts" && pwd)"
readonly SCRIPTS_DIRECTORY

WORKING_DIRECTORY="$(mktemp -d)"
readonly WORKING_DIRECTORY
trap 'rm -rf "${WORKING_DIRECTORY}"' EXIT

export PATH="${SCRIPTS_DIRECTORY}:${PATH}"
export GIT_AUTHOR_NAME='Test' GIT_AUTHOR_EMAIL='test@example.com'
export GIT_COMMITTER_NAME='Test' GIT_COMMITTER_EMAIL='test@example.com'

failed_test_count=0

#=========#
# Helpers #
#=========#

assert_equals() {
    local description="$1"
    local expected="$2"
    local actual="$3"

    if [ "${expected}" = "${actual}" ]; then
        echo "  ✔ ${description}"
        return
    fi

    echo "  ✘ ${description}"
    echo "      attendu : ${expected}"
    echo "      obtenu  : ${actual}"
    failed_test_count=$((failed_test_count + 1))
}

assert_contains() {
    local description="$1"
    local expected_part="$2"
    local actual="$3"

    if [[ "${actual}" == *"${expected_part}"* ]]; then
        echo "  ✔ ${description}"
        return
    fi

    echo "  ✘ ${description}"
    echo "      attendu dans : ${actual}"
    echo "      texte cherché : ${expected_part}"
    failed_test_count=$((failed_test_count + 1))
}

assert_succeeds() {
    local description="$1"
    shift

    if "$@" > /dev/null 2>&1; then
        echo "  ✔ ${description}"
        return
    fi

    echo "  ✘ ${description} (la commande a échoué)"
    failed_test_count=$((failed_test_count + 1))
}

assert_fails() {
    local description="$1"
    shift

    if ! "$@" > /dev/null 2>&1; then
        echo "  ✔ ${description}"
        return
    fi

    echo "  ✘ ${description} (la commande a réussi)"
    failed_test_count=$((failed_test_count + 1))
}

# Creates an empty commit with the given message on the current branch.
commit() {
    git commit --quiet --allow-empty --message "$1"
}

# Creates a remote repository and a clone of it, with main and dev, then moves into the clone.
create_project() {
    local project_name="$1"
    git init --quiet --bare --initial-branch=main "${WORKING_DIRECTORY}/${project_name}-remote.git"
    git clone --quiet "${WORKING_DIRECTORY}/${project_name}-remote.git" "${WORKING_DIRECTORY}/${project_name}" 2> /dev/null
    cd "${WORKING_DIRECTORY}/${project_name}"

    commit 'chore: initial commit'
    git push --quiet origin main
    git switch --quiet --create dev
    git push --quiet origin dev
}

# Merges a branch into the current one with a merge commit, like a GitHub pull request.
merge() {
    git merge --quiet --no-ff --no-edit "$1"
}

#=======#
# Tests #
#=======#

test_image_name() {
    echo 'to-image-name.sh'
    assert_equals 'minuscules' 'floraccess' "$(to-image-name.sh 'FlorAccess')"
    assert_equals 'séparateurs en tirets' 'my-api-server' "$(to-image-name.sh 'My_API.Server')"
    assert_equals 'tirets en trop' 'odd-name' "$(to-image-name.sh '--Odd  Name--')"
    assert_fails 'nom vide refusé' to-image-name.sh '___'
}

# Creates a new directory holding the given empty files, then moves into it. A file path
# may include folders, for example "DEBIAN/control".
move_into_new_project() {
    local project_directory
    project_directory=$(mktemp -d "${WORKING_DIRECTORY}/project-XXXX")
    cd "${project_directory}"

    local file_path
    for file_path in "$@"; do
        mkdir -p "$(dirname "${file_path}")"
        touch "${file_path}"
    done
}

# Prints the output expected from detect-project.sh.
expected_project() {
    local type="$1"
    local kind="$2"
    local has_dockerfile="$3"
    local has_debian_control="${4:-false}"

    printf '%s\n' "type=${type}" "kind=${kind}" "has-dockerfile=${has_dockerfile}" "has-debian-control=${has_debian_control}"
}

test_flutter_project_detection() {
    echo 'detect-project.sh : Flutter'

    move_into_new_project pubspec.yaml
    assert_equals '-lib : librairie' "$(expected_project flutter library false)" "$(detect-project.sh 'date-utils-lib')"
    assert_equals '-app sans Dockerfile : application mobile' "$(expected_project flutter application false)" "$(detect-project.sh 'floraccess-app')"
    assert_equals 'sans suffixe ni Dockerfile : librairie' "$(expected_project flutter library false)" "$(detect-project.sh 'date-utils' 2> /dev/null)"
    assert_fails '-extension refusé' detect-project.sh 'tab-saver-extension'

    move_into_new_project pubspec.yaml Dockerfile
    assert_equals 'sans suffixe avec Dockerfile : application' "$(expected_project flutter application true)" "$(detect-project.sh 'floraccess')"
    assert_equals '-app avec Dockerfile : application' "$(expected_project flutter application true)" "$(detect-project.sh 'floraccess-app')"
    assert_fails '-lib avec Dockerfile refusé' detect-project.sh 'date-utils-lib'

    move_into_new_project pubspec.yaml package.json
    assert_equals 'pubspec.yaml prioritaire sur package.json' "$(expected_project flutter application false)" "$(detect-project.sh 'floraccess-app')"

    move_into_new_project pubspec.yaml DEBIAN/control
    assert_equals 'sans suffixe avec DEBIAN/control : application' "$(expected_project flutter application false true)" "$(detect-project.sh 'floraccess')"
    assert_equals '-app avec DEBIAN/control : application' "$(expected_project flutter application false true)" "$(detect-project.sh 'floraccess-app')"
    assert_equals 'DEBIAN/control : aucun avertissement' '' "$(detect-project.sh 'floraccess' 2>&1 > /dev/null)"
    assert_fails '-lib avec DEBIAN/control refusé' detect-project.sh 'date-utils-lib'

    rm DEBIAN/control
    assert_fails 'dossier DEBIAN sans control refusé' detect-project.sh 'floraccess-app'
}

# Writes a pubspec.yaml with the given "environment:" block lines around the other "flutter:"
# keys of a real file, which must never be taken for the version.
write_pubspec_with_environment() {
    local environment_lines="$1"

    printf 'name: demo\n\nenvironment:\n  sdk: ^3.0.0\n%b\ndependencies:\n  flutter:\n    sdk: flutter\n\nflutter:\n  uses-material-design: true\n' "${environment_lines}" > pubspec.yaml
}

test_flutter_version_resolution() {
    echo 'resolve-flutter-version.sh'

    local warning_title='::warning title=Version de Flutter non fixée::'
    move_into_new_project

    write_pubspec_with_environment '  flutter: 3.47.9\n'
    assert_equals 'version exacte, sans option' 'version=3.47.9' "$(resolve-flutter-version.sh '')"
    assert_equals 'version exacte, sans option : aucun avertissement' '' "$(resolve-flutter-version.sh '' 2>&1 > /dev/null)"
    assert_equals 'version exacte, avec option : option prioritaire' 'version=3.35.0' "$(resolve-flutter-version.sh '3.35.0')"

    write_pubspec_with_environment "  flutter: '3.47.9' # pinned\n"
    assert_equals 'version exacte entre guillemets, avec commentaire' 'version=3.47.9' "$(resolve-flutter-version.sh '')"

    write_pubspec_with_environment '  flutter: 3.47.9\r\n'
    assert_equals 'version exacte, fin de ligne Windows' 'version=3.47.9' "$(resolve-flutter-version.sh '')"

    write_pubspec_with_environment '  flutter: ">=3.0.0 <4.0.0"\n'
    assert_equals 'plage, sans option : dernière stable' 'version=' "$(resolve-flutter-version.sh '' 2> /dev/null)"
    assert_contains 'plage, sans option : avertissement' "${warning_title}environment.flutter vaut « >=3.0.0 <4.0.0 »" "$(resolve-flutter-version.sh '' 2>&1 > /dev/null)"
    assert_equals 'plage, avec option : option prioritaire' 'version=3.35.0' "$(resolve-flutter-version.sh '3.35.0')"
    assert_equals 'plage, avec option : aucun avertissement' '' "$(resolve-flutter-version.sh '3.35.0' 2>&1 > /dev/null)"

    write_pubspec_with_environment ''
    assert_equals 'clé absente, sans option : dernière stable' 'version=' "$(resolve-flutter-version.sh '' 2> /dev/null)"
    assert_contains 'clé absente, sans option : avertissement' "${warning_title}environment.flutter est absent" "$(resolve-flutter-version.sh '' 2>&1 > /dev/null)"
    assert_equals 'clé absente, avec option : option prioritaire' 'version=3.35.0' "$(resolve-flutter-version.sh '3.35.0')"
    assert_equals 'clé absente, avec option : aucun avertissement' '' "$(resolve-flutter-version.sh '3.35.0' 2>&1 > /dev/null)"

    write_pubspec_with_environment '  flutter:\n'
    assert_equals 'clé sans valeur : dernière stable' 'version=' "$(resolve-flutter-version.sh '' 2> /dev/null)"

    write_pubspec_with_environment '  flutter: 3.47.0-0.1.pre\n'
    assert_equals 'préversion : dernière stable' 'version=' "$(resolve-flutter-version.sh '' 2> /dev/null)"

    write_pubspec_with_environment '  # flutter: 3.47.9\n'
    assert_equals 'clé en commentaire : dernière stable' 'version=' "$(resolve-flutter-version.sh '' 2> /dev/null)"

    rm pubspec.yaml
    assert_equals 'pas de pubspec.yaml : dernière stable' 'version=' "$(resolve-flutter-version.sh '' 2> /dev/null)"
}

test_android_version_code() {
    echo 'compute-android-version-code.sh'

    assert_equals 'X.Y.Z : X × 1000000 + Y × 1000 + Z' '1005002' "$(compute-android-version-code.sh '1.5.2')"
    assert_equals 'version 0.Y.Z' '1000' "$(compute-android-version-code.sh '0.1.0')"
    assert_equals 'nombres à deux chiffres' '4012003' "$(compute-android-version-code.sh '4.12.3')"
    assert_equals 'plus grande version possible' '2099999999' "$(compute-android-version-code.sh '2099.999.999')"
    assert_fails 'Y à 1000 refusé' compute-android-version-code.sh '1.1000.0'
    assert_fails 'X à 2100 refusé' compute-android-version-code.sh '2100.0.0'
    assert_fails 'release candidate refusée' compute-android-version-code.sh '1.5.0-rc.1'
    assert_fails 'version incomplète refusée' compute-android-version-code.sh '1.5'
}

test_flutter_build_options() {
    echo 'choose-flutter-build-options.sh'

    assert_equals 'release candidate : version et versionCode de X.Y.Z' "$(printf '%s\n' 'BUILD_OPTIONS=--release --build-name=1.5.0 --build-number=1005000' 'PUB_GET_OPTIONS=--enforce-lockfile')" "$(choose-flutter-build-options.sh candidate '1.5.0-rc.2' '3.35.0')"
    assert_equals 'version finale : fichiers commités' "$(printf '%s\n' 'BUILD_OPTIONS=--release' 'PUB_GET_OPTIONS=--enforce-lockfile')" "$(choose-flutter-build-options.sh final '1.5.0' '3.35.0')"
    assert_equals 'Flutter non fixé : lockfile libre' "$(printf '%s\n' 'BUILD_OPTIONS=--release' 'PUB_GET_OPTIONS=')" "$(choose-flutter-build-options.sh final '1.5.0' '')"
    assert_fails 'version sans versionCode possible refusée' choose-flutter-build-options.sh candidate '1.1000.0-rc.1' ''
}

# Writes android/app/build.gradle.kts with the given lines inside its defaultConfig block.
write_gradle_default_config() {
    local default_config_lines="$1"

    mkdir -p android/app
    printf 'android {\n    namespace = "fr.example.app"\n\n    defaultConfig {\n        // TODO: Specify your own unique Application ID.\n%b    }\n}\n' "${default_config_lines}" > android/app/build.gradle.kts
}

test_android_application_id() {
    echo 'read-android-application-id.sh'

    local warning_title='::warning title=applicationId introuvable::'
    move_into_new_project

    write_gradle_default_config '        applicationId = "fr.example.app"\n        applicationIdSuffix = ".debug"\n'
    assert_equals 'Kotlin : applicationId lu' 'fr.example.app' "$(read-android-application-id.sh)"
    assert_equals 'Kotlin : aucun avertissement' '' "$(read-android-application-id.sh 2>&1 > /dev/null)"

    rm android/app/build.gradle.kts
    printf 'android {\n    defaultConfig {\n        applicationId "fr.example.groovy"\n    }\n}\n' > android/app/build.gradle
    assert_equals 'Groovy : applicationId lu' 'fr.example.groovy' "$(read-android-application-id.sh)"

    rm android/app/build.gradle
    write_gradle_default_config '        applicationId = "fr.example.free"\n        applicationId = "fr.example.paid"\n'
    assert_equals 'deux applicationId : rien' '' "$(read-android-application-id.sh 2> /dev/null)"
    assert_contains 'deux applicationId : avertissement' "${warning_title}" "$(read-android-application-id.sh 2>&1 > /dev/null)"

    write_gradle_default_config '        applicationId = rootProject.extra["applicationId"] as String\n'
    assert_equals 'applicationId dans une variable : rien' '' "$(read-android-application-id.sh 2> /dev/null)"

    rm -r android
    assert_equals 'pas de projet Android : rien' '' "$(read-android-application-id.sh 2> /dev/null)"
    assert_contains 'pas de projet Android : avertissement' "${warning_title}" "$(read-android-application-id.sh 2>&1 > /dev/null)"
}

# Writes android/app/build.gradle.kts with the given lines inside its android block, among
# other values that Flutter gives there and that must never be taken for the NDK version.
write_gradle_android_block() {
    local android_lines="$1"

    mkdir -p android/app
    printf 'android {\n    namespace = "fr.example.app"\n    compileSdk = flutter.compileSdkVersion\n%b\n    defaultConfig {\n        minSdk = flutter.minSdkVersion\n    }\n}\n' "${android_lines}" > android/app/build.gradle.kts
}

# Creates a fake Flutter SDK and prints its folder. Its Gradle plugin gives the given NDK
# version as flutter.ndkVersion, or has no sources when the version is empty. Its
# "flutter" does nothing: read-android-ndk-version.sh only reads the sources next to it.
create_fake_flutter_sdk() {
    local ndk_version="$1"

    local flutter_root
    flutter_root=$(mktemp -d "${WORKING_DIRECTORY}/flutter-XXXX")

    mkdir -p "${flutter_root}/bin"
    printf '#!/bin/sh\n' > "${flutter_root}/bin/flutter"
    chmod +x "${flutter_root}/bin/flutter"

    if [ -n "${ndk_version}" ]; then
        local plugin_sources="${flutter_root}/packages/flutter_tools/gradle/src/main/kotlin"
        mkdir -p "${plugin_sources}"

        printf 'open class FlutterExtension {\n    val ndkVersion: String = "%s"\n}\n' "${ndk_version}" > "${plugin_sources}/FlutterExtension.kt"

        # Another "val ndkVersion" of the real plugin, which holds no version.
        printf 'val ndkVersion = pluginAndroidExtension?.ndkVersion ?: projectAndroidExtension.ndkVersion\n' > "${plugin_sources}/FlutterPluginUtils.kt"
    fi

    echo "${flutter_root}"
}

test_android_ndk_version() {
    echo 'read-android-ndk-version.sh'

    local warning_title='::warning title=Version du NDK introuvable::'

    local flutter_root
    flutter_root=$(create_fake_flutter_sdk '28.2.13676358')

    local flutter_without_sources
    flutter_without_sources=$(create_fake_flutter_sdk '')

    # "flutter" reached through a link, like /usr/local/bin/flutter: the SDK is found
    # where the link leads.
    local linked_flutter_directory="${WORKING_DIRECTORY}/linked-flutter"
    mkdir -p "${linked_flutter_directory}"
    ln -s "${flutter_root}/bin/flutter" "${linked_flutter_directory}/flutter"

    move_into_new_project

    write_gradle_android_block '    ndkVersion = flutter.ndkVersion\n'
    assert_equals 'flutter.ndkVersion : version du SDK Flutter' '28.2.13676358' "$(PATH="${flutter_root}/bin:${PATH}" read-android-ndk-version.sh)"
    assert_equals 'flutter.ndkVersion : aucun avertissement' '' "$(PATH="${flutter_root}/bin:${PATH}" read-android-ndk-version.sh 2>&1 > /dev/null)"
    assert_equals 'flutter.ndkVersion, flutter par un lien : version du SDK Flutter' '28.2.13676358' "$(PATH="${linked_flutter_directory}:${PATH}" read-android-ndk-version.sh)"
    assert_equals 'flutter.ndkVersion, SDK Flutter sans les sources du plugin : rien' '' "$(PATH="${flutter_without_sources}/bin:${PATH}" read-android-ndk-version.sh 2> /dev/null)"
    assert_contains 'flutter.ndkVersion, SDK Flutter sans les sources du plugin : avertissement' "${warning_title}" "$(PATH="${flutter_without_sources}/bin:${PATH}" read-android-ndk-version.sh 2>&1 > /dev/null)"

    write_gradle_android_block '    ndkVersion = flutter.ndkVersion\r\n'
    assert_equals 'flutter.ndkVersion, fin de ligne Windows' '28.2.13676358' "$(PATH="${flutter_root}/bin:${PATH}" read-android-ndk-version.sh)"

    write_gradle_android_block '    // ndkVersion = "27.0.12077973"\n    ndkVersion = flutter.ndkVersion\n'
    assert_equals 'ndkVersion en commentaire : ignoré' '28.2.13676358' "$(PATH="${flutter_root}/bin:${PATH}" read-android-ndk-version.sh)"

    write_gradle_android_block '    ndkVersion = "27.0.12077973" // pinned\n'
    assert_equals 'Kotlin : version en toutes lettres lue' '27.0.12077973' "$(read-android-ndk-version.sh)"
    assert_equals 'Kotlin : aucun avertissement' '' "$(read-android-ndk-version.sh 2>&1 > /dev/null)"

    rm android/app/build.gradle.kts
    printf 'android {\n    ndkVersion "27.0.12077973"\n}\n' > android/app/build.gradle
    assert_equals 'Groovy : version en toutes lettres lue' '27.0.12077973' "$(read-android-ndk-version.sh)"

    rm android/app/build.gradle
    write_gradle_android_block '    ndkVersion = "27.0.12077973"\n    ndkVersion = "28.2.13676358"\n'
    assert_equals 'deux ndkVersion : rien' '' "$(read-android-ndk-version.sh 2> /dev/null)"
    assert_contains 'deux ndkVersion : avertissement' "${warning_title}" "$(read-android-ndk-version.sh 2>&1 > /dev/null)"

    write_gradle_android_block '    ndkVersion = rootProject.extra["ndkVersion"] as String\n'
    assert_equals 'ndkVersion dans une variable : rien' '' "$(read-android-ndk-version.sh 2> /dev/null)"

    write_gradle_android_block ''
    assert_equals 'pas de ndkVersion : rien' '' "$(read-android-ndk-version.sh 2> /dev/null)"
    assert_contains 'pas de ndkVersion : avertissement' "${warning_title}" "$(read-android-ndk-version.sh 2>&1 > /dev/null)"

    rm -r android
    assert_equals 'pas de projet Android : rien' '' "$(read-android-ndk-version.sh 2> /dev/null)"
}

# Creates a fake sdkmanager, with its own home folder, and prints its folder. It fails the
# given number of times, each time leaving a broken NDK archive in its cache like a download
# cut short, then succeeds. Each call is written in "calls", and an archive found in the
# cache at the start of a call is written in "stale-archives".
create_fake_sdkmanager() {
    local failure_count="$1"

    local fake_directory
    fake_directory=$(mktemp -d "${WORKING_DIRECTORY}/sdkmanager-XXXX")
    mkdir "${fake_directory}/home"
    echo "${failure_count}" > "${fake_directory}/failures-left"
    touch "${fake_directory}/calls" "${fake_directory}/stale-archives"

    cat > "${fake_directory}/sdkmanager" <<'END_OF_FAKE_SDKMANAGER'
#!/usr/bin/env bash
fake_directory="$(dirname "$0")"
cached_archive="${HOME}/.cache/sdkmanager/android-ndk-r28c-linux.zip"

echo "$*" >> "${fake_directory}/calls"

if [ -e "${cached_archive}" ]; then
    echo "${cached_archive}" >> "${fake_directory}/stale-archives"
fi

failures_left=$(cat "${fake_directory}/failures-left")
if [ "${failures_left}" -eq 0 ]; then
    exit 0
fi

echo $((failures_left - 1)) > "${fake_directory}/failures-left"
mkdir -p "$(dirname "${cached_archive}")"
echo 'cut short' > "${cached_archive}"
echo 'ERROR: File is not a zip file'
exit 1
END_OF_FAKE_SDKMANAGER

    chmod +x "${fake_directory}/sdkmanager"
    echo "${fake_directory}"
}

# Runs install-android-ndk.sh with the given fake sdkmanager, without waiting between two
# attempts. Its error output is written in "errors", in the folder of the fake.
run_ndk_installation() {
    local fake_directory="$1"

    HOME="${fake_directory}/home" PATH="${fake_directory}:${PATH}" NDK_INSTALL_RETRY_DELAY_SECONDS=0 \
        install-android-ndk.sh '28.2.13676358' 2> "${fake_directory}/errors"
}

count_lines() {
    wc -l < "$1" | tr -d ' '
}

test_android_ndk_installation() {
    echo 'install-android-ndk.sh'

    local warning_title='::warning title=Installation du NDK ratée::'
    local error_title='::error title=NDK non installé::'
    local fake_directory

    fake_directory=$(create_fake_sdkmanager 0)
    assert_succeeds 'premier essai réussi : installé' run_ndk_installation "${fake_directory}"
    assert_equals 'premier essai réussi : un seul appel, avec le NDK demandé' 'ndk;28.2.13676358' "$(cat "${fake_directory}/calls")"
    assert_equals 'premier essai réussi : aucun avertissement' '' "$(cat "${fake_directory}/errors")"

    fake_directory=$(create_fake_sdkmanager 2)
    assert_succeeds 'deux essais ratés puis réussi : installé' run_ndk_installation "${fake_directory}"
    assert_equals 'deux essais ratés puis réussi : trois appels' '3' "$(count_lines "${fake_directory}/calls")"
    assert_equals 'deux essais ratés puis réussi : deux avertissements' '2' "$(grep --count --fixed-strings "${warning_title}" "${fake_directory}/errors")"
    assert_equals 'deux essais ratés puis réussi : archive cassée supprimée avant chaque essai' '' "$(cat "${fake_directory}/stale-archives")"

    fake_directory=$(create_fake_sdkmanager 3)
    assert_fails 'trois essais ratés : échec' run_ndk_installation "${fake_directory}"
    assert_equals 'trois essais ratés : pas de quatrième appel' '3' "$(count_lines "${fake_directory}/calls")"
    assert_contains 'trois essais ratés : erreur' "${error_title}sdkmanager n'a pas installé le NDK 28.2.13676358 en 3 essais" "$(cat "${fake_directory}/errors")"
}

test_node_project_detection() {
    echo 'detect-project.sh : Node.js'

    move_into_new_project package.json
    assert_equals '-extension : extension' "$(expected_project extension extension false)" "$(detect-project.sh 'tab-saver-extension')"
    assert_equals '-lib : librairie' "$(expected_project nodejs library false)" "$(detect-project.sh 'date-utils-lib')"
    assert_fails '-app sans Dockerfile refusé' detect-project.sh 'floraccess-app'
    assert_fails 'sans suffixe ni Dockerfile refusé' detect-project.sh 'floraccess'

    move_into_new_project package.json Dockerfile
    assert_equals '-extension avec Dockerfile : extension' "$(expected_project extension extension true)" "$(detect-project.sh 'tab-saver-extension')"
    assert_equals 'sans suffixe avec Dockerfile : application' "$(expected_project nodejs application true)" "$(detect-project.sh 'floraccess')"
    assert_equals '-app avec Dockerfile : application' "$(expected_project nodejs application true)" "$(detect-project.sh 'floraccess-app')"
    assert_fails '-lib avec Dockerfile refusé' detect-project.sh 'date-utils-lib'

    echo '{ "scripts": { "astro": "astro" } }' > package.json
    assert_equals 'script « astro » sans dépendance : application Node.js' "$(expected_project nodejs application true)" "$(detect-project.sh 'floraccess')"

    echo '{ "dependencies": { "astro": "^5.0.0" } }' > package.json
    assert_equals 'dépendance astro : site Astro' "$(expected_project astro application true)" "$(detect-project.sh 'portfolio')"

    echo '{ "devDependencies": { "astro": "^5.0.0" } }' > package.json
    assert_equals 'dépendance de développement astro : site Astro' "$(expected_project astro application true)" "$(detect-project.sh 'portfolio-app')"

    move_into_new_project package.json
    echo '{ "dependencies": { "astro": "^5.0.0" } }' > package.json
    assert_equals 'librairie de composants Astro : librairie npm' "$(expected_project nodejs library false)" "$(detect-project.sh 'astro-components-lib')"
}

test_database_project_detection() {
    echo 'detect-project.sh : base de données'

    move_into_new_project Dockerfile
    assert_equals '-database avec Dockerfile : migrations' "$(expected_project database migrations true)" "$(detect-project.sh 'econoris-database')"

    move_into_new_project Dockerfile package.json
    assert_equals '-database prioritaire sur package.json' "$(expected_project database migrations true)" "$(detect-project.sh 'econoris-database')"

    move_into_new_project Dockerfile pubspec.yaml
    assert_equals '-database prioritaire sur pubspec.yaml' "$(expected_project database migrations true)" "$(detect-project.sh 'econoris-database')"

    move_into_new_project
    assert_fails '-database sans Dockerfile refusé' detect-project.sh 'econoris-database'

    move_into_new_project Dockerfile DEBIAN/control
    assert_equals '-database prioritaire sur DEBIAN/control' "$(expected_project database migrations true true)" "$(detect-project.sh 'econoris-database')"
}

test_debian_project_detection() {
    echo 'detect-project.sh : paquet Debian'

    move_into_new_project DEBIAN/control
    assert_equals 'DEBIAN/control : paquet' "$(expected_project debian package false true)" "$(detect-project.sh 'apt-auto-update')"
    assert_equals 'DEBIAN/control, suffixe ignoré' "$(expected_project debian package false true)" "$(detect-project.sh 'apt-auto-update-app')"

    move_into_new_project DEBIAN/control package.json Dockerfile
    assert_equals 'DEBIAN/control prioritaire sur package.json' "$(expected_project debian package true true)" "$(detect-project.sh 'apt-auto-update')"

    move_into_new_project DEBIAN/postinst
    assert_fails 'dossier DEBIAN sans control refusé' detect-project.sh 'apt-auto-update'
    assert_contains 'dossier DEBIAN sans control : message' 'DEBIAN/control manquant' "$(detect-project.sh 'apt-auto-update' 2>&1)"

    move_into_new_project debian/control
    assert_fails 'paquet source debian/control refusé' detect-project.sh 'apt-auto-update'
    assert_contains 'paquet source debian/control : message' 'Paquet source Debian' "$(detect-project.sh 'apt-auto-update' 2>&1)"
}

# Writes the tree of a Debian package in the current directory, next to files that must
# stay out of the package. The maintainer script is not executable, as after a checkout
# that lost the bit.
write_debian_package_tree() {
    local architecture="${1:-all}"

    mkdir -p DEBIAN usr/bin etc/demo .github
    printf 'Package: demo\nVersion: 1.4.0\nArchitecture: %s\nMaintainer: Test <test@example.com>\nDescription: Demo\n\n' "${architecture}" > DEBIAN/control
    printf '#!/bin/sh\nset -e\n' > DEBIAN/postinst
    printf '#!/bin/sh\necho demo\n' > usr/bin/demo
    chmod +x usr/bin/demo
    echo 'key=value' > etc/demo/demo.conf
    touch README.md .github/ci.yml
}

# Prints one file of the control archive of a .deb file, for example "./conffiles".
read_control_archive_file() {
    local package_file="$1"
    local member_name="$2"

    dpkg-deb --ctrl-tarfile "${package_file}" | tar --extract --to-stdout "${member_name}"
}

# Prints the "ls -l" line of one installed file of a .deb file.
describe_package_member() {
    local package_file="$1"
    local member_path="$2"

    dpkg-deb --contents "${package_file}" | grep " ${member_path}"
}

test_debian_package_build() {
    echo 'stage-debian-package.sh, build-debian-package.sh'

    move_into_new_project
    write_debian_package_tree
    local package_directory="${PWD}.package"
    local package_file="${PWD}.deb"

    stage-debian-package.sh "${package_directory}"
    assert_equals 'seuls DEBIAN/ et les dossiers installés copiés' 'DEBIAN etc usr' "$(find "${package_directory}" -mindepth 1 -maxdepth 1 -printf '%f\n' | sort | paste --serial --delimiters=' ')"

    build-debian-package.sh "${package_directory}" "${package_file}" '1.5.0-rc.2' > /dev/null
    assert_equals 'release candidate : X.Y.Z~rc.N' '1.5.0~rc.2' "$(dpkg-deb --field "${package_file}" Version)"
    assert_contains 'Installed-Size calculé' 'Installed-Size:' "$(dpkg-deb --info "${package_file}")"
    assert_equals 'conffiles : fichiers de etc/' '/etc/demo/demo.conf' "$(read_control_archive_file "${package_file}" ./conffiles)"
    assert_contains 'md5sums : fichiers installés' 'usr/bin/demo' "$(read_control_archive_file "${package_file}" ./md5sums)"
    assert_contains 'script postinst rendu exécutable' '-rwxr-xr-x' "$(dpkg-deb --ctrl-tarfile "${package_file}" | tar --list --verbose ./postinst)"
    assert_contains 'exécutable conservé, appartient à root' '-rwxr-xr-x root/root' "$(describe_package_member "${package_file}" ./usr/bin/demo)"
    assert_contains 'fichier non exécutable conservé' '-rw-r--r-- root/root' "$(describe_package_member "${package_file}" ./etc/demo/demo.conf)"

    rm -rf "${package_directory}"
    printf '/etc/demo/demo.conf\n' > DEBIAN/conffiles
    stage-debian-package.sh "${package_directory}"
    build-debian-package.sh "${package_directory}" "${package_file}" > /dev/null
    assert_equals 'sans version : celle de DEBIAN/control' '1.4.0' "$(dpkg-deb --field "${package_file}" Version)"
    assert_equals 'conffiles déjà listé : pas de doublon' '/etc/demo/demo.conf' "$(read_control_archive_file "${package_file}" ./conffiles)"

    rm -rf "${package_directory}"
    sed --in-place '/^Maintainer:/d; /^Description:/d' DEBIAN/control
    stage-debian-package.sh "${package_directory}"
    assert_contains 'champs manquants nommés' 'Maintainer Description' "$(build-debian-package.sh "${package_directory}" "${package_file}" 2>&1)"

    rm -rf "${package_directory}"
    mkdir bin
    assert_fails 'dossier bin/ refusé' stage-debian-package.sh "${package_directory}"

    mv bin lib
    touch pubspec.yaml
    assert_succeeds 'projet Flutter : lib/ des sources Dart accepté' stage-debian-package.sh "${package_directory}"
    assert_succeeds 'projet Flutter : lib/ hors du paquet' test ! -e "${package_directory}/lib"

    move_into_new_project README.md
    assert_fails 'sans DEBIAN/control refusé' stage-debian-package.sh "${PWD}.package"
}

test_debian_build_dependencies() {
    echo 'read-debian-build-dependencies.sh, Build-Depends retiré du paquet'

    move_into_new_project README.md
    assert_equals 'sans DEBIAN/control : rien' '' "$(read-debian-build-dependencies.sh)"

    move_into_new_project
    write_debian_package_tree
    assert_equals 'sans Build-Depends : rien' '' "$(read-debian-build-dependencies.sh)"

    printf 'Package: demo\nbuild-depends: libsecret-1-dev\nVersion: 1.4.0\n' > DEBIAN/control
    assert_equals 'nom du champ sans tenir compte de la casse' 'libsecret-1-dev' "$(read-debian-build-dependencies.sh)"

    printf 'Package: demo\nBuild-Depends-Indep: python3\nVersion: 1.4.0\n' > DEBIAN/control
    assert_equals 'Build-Depends-Indep ignoré' '' "$(read-debian-build-dependencies.sh)"

    # The field continues on a second line, between two fields that must stay in the package.
    printf 'Package: demo\nVersion: 1.4.0\nArchitecture: all\nMaintainer: Test <test@example.com>\nBuild-Depends: libsecret-1-dev,\n libfoo-dev (>= 1.2) | libbar-dev\nDepends: bash\nDescription: Demo\n Long description.\n' > DEBIAN/control
    local expected_build_dependencies='libsecret-1-dev, libfoo-dev (>= 1.2) | libbar-dev'
    assert_equals 'champ sur deux lignes, versions et alternatives' "${expected_build_dependencies}" "$(read-debian-build-dependencies.sh)"

    local package_directory="${PWD}.package"
    local package_file="${PWD}.deb"
    stage-debian-package.sh "${package_directory}"
    build-debian-package.sh "${package_directory}" "${package_file}" > /dev/null
    assert_equals 'Build-Depends retiré du paquet' '' "$(dpkg-deb --field "${package_file}" Build-Depends)"
    assert_equals 'champ suivant conservé' 'bash' "$(dpkg-deb --field "${package_file}" Depends)"
    assert_contains 'description longue conservée' 'Long description.' "$(dpkg-deb --field "${package_file}" Description)"
    assert_equals 'DEBIAN/control du projet inchangé' "${expected_build_dependencies}" "$(read-debian-build-dependencies.sh)"
}

# Writes a Linux bundle of a Flutter application, as "flutter build linux" does.
write_flutter_bundle() {
    local bundle_directory="$1"

    mkdir -p "${bundle_directory}/lib" "${bundle_directory}/data"
    printf '#!/bin/sh\n' > "${bundle_directory}/demo_app"
    chmod +x "${bundle_directory}/demo_app"
    touch "${bundle_directory}/lib/libapp.so" "${bundle_directory}/data/icudtl.dat"
}

test_flutter_bundle_in_debian_package() {
    echo 'add-flutter-bundle-to-debian-package.sh'

    move_into_new_project
    write_debian_package_tree "$(dpkg --print-architecture)"
    rm usr/bin/demo
    mkdir -p usr/share/applications
    printf '[Desktop Entry]\nType=Application\nName=Demo\nExec=demo\n' > usr/share/applications/demo.desktop
    write_flutter_bundle bundle
    local package_directory="${PWD}.package"
    local package_file="${PWD}.deb"

    stage-debian-package.sh "${package_directory}"
    add-flutter-bundle-to-debian-package.sh "${package_directory}" bundle
    assert_succeeds 'bundle dans /opt/<paquet>' test -f "${package_directory}/opt/demo/lib/libapp.so"
    assert_equals 'commande /usr/bin/<paquet>' '/opt/demo/demo_app' "$(readlink "${package_directory}/usr/bin/demo")"
    assert_fails 'opt/<paquet> déjà présent refusé' add-flutter-bundle-to-debian-package.sh "${package_directory}" bundle

    build-debian-package.sh "${package_directory}" "${package_file}" > /dev/null
    assert_contains 'lien dans le paquet' './usr/bin/demo -> /opt/demo/demo_app' "$(describe_package_member "${package_file}" ./usr/bin/demo)"

    rm -rf "${package_directory}"
    stage-debian-package.sh "${package_directory}"
    touch bundle/second_app
    chmod +x bundle/second_app
    assert_fails 'deux exécutables refusés' add-flutter-bundle-to-debian-package.sh "${package_directory}" bundle
    rm bundle/second_app

    assert_fails 'bundle absent refusé' add-flutter-bundle-to-debian-package.sh "${package_directory}" missing-bundle

    sed --in-place 's/^Architecture:.*/Architecture: s390x/' "${package_directory}/DEBIAN/control"
    assert_contains 'autre architecture refusée' 'Architecture incorrecte' "$(add-flutter-bundle-to-debian-package.sh "${package_directory}" bundle 2>&1)"

    rm -rf "${package_directory}"
    touch usr/bin/demo
    stage-debian-package.sh "${package_directory}"
    assert_contains 'usr/bin/<paquet> du dépôt refusé' 'usr/bin/demo refusé' "$(add-flutter-bundle-to-debian-package.sh "${package_directory}" bundle 2>&1)"
    rm usr/bin/demo

    rm -rf "${package_directory}" usr/share/applications
    stage-debian-package.sh "${package_directory}"
    assert_contains 'sans .desktop refusé' 'Fichier .desktop manquant' "$(add-flutter-bundle-to-debian-package.sh "${package_directory}" bundle 2>&1)"
}

test_unknown_project_detection() {
    echo 'detect-project.sh : autres projets'

    move_into_new_project Dockerfile
    assert_fails 'ni pubspec.yaml, ni package.json, ni DEBIAN/control refusé' detect-project.sh 'floraccess-app'
}

test_pull_request_branches() {
    echo 'check-pull-request-branches.sh'
    assert_succeeds 'feature/* → dev' check-pull-request-branches.sh 'feature/login' 'dev'
    assert_succeeds 'fix/* → dev' check-pull-request-branches.sh 'fix/typo' 'dev'
    assert_succeeds 'dependabot/* → dev' check-pull-request-branches.sh 'dependabot/npm_and_yarn/express-5.1.0' 'dev'
    assert_succeeds 'main → dev (back-merge)' check-pull-request-branches.sh 'main' 'dev'
    assert_succeeds 'release/vX.Y.Z → main' check-pull-request-branches.sh 'release/v1.2.0' 'main'
    assert_succeeds 'hotfix/* → main' check-pull-request-branches.sh 'hotfix/crash' 'main'
    assert_succeeds 'autre cible libre' check-pull-request-branches.sh 'fix/typo' 'release/v1.2.0'
    assert_fails 'dev → main refusé' check-pull-request-branches.sh 'dev' 'main'
    assert_fails 'feature/* → main refusé' check-pull-request-branches.sh 'feature/login' 'main'
    assert_fails 'release/1.2.0 sans v refusé' check-pull-request-branches.sh 'release/1.2.0' 'main'
    assert_fails 'nom libre → dev refusé' check-pull-request-branches.sh 'my-branch' 'dev'
    assert_fails 'feature/ vide refusé' check-pull-request-branches.sh 'feature/' 'dev'
}

# Prints the auto-merge decision for a pull request <source branch> → <target branch>. By
# default, the pull request comes from the repository itself and is ready for review, and
# the project has GITFLOW_TOKEN: prefix the call with SOURCE_REPOSITORY, IS_DRAFT or
# HAS_GITFLOW_TOKEN to change that. "-" rather than ":-" keeps an empty value as it is.
plan_auto_merge() {
    SOURCE_BRANCH="$1" \
        TARGET_BRANCH="$2" \
        SOURCE_REPOSITORY="${SOURCE_REPOSITORY-owner/project}" \
        TARGET_REPOSITORY='owner/project' \
        IS_DRAFT="${IS_DRAFT-false}" \
        HAS_GITFLOW_TOKEN="${HAS_GITFLOW_TOKEN-true}" \
        plan-pull-request-auto-merge.sh 2> /dev/null
}

test_plan_pull_request_auto_merge() {
    echo 'plan-pull-request-auto-merge.sh'
    local enabled='auto-merge=true'
    local disabled='auto-merge=false'

    assert_equals 'feature/* → dev' "${enabled}" "$(plan_auto_merge 'feature/login' 'dev')"
    assert_equals 'fix/* → dev' "${enabled}" "$(plan_auto_merge 'fix/typo' 'dev')"
    assert_equals 'dependabot/* → dev' "${enabled}" "$(plan_auto_merge 'dependabot/npm_and_yarn/express-5.1.0' 'dev')"
    assert_equals 'main → dev (back-merge)' "${enabled}" "$(plan_auto_merge 'main' 'dev')"
    assert_equals 'vers dev sans GITFLOW_TOKEN' "${enabled}" "$(HAS_GITFLOW_TOKEN=false plan_auto_merge 'feature/login' 'dev')"
    assert_equals 'hotfix/* → main' "${enabled}" "$(plan_auto_merge 'hotfix/crash' 'main')"
    assert_equals 'release/vX.Y.Z → main' "${enabled}" "$(plan_auto_merge 'release/v1.2.0' 'main')"

    assert_equals 'release/vX.Y.Z → main sans GITFLOW_TOKEN refusé' "${disabled}" "$(HAS_GITFLOW_TOKEN=false plan_auto_merge 'release/v1.2.0' 'main')"
    assert_equals 'release/vX.Y.Z → main en brouillon refusé' "${disabled}" "$(IS_DRAFT=true plan_auto_merge 'release/v1.2.0' 'main')"
    assert_equals 'hotfix/* → main sans GITFLOW_TOKEN refusé' "${disabled}" "$(HAS_GITFLOW_TOKEN=false plan_auto_merge 'hotfix/crash' 'main')"
    assert_equals 'autre cible refusée' "${disabled}" "$(plan_auto_merge 'fix/typo' 'release/v1.2.0')"
    assert_equals 'brouillon refusé' "${disabled}" "$(IS_DRAFT=true plan_auto_merge 'feature/login' 'dev')"
    assert_equals 'fork refusé' "${disabled}" "$(SOURCE_REPOSITORY='someone/project' plan_auto_merge 'feature/login' 'dev')"
    assert_equals 'fork supprimé refusé' "${disabled}" "$(SOURCE_REPOSITORY='' plan_auto_merge 'feature/login' 'dev')"
}

test_commit_messages() {
    echo 'check-commit-messages.sh'
    create_project 'commit-messages'

    git switch --quiet --create feature/valid
    commit 'feat(api): add the export'
    commit 'fix!: drop the old routes'
    assert_succeeds 'messages conventionnels acceptés' check-commit-messages.sh dev HEAD

    commit 'Feat(api): add the import'
    commit 'FIX!: drop the older routes'
    assert_succeeds 'type en majuscules accepté' check-commit-messages.sh dev HEAD

    commit 'Update README.md'
    assert_fails 'message libre refusé' check-commit-messages.sh dev HEAD

    git switch --quiet dev
    git switch --quiet --create feature/merged
    commit 'docs: explain the setup'
    merge main
    assert_succeeds 'merge commits ignorés' check-commit-messages.sh dev HEAD
}

test_next_version() {
    echo 'compute-next-version.sh'
    create_project 'next-version'

    assert_equals 'sans tag : 1.0.0' '1.0.0' "$(compute-next-version.sh)"

    git tag v1.4.2 main
    assert_fails 'aucun commit depuis le tag : refusé' compute-next-version.sh main

    commit 'fix: typo'
    assert_equals 'fix : patch' '1.4.3' "$(compute-next-version.sh)"

    commit 'feat(ui): dark mode'
    assert_equals 'feat : mineure' '1.5.0' "$(compute-next-version.sh)"

    git tag v1.5.0-rc.1
    assert_equals 'tags rc ignorés' '1.5.0' "$(compute-next-version.sh)"

    git commit --quiet --allow-empty --message 'refactor: new storage' --message 'BREAKING CHANGE: the old files are no longer read'
    assert_equals 'BREAKING CHANGE en pied : majeure' '2.0.0' "$(compute-next-version.sh)"

    git tag v2.0.0
    commit 'perf(api)!: paginate everything'
    assert_equals 'type! : majeure' '3.0.0' "$(compute-next-version.sh)"

    git tag v3.0.0
    commit 'Feat(ui): light mode'
    assert_equals 'Feat en majuscules : mineure' '3.1.0' "$(compute-next-version.sh)"

    git tag v3.1.0
    commit 'FIX!: drop the old settings'
    assert_equals 'FIX! en majuscules : majeure' '4.0.0' "$(compute-next-version.sh)"

    git tag v4.0.0
    git commit --quiet --allow-empty --message 'refactor: rename a file' --message 'breaking change: nothing really breaks'
    assert_equals 'breaking change en minuscules : corrective' '4.0.1' "$(compute-next-version.sh)"
}

test_plan_release() {
    echo 'plan-release.sh'
    create_project 'plan-release'

    # Without any version tag, the version is 1.0.0 whatever the commits: only dev compared
    # to main tells that the release would be empty.
    assert_fails 'dev sans nouveau commit refusé, même sans tag' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release.sh

    git tag v1.0.0 main
    git push --quiet origin v1.0.0

    git switch --quiet --create feature/export
    commit 'feat: CSV export'
    git switch --quiet dev
    merge feature/export
    git push --quiet origin dev

    local plan
    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release.sh)
    assert_equals 'bouton sur dev' "$(printf '%s\n' kind=candidate version=1.1.0-rc.1 tag=v1.1.0-rc.1 previous-tag=v1.0.0 new-release-branch=release/v1.1.0)" "${plan}"

    # The workflow creates the branch and the tag.
    git switch --quiet --create release/v1.1.0
    git push --quiet origin release/v1.1.0
    git tag v1.1.0-rc.1
    git fetch --quiet origin

    git switch --quiet dev
    assert_fails 'deuxième release refusée' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release.sh

    git switch --quiet release/v1.1.0
    commit 'fix: export encoding'
    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=release/v1.1.0 plan-release.sh)
    assert_equals 'bouton sur la release' "$(printf '%s\n' kind=candidate version=1.1.0-rc.2 tag=v1.1.0-rc.2 previous-tag=v1.0.0 new-release-branch=)" "${plan}"

    commit 'feat: another feature pushed on the release'
    git tag v1.1.0-rc.2
    commit 'feat!: breaking change pushed on the release'
    assert_fails 'release dont les commits changent la version refusée' env EVENT_NAME=workflow_dispatch BRANCH_NAME=release/v1.1.0 plan-release.sh
    git reset --quiet --hard HEAD~2

    git switch --quiet main
    merge release/v1.1.0
    plan=$(EVENT_NAME=push BRANCH_NAME=main plan-release.sh)
    assert_equals 'merge sur main' "$(printf '%s\n' kind=final version=1.1.0 tag=v1.1.0 previous-tag=v1.0.0 new-release-branch=)" "${plan}"

    git tag v1.1.0
    git push --quiet origin main v1.1.0
    plan=$(EVENT_NAME=push BRANCH_NAME=main plan-release.sh)
    assert_equals 'relance après publication : même version' "$(printf '%s\n' kind=final version=1.1.0 tag=v1.1.0 previous-tag=v1.0.0 new-release-branch=)" "${plan}"

    git switch --quiet dev
    commit 'feat: next feature'
    git push --quiet origin dev
    git fetch --quiet origin
    assert_fails 'main non mergée dans dev refusée' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release.sh

    merge main
    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release.sh)
    assert_equals 'branche de release déjà publiée ignorée' "$(printf '%s\n' kind=candidate version=1.2.0-rc.1 tag=v1.2.0-rc.1 previous-tag=v1.1.0 new-release-branch=release/v1.2.0)" "${plan}"

    git switch --quiet --create hotfix/crash main
    commit 'fix: crash on start'
    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=hotfix/crash plan-release.sh)
    assert_equals 'bouton sur un hotfix' "$(printf '%s\n' kind=candidate version=1.1.1-rc.1 tag=v1.1.1-rc.1 previous-tag=v1.1.0 new-release-branch=)" "${plan}"

    assert_fails 'bouton sur une feature refusé' env EVENT_NAME=workflow_dispatch BRANCH_NAME=feature/export plan-release.sh
    assert_fails 'push hors de main refusé' env EVENT_NAME=push BRANCH_NAME=dev plan-release.sh
}

test_plan_release_branch() {
    echo 'plan-release-branch.sh'
    create_project 'plan-release-branch'

    assert_fails 'dev sans nouveau commit refusé' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh

    commit 'feat: first page'
    git push --quiet origin dev

    local plan
    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh)
    assert_equals 'bouton sur dev, sans tag : 1.0.0' "$(printf '%s\n' version=1.0.0 release-branch=release/v1.0.0)" "${plan}"

    assert_fails 'bouton sur une feature refusé' env EVENT_NAME=workflow_dispatch BRANCH_NAME=feature/page plan-release-branch.sh
    assert_fails 'push sur dev refusé' env EVENT_NAME=push BRANCH_NAME=dev plan-release-branch.sh

    # The workflow creates the branch, with a version commit on top of dev.
    git switch --quiet --create release/v1.0.0
    commit 'chore(release): v1.0.0'
    git push --quiet origin release/v1.0.0
    git switch --quiet dev

    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh)
    assert_equals 'relance du même bouton acceptée' "$(printf '%s\n' version=1.0.0 release-branch=release/v1.0.0)" "${plan}"

    commit 'fix: typo'
    git push --quiet origin dev
    assert_fails 'release en cours refusée' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh

    git switch --quiet main
    merge release/v1.0.0
    git push --quiet origin main
    git switch --quiet dev
    git fetch --quiet origin
    assert_fails 'branche de release mergée mais non supprimée refusée' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh

    # GitHub deletes the head branch of a merged pull request.
    git push --quiet origin --delete release/v1.0.0
    git fetch --quiet --prune origin
    plan=$(EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh)
    assert_equals 'release suivante, sans back-merge : 1.0.0' "$(printf '%s\n' version=1.0.0 release-branch=release/v1.0.0)" "${plan}"

    git reset --quiet --hard origin/main
    assert_fails 'dev identique à main refusé' env EVENT_NAME=workflow_dispatch BRANCH_NAME=dev plan-release-branch.sh
}

# Writes a Node.js project (package.json and its lockfile), a Flutter one (pubspec.yaml) and
# a Debian package (DEBIAN/control) at the given version, in the current directory.
write_project_files() {
    local version="$1"

    mkdir -p DEBIAN
    printf 'Package: demo\nVersion: %s\nArchitecture: all\nMaintainer: Test <test@example.com>\nDescription: Demo\n' "${version}" > DEBIAN/control

    printf '{\n    "name": "demo",\n    "version": "%s"\n}\n' "${version}" > package.json
    printf '{\n  "name": "demo",\n  "version": "%s",\n  "lockfileVersion": 3,\n  "packages": {\n    "": { "name": "demo", "version": "%s" }\n  }\n}\n' "${version}" "${version}" > package-lock.json
    printf 'name: demo\nversion: %s+%s # build number\n\nenvironment:\n  sdk: ^3.0.0\n' "${version}" "$(compute-android-version-code.sh "${version}")" > pubspec.yaml
}

test_write_version_files() {
    echo 'write-version-files.sh'

    move_into_new_project
    write_project_files '0.0.0'
    write-version-files.sh '1.5.0'
    assert_equals 'package.json' '1.5.0' "$(jq --raw-output '.version' package.json)"
    assert_equals 'indentation de package.json conservée' '    "version": "1.5.0"' "$(grep '"version"' package.json)"
    assert_equals 'package-lock.json' '1.5.0' "$(jq --raw-output '.version' package-lock.json)"
    assert_equals 'package-lock.json, packages[""]' '1.5.0' "$(jq --raw-output '.packages[""].version' package-lock.json)"
    assert_equals 'pubspec.yaml, versionCode en build number' 'version: 1.5.0+1005000' "$(grep '^version:' pubspec.yaml)"

    printf 'name: demo\nversion: 1.4.0+12\n' > pubspec.yaml
    write-version-files.sh '1.5.0'
    assert_equals 'pubspec.yaml, ancien build number remplacé' 'version: 1.5.0+1005000' "$(grep '^version:' pubspec.yaml)"

    printf 'name: demo\n' > pubspec.yaml
    write-version-files.sh '1.5.0'
    assert_equals 'pubspec.yaml sans version : ligne ajoutée' 'version: 1.5.0+1005000' "$(grep '^version:' pubspec.yaml)"

    assert_equals 'DEBIAN/control' 'Version: 1.5.0' "$(grep '^Version:' DEBIAN/control)"
    assert_equals 'DEBIAN/control, autres champs conservés' 'Package: demo' "$(head -n 1 DEBIAN/control)"

    printf 'Package: demo\nArchitecture: all\n' > DEBIAN/control
    write-version-files.sh '1.5.0'
    assert_equals 'DEBIAN/control sans version : champ ajouté après Package' "$(printf 'Package: demo\nVersion: 1.5.0\nArchitecture: all')" "$(cat DEBIAN/control)"

    printf 'package: demo\nversion: 1.4.0\n' > DEBIAN/control
    write-version-files.sh '1.5.0'
    assert_equals 'DEBIAN/control, champ en minuscules remplacé' "$(printf 'package: demo\nVersion: 1.5.0')" "$(cat DEBIAN/control)"

    assert_fails 'version sans versionCode possible refusée' write-version-files.sh '1.1000.0'

    move_into_new_project Dockerfile
    assert_succeeds 'aucun fichier de version : rien à faire' write-version-files.sh '1.5.0'
}

test_check_version_files() {
    echo 'check-version-files.sh'
    create_project 'check-version-files'

    write_project_files '1.5.0'
    git add --all
    commit 'chore: add the version files'
    assert_succeeds 'fichiers à jour acceptés' check-version-files.sh '1.5.0'
    assert_fails 'fichiers en retard refusés' check-version-files.sh '1.6.0'
    assert_contains 'ligne attendue du pubspec.yaml dans le message' '« version: 1.6.0+1006000 »' "$(check-version-files.sh '1.6.0' 2>&1)"

    sed --in-place 's/^version:.*/version: 1.5.0+7/' pubspec.yaml
    git commit --quiet --all --message 'chore: build number left behind'
    assert_fails 'build number autre que le versionCode refusé' check-version-files.sh '1.5.0'
    git revert --no-edit HEAD > /dev/null

    sed --in-place 's/^Version:.*/Version: 1.4.0/' DEBIAN/control
    git commit --quiet --all --message 'chore: control file left behind'
    assert_fails 'DEBIAN/control en retard refusé' check-version-files.sh '1.5.0'
    assert_contains 'DEBIAN/control en retard : fichier nommé' 'DEBIAN/control : 1.4.0' "$(check-version-files.sh '1.5.0' 2>&1)"
    git revert --no-edit HEAD > /dev/null

    jq '.packages[""].version = "1.4.0"' package-lock.json > package-lock.tmp && mv package-lock.tmp package-lock.json
    git commit --quiet --all --message 'chore: lockfile left behind'
    assert_fails 'packages[""] en retard refusé' check-version-files.sh '1.5.0'
    assert_succeeds 'lecture depuis une référence git' check-version-files.sh '1.5.0' HEAD~1

    git rm --quiet package.json package-lock.json pubspec.yaml DEBIAN/control
    commit 'chore: remove the version files'
    assert_succeeds 'aucun fichier de version : accepté' check-version-files.sh '1.5.0'
}

test_commit_version_files() {
    echo 'commit-version-files.sh'
    create_project 'commit-version-files'

    write_project_files '0.0.0'
    git add --all
    commit 'feat: first feature'
    git push --quiet origin dev
    local built_commit
    built_commit=$(git rev-parse HEAD)

    local output
    output=$(commit-version-files.sh 'release/v1.0.0' '1.0.0' 2> /dev/null)
    local version_commit="${output#commit=}"
    assert_equals 'branche créée sur le commit de version' "${version_commit}" "$(git ls-remote --heads origin release/v1.0.0 | cut -f 1)"
    assert_equals 'commit de version posé sur le commit construit' "${built_commit}" "$(git rev-parse "${version_commit}^")"
    assert_equals 'message du commit de version' 'chore(release): v1.0.0' "$(git log -1 --format=%s "${version_commit}")"
    assert_succeeds 'fichiers de la branche à jour' check-version-files.sh '1.0.0' "${version_commit}"

    git checkout --quiet "${built_commit}"
    output=$(commit-version-files.sh 'release/v1.0.0' '1.0.0' 2> /dev/null)
    assert_equals 'relance : commit de version conservé' "commit=${version_commit}" "${output}"

    git checkout --quiet "${version_commit}"
    output=$(commit-version-files.sh 'release/v1.0.0' '1.0.0' 2> /dev/null)
    assert_equals 'fichiers déjà à jour : commit construit' "commit=${version_commit}" "${output}"
    assert_equals 'fichiers déjà à jour : branche inchangée' "${version_commit}" "$(git ls-remote --heads origin release/v1.0.0 | cut -f 1)"

    git switch --quiet --create hotfix/crash "${built_commit}"
    git push --quiet origin hotfix/crash
    output=$(commit-version-files.sh 'hotfix/crash' '0.1.1' 2> /dev/null)
    assert_equals 'branche existante sur le commit construit : commit de version poussé' "${output#commit=}" "$(git ls-remote --heads origin hotfix/crash | cut -f 1)"

    git switch --quiet --create fix/moved "${built_commit}"
    commit 'fix: pushed during the run'
    git push --quiet origin HEAD:refs/heads/hotfix/moved
    git checkout --quiet "${built_commit}"
    assert_fails 'branche modifiée pendant le run : refusé' commit-version-files.sh 'hotfix/moved' '0.1.1'
}

test_image_name
test_flutter_project_detection
test_flutter_version_resolution
test_android_version_code
test_android_application_id
test_android_ndk_version
test_android_ndk_installation
test_flutter_build_options
test_node_project_detection
test_database_project_detection
test_debian_project_detection
test_debian_package_build
test_debian_build_dependencies
test_flutter_bundle_in_debian_package
test_unknown_project_detection
test_pull_request_branches
test_plan_pull_request_auto_merge
test_commit_messages
test_next_version
test_plan_release
test_plan_release_branch
test_write_version_files
test_check_version_files
test_commit_version_files

echo
if [ "${failed_test_count}" -gt 0 ]; then
    echo "${failed_test_count} test(s) en échec."
    exit 1
fi

echo 'Tous les tests passent.'
