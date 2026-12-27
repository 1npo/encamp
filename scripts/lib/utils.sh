#!/usr/bin/bash
#
# Defines utility functions used by the other encamp scripts
#

VERSION_FILE="$(dirname "${BASH_SOURCE[0]}")/../../VERSION"
VERSION=$(cat "$VERSION_FILE")

log() {
    echo "===> $*"
}

run_step() {
    local func="$1"
    local check_cmd="$2"
    shift 2
    if [[ -n "$check_cmd" ]] && command -v "$check_cmd" &>/dev/null; then
        log "Skipping ${func}: '${check_cmd}' is already in \$PATH"
        return 0
    fi
    log "Running ${func}..."
    "$func" "$@"
    local exit_code=$?
    if [ $exit_code -eq 130 ]; then
        cleanup
    fi
    if [ $exit_code -ne 0 ]; then
        log "Error: ${func} failed with exit code ${exit_code}"
        exit $exit_code
    fi
    log "Finished running ${func}"
}

cleanup() {
    log "Received Ctrl-C from user, quitting..."
    exit 1
}

# Ask a yes/no question. Enter means yes. No input at all (closed stdin) means no.
confirm() {
    local reply
    if ! read -r -p "===> $1 [Y/n] " reply; then
        echo
        return 1
    fi
    [[ "${reply}" =~ ^([Yy]([Ee][Ss])?)?$ ]]
}

# --- Helpers for update checks (see lib/updates.sh) ---

# Print "name<TAB>installed<TAB>latest" if the installed version is older than the latest one. Fails if either is
# unknown, so a broken version lookup is reported instead of passing for "up to date".
report_outdated() {
    local name="$1" installed="$2" latest="$3"
    if [[ -z "$installed" || -z "$latest" ]]; then
        echo "${name}: could not find the installed or latest version (installed: '${installed}', latest: '${latest}')" >&2
        return 1
    fi
    # dpkg sorts '~' before a release, so 1.2.0-dev is older than 1.2.0
    if dpkg --compare-versions "${installed/-dev/~dev}" lt "${latest/-dev/~dev}"; then
        printf '%s\t%s\t%s\n' "$name" "$installed" "$latest"
    fi
}

# Print the version of a GitHub repository's latest release, without a leading "v"
github_latest() {
    local url
    url=$(curl -fsSLI --max-time 30 -o /dev/null -w '%{url_effective}' "https://github.com/$1/releases/latest") || return 1
    [[ "$url" == */tag/* ]] || return 1
    url="${url##*/tag/}"
    echo "${url#v}"
}

# Print the installed version of a Debian package, or nothing
deb_version() {
    local status version
    read -r status version < <(dpkg-query -W -f '${db:Status-Status} ${Version}\n' "$1" 2>/dev/null)
    [[ "$status" == "installed" ]] && echo "$version"
    return 0
}

# Report a git clone that is behind its upstream
outdated_git_clone() {
    local name="$1" dir="$2" behind
    [[ -d "${dir}/.git" ]] || return 0
    GIT_TERMINAL_PROMPT=0 timeout 30 git -C "$dir" fetch --quiet </dev/null || return 1
    behind=$(git -C "$dir" rev-list --count 'HEAD..@{upstream}') || return 1
    if (( behind > 0 )); then
        printf '%s\t%s\t%s\n' "$name" "$(git -C "$dir" rev-parse --short HEAD)" \
            "$(git -C "$dir" rev-parse --short '@{upstream}')"
    fi
}
