#!/usr/bin/env bash
#
# The ci.yml of the project, and the branches it must be on, for init-repository.sh. This
# file is sourced, never executed. See GUIDE.md, step 3.
#
# Once the branches are protected, nobody can push directly on main and dev any more:
# ci.yml must be on both before.

readonly CI_FILE_PATH='.github/workflows/ci.yml'

#=========#
# ci.yml  #
#=========#

# The same ci.yml for every project, that detects its type. With --type-ci, the one that
# calls the CI of the type directly. A "gitflow only" project has its own.
ci_file_source() {
    if is_gitflow_only_type "${PROJECT_TYPE}"; then
        echo "${GITHUB_CI_DIRECTORY}/gitflow/example/ci.yml"
        return 0
    fi

    if [ "${USE_TYPE_CI}" = true ]; then
        echo "${GITHUB_CI_DIRECTORY}/$(type_ci_folder "${PROJECT_TYPE}")/example/ci.yml"
        return 0
    fi

    echo "${GITHUB_CI_DIRECTORY}/auto/example/ci.yml"
}

deliver_ci_file() {
    print_step "Fichier ${CI_FILE_PATH}"

    local source_file
    source_file=$(ci_file_source)

    if [ -z "${PROJECT_DIRECTORY}" ]; then
        print_info 'Depuis le dossier du projet, copier le fichier, sans rien y changer :'
        print_commands "mkdir -p .github/workflows && cp '${source_file}' ${CI_FILE_PATH}"
        return 0
    fi

    copy_ci_file_into_project "${source_file}"
}

copy_ci_file_into_project() {
    local source_file="$1"
    local destination_file="${PROJECT_DIRECTORY}/${CI_FILE_PATH}"

    if cmp --silent "${source_file}" "${destination_file}"; then
        print_success "${destination_file} est déjà à jour."
        return 0
    fi

    if [ "${DRY_RUN}" = true ]; then
        print_simulation "Copier ${source_file} dans ${destination_file}"
        return 0
    fi

    if [ -f "${destination_file}" ] && ! ask_yes_no "${destination_file} existe et diffère du modèle. Le remplacer ?" no; then
        print_skip "${destination_file} gardé tel quel."
        return 0
    fi

    mkdir -p "$(dirname "${destination_file}")"
    cp "${source_file}" "${destination_file}"
    print_success "Copié dans ${destination_file}"
}

#======#
# main #
#======#

ensure_ci_file_is_on_main() {
    print_step "${CI_FILE_PATH} sur main"

    if file_exists_on_branch main "${CI_FILE_PATH}"; then
        print_success "${CI_FILE_PATH} est sur main."
        warn_when_gitflow_only_ci_file_is_outdated_on_main
        return 0
    fi

    print_warning "${CI_FILE_PATH} n'est pas encore sur main. Depuis le dossier du projet :"
    print_push_to_main_commands
    wait_until_ci_file_is_on_branch main
}

# An existing "gitflow only" project may still have the older ci.yml, without the button
# on dev. Its new ci.yml cannot be pushed on main directly: it goes through the gitflow,
# with a release branch created by hand this one time. The script does not wait for it.
warn_when_gitflow_only_ci_file_is_outdated_on_main() {
    if ! is_gitflow_only_type "${PROJECT_TYPE}"; then
        return 0
    fi

    local ci_file_on_main
    ci_file_on_main=$(read_file_on_branch main "${CI_FILE_PATH}")

    if [ "${ci_file_on_main}" = "$(cat "$(ci_file_source)")" ]; then
        return 0
    fi

    print_warning "Le ${CI_FILE_PATH} de main diffère du modèle : le bouton Run workflow sur dev n'y est peut-être pas encore."
    print_info "Pour l'y amener, une seule fois : mettre le nouveau ${CI_FILE_PATH} sur dev (feature/* → dev), puis depuis le dossier du projet :"
    print_commands \
        'git fetch origin' \
        'git switch --create release/v1.0.0 origin/dev' \
        'git push -u origin release/v1.0.0'
    print_info 'Ouvrir ensuite la pull request release/v1.0.0 → main et la merger. Le bouton fait la suite.'
}

print_push_to_main_commands() {
    if ! branch_exists main; then
        print_info "Le dépôt GitHub est vide : relier le dépôt local, s'il ne l'est pas déjà."
        print_commands "git remote add origin git@github.com:${REPOSITORY_FULL_NAME}.git"
    fi

    print_commands \
        "git add ${CI_FILE_PATH}" \
        'git commit -m "ci: add Github-ci workflow"' \
        'git push -u origin main'
}

# The "Run workflow" button only appears when ci.yml is on the default branch.
check_default_branch_is_main() {
    if [ "${REPOSITORY_EXISTS}" = false ]; then
        return 0
    fi

    local default_branch
    default_branch=$(read_default_branch)

    if [ "${default_branch}" = main ]; then
        return 0
    fi

    print_warning "La branche par défaut est « ${default_branch} » : la passer à main (Settings → General → Default branch), sinon le bouton Run workflow n'apparaît pas."
}

#=====#
# dev #
#=====#

ensure_dev_branch() {
    print_step 'Branche dev'

    if ! branch_exists dev; then
        apply_change 'Branche dev créée depuis main' create_branch_from main dev
        print_info 'En local, la récupérer avec : git fetch origin puis git switch dev'
        return 0
    fi

    if file_exists_on_branch dev "${CI_FILE_PATH}"; then
        print_success "dev existe et contient ${CI_FILE_PATH}."
        return 0
    fi

    print_warning "dev existe mais n'a pas ${CI_FILE_PATH} : y merger main. Depuis le dossier du projet :"
    print_commands 'git fetch origin' 'git switch dev' 'git merge origin/main' 'git push origin dev'
    wait_until_ci_file_is_on_branch dev
}

#=========#
# Waiting #
#=========#

# The user pushes by hand: the script asks again until GitHub has the file, or until
# Ctrl+C. Running the script again later picks up where it stopped.
wait_until_ci_file_is_on_branch() {
    local branch="$1"

    if [ "${DRY_RUN}" = true ]; then
        print_simulation "Attendre que ${CI_FILE_PATH} soit poussé sur ${branch}"
        return 0
    fi

    while true; do
        wait_for_enter "Entrée une fois poussé sur ${branch} (Ctrl+C pour arrêter, puis relancer le script) :"

        if file_exists_on_branch "${branch}" "${CI_FILE_PATH}"; then
            print_success "${CI_FILE_PATH} est sur ${branch}."
            return 0
        fi

        print_warning "${CI_FILE_PATH} n'est toujours pas sur ${branch} sur GitHub."
    done
}
