#!/usr/bin/bash
#
# encamp status: show what encamp knows about this machine
#
# Sourced by main.sh, which provides SCRIPT_DIR and sources settings.sh and utils.sh
#

status_usage() {
    echo "Usage: encamp status"
    echo
    echo "Show the version, applied targets, and repository state on this machine."
}

status_main() {
    case "${1:-}" in
        "") ;;
        -h|--help|help) status_usage; return 0 ;;
        *) log "Error: 'encamp status' takes no arguments. Run 'encamp status help'."; return 1 ;;
    esac

    local repo="${SHARE_DIR}" targets branch counts behind ahead dirty

    echo "encamp v${VERSION}"
    echo "Repository: ${repo}"

    if [[ -d "${repo}/.git" ]] && command -v git &>/dev/null; then
        branch=$(git -C "${repo}" rev-parse --abbrev-ref HEAD 2>/dev/null)
        echo "Branch:     ${branch:-unknown}"
        if [[ -n "$(git -C "${repo}" status --porcelain 2>/dev/null)" ]]; then
            dirty="uncommitted changes (encamp sync push)"
        else
            dirty="clean"
        fi
        echo "Working tree: ${dirty}"
        if counts=$(git -C "${repo}" rev-list --left-right --count '@{upstream}...HEAD' 2>/dev/null); then
            read -r behind ahead <<< "$counts"
            echo "Upstream:   ${ahead} ahead, ${behind} behind (as of last fetch)"
        else
            echo "Upstream:   none"
        fi
    else
        echo "Branch:     (not a git checkout)"
    fi

    if [[ -s "${STATE_DIR}/targets" ]]; then
        targets=$(paste -sd, "${STATE_DIR}/targets" | sed 's/,/, /g')
        echo "Targets:    ${targets}"
    else
        echo "Targets:    none applied (run: encamp apply <target>)"
    fi

    local cmd
    for cmd in encamp encamp-sync; do
        if [[ -e "${BIN_DIR}/${cmd}" ]]; then
            echo "Command:    ${BIN_DIR}/${cmd}"
        else
            echo "Command:    ${cmd} not found in ${BIN_DIR}"
        fi
    done
}
