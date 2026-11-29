#!/usr/bin/env bash
#
# Messages and questions of init-repository.sh. This file is sourced, never executed.
#
# Every question is written on the standard error, like the prompt of "read -p": the
# answer alone goes to the standard output, so a caller can capture it with "$(...)".

#========#
# Colors #
#========#

# Plain text when the output is not a terminal, so a redirected output stays readable.
COLOR_BOLD=''
COLOR_GREEN=''
COLOR_YELLOW=''
COLOR_RED=''
COLOR_CYAN=''
COLOR_GREY=''
COLOR_RESET=''

if [ -t 2 ]; then
    COLOR_BOLD=$'\e[1m'
    COLOR_GREEN=$'\e[32m'
    COLOR_YELLOW=$'\e[33m'
    COLOR_RED=$'\e[31m'
    COLOR_CYAN=$'\e[36m'
    COLOR_GREY=$'\e[90m'
    COLOR_RESET=$'\e[0m'
fi

readonly COLOR_BOLD COLOR_GREEN COLOR_YELLOW COLOR_RED COLOR_CYAN COLOR_GREY COLOR_RESET

#==========#
# Messages #
#==========#

print_step() {
    local title="$1"

    echo >&2
    echo "${COLOR_BOLD}==> ${title}${COLOR_RESET}" >&2
}

print_success() {
    local message="$1"

    echo "  ${COLOR_GREEN}✔${COLOR_RESET} ${message}" >&2
}

print_skip() {
    local message="$1"

    echo "  ${COLOR_GREY}– ${message}${COLOR_RESET}" >&2
}

print_warning() {
    local message="$1"

    echo "  ${COLOR_YELLOW}⚠ ${message}${COLOR_RESET}" >&2
}

print_error() {
    local message="$1"

    echo "  ${COLOR_RED}✘ ${message}${COLOR_RESET}" >&2
}

print_info() {
    local message="$1"

    echo "    ${message}" >&2
}

# Prints shell commands for the user to run, one per line, ready to be copied.
print_commands() {
    local command_line

    for command_line in "$@"; do
        echo "      ${COLOR_CYAN}${command_line}${COLOR_RESET}" >&2
    done
}

# Tells what would change on GitHub, in dry-run mode.
print_simulation() {
    local description="$1"

    echo "  ${COLOR_CYAN}[simulation]${COLOR_RESET} ${description}" >&2
}

stop_with_error() {
    local message="$1"

    print_error "${message}"
    exit 1
}

#===========#
# Questions #
#===========#

# Succeeds when the answer is yes. The default answer, "yes" or "no", is the one taken
# when the user only presses Enter.
ask_yes_no() {
    local question="$1"
    local default_answer="$2"

    local choices='[o/N]'
    if [ "${default_answer}" = yes ]; then
        choices='[O/n]'
    fi

    local answer
    while true; do
        read -r -p "  ${COLOR_BOLD}?${COLOR_RESET} ${question} ${choices} " answer
        answer="${answer:-${default_answer}}"

        case "${answer,,}" in
            o | oui | y | yes) return 0 ;;
            n | non | no) return 1 ;;
        esac

        print_warning "Réponds par o (oui) ou n (non)."
    done
}

# Prints the answer, or the default value when the user only presses Enter.
ask_text() {
    local question="$1"
    local default_value="$2"

    local prompt="  ${COLOR_BOLD}?${COLOR_RESET} ${question} : "
    if [ -n "${default_value}" ]; then
        prompt="  ${COLOR_BOLD}?${COLOR_RESET} ${question} [${default_value}] : "
    fi

    local answer
    read -r -p "${prompt}" answer
    echo "${answer:-${default_value}}"
}

# Prints the answer, typed without being shown on the screen: passwords and tokens.
ask_hidden_text() {
    local question="$1"

    local answer
    read -r -s -p "  ${COLOR_BOLD}?${COLOR_RESET} ${question} (saisie masquée) : " answer
    echo >&2
    echo "${answer}"
}

# Prints the path of an existing file, "~" expanded. Prints nothing when the user only
# presses Enter. Tab completes the path.
ask_file_path() {
    local question="$1"

    local file_path
    while true; do
        read -r -e -p "  ${COLOR_BOLD}?${COLOR_RESET} ${question} (chemin du fichier) : " file_path
        file_path="${file_path/#\~/${HOME}}"

        if [ -z "${file_path}" ] || [ -f "${file_path}" ]; then
            echo "${file_path}"
            return 0
        fi

        print_warning "Fichier introuvable : ${file_path}"
    done
}

# Prints "true" or "false".
ask_boolean() {
    local question="$1"
    local default_value="$2"

    local answer
    while true; do
        answer=$(ask_text "${question} (true ou false)" "${default_value}")

        if [ "${answer}" = true ] || [ "${answer}" = false ]; then
            echo "${answer}"
            return 0
        fi

        print_warning "Réponds par true ou false."
    done
}

wait_for_enter() {
    local message="$1"

    read -r -p "  ${COLOR_BOLD}…${COLOR_RESET} ${message} " _
}
