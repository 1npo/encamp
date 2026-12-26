#!/usr/bin/bash
#
# encamp status: show what encamp knows about this machine
#
# Sourced by main.sh, which provides SCRIPT_DIR and sources settings.sh and utils.sh
#

status_usage() {
    echo "Usage: encamp status [changes]"
    echo
    echo "Show the version, applied targets, and repository state on this machine."
    echo "It fetches from the git remote first. If that fails, it reports the state as of the last fetch."
    echo
    echo "Commands:"
    echo "  changes   List the uncommitted changes in the repository, without fetching"
}

# Update the remote-tracking branches. This must never prompt or hang, because status has to work without a network.
status_fetch() {
    GIT_TERMINAL_PROMPT=0 GIT_ASKPASS="" GIT_SSH_COMMAND="ssh -o BatchMode=yes -o ConnectTimeout=5" \
        timeout -k 2 10 git -C "$1" fetch --quiet &>/dev/null </dev/null
}

# List the entries that 'encamp status' counts, in git's short format
status_changes() {
    local repo="${SHARE_DIR}" changes
    if [[ ! -d "${repo}/.git" ]] || ! command -v git &>/dev/null; then
        log "Error: ${repo} is not a git checkout, or git is not installed"
        return 1
    fi
    if ! changes=$(git -C "${repo}" status --short); then
        log "Error: git status failed in ${repo}"
        return 1
    fi
    if [[ -n "${changes}" ]]; then
        echo "${changes}"
    else
        log "Nothing to commit, working tree clean"
    fi
}

status_main() {
    case "${1:-}" in
        "") ;;
        changes)
            if (( $# == 1 )); then
                status_changes
                return
            fi
            log "Error: 'encamp status changes' takes no arguments. Run 'encamp status help'."
            return 1
            ;;
        -h|--help|help) status_usage; return 0 ;;
        *) log "Error: invalid command '${1}'. Must be: changes. Run 'encamp status help'."; return 1 ;;
    esac

    local repo="${SHARE_DIR}" targets branch counts behind ahead dirty changes fetched note

    # Underline only on a terminal, so piped output has no escape codes
    if [[ -t 1 ]]; then
        printf '\033[4mSTATUS\033[0m\n'
    else
        echo "STATUS"
    fi
    echo "Version      -> encamp v${VERSION}"
    if [[ -e "${BIN_DIR}/encamp" ]]; then
        echo "Command      -> ${BIN_DIR}/encamp"
    else
        echo "Command      -> encamp not found in ${BIN_DIR}"
    fi
    echo "Repository   -> ${repo}"

    if [[ -d "${repo}/.git" ]] && command -v git &>/dev/null; then
        branch=$(git -C "${repo}" rev-parse --abbrev-ref HEAD 2>/dev/null)
        echo "Branch       -> ${branch:-unknown}"
        # Count the same entries 'encamp sync push' lists (an untracked directory counts once)
        changes=$(git -C "${repo}" status --porcelain 2>/dev/null | wc -l)
        if (( changes == 1 )); then
            dirty="1 uncommitted change (encamp sync push)"
        elif (( changes > 1 )); then
            dirty="${changes} uncommitted changes (encamp sync push)"
        else
            dirty="clean"
        fi
        echo "Working tree -> ${dirty}"
        fetched="yes"
        # Without an upstream there is nothing to compare, so don't touch the network
        if git -C "${repo}" rev-parse --abbrev-ref '@{upstream}' &>/dev/null; then
            status_fetch "${repo}" || fetched=""
        fi
        if counts=$(git -C "${repo}" rev-list --left-right --count '@{upstream}...HEAD' 2>/dev/null); then
            read -r behind ahead <<< "$counts"
            note=""
            if [[ -z "${fetched}" ]]; then
                note=" (fetch failed, may be out of date)"
            elif (( behind > 0 && ahead > 0 )); then
                note=" (diverged: encamp sync pull can't fast-forward)"
            elif (( behind > 0 )); then
                note=" (run: encamp sync pull)"
            fi
            echo "Upstream     -> ${ahead} ahead, ${behind} behind${note}"
        else
            echo "Upstream     -> none"
        fi
    else
        echo "Branch       -> (not a git checkout)"
    fi

    if [[ -s "${STATE_DIR}/targets" ]]; then
        targets=$(paste -sd, "${STATE_DIR}/targets" | sed 's/,/, /g')
        echo "Targets      -> ${targets}"
    else
        echo "Targets      -> none applied (run: encamp apply <target>)"
    fi
}
