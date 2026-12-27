#!/usr/bin/bash
#
# encamp updates: list the installed packages that have updates, and install the updates
#
# This works from each target's own packages() list. It replaces run_step, so that calling packages() checks each step
# instead of installing it: the step install_<name> is checked with outdated_<name>, and updated with update_<name>, or
# with install_<name> if there is no update_<name>. Both get the same arguments as the install step.
#
# Sourced by main.sh, which provides SCRIPT_DIR and sources settings.sh and utils.sh
#

updates_usage() {
    cat <<USAGE
Usage: encamp updates [apply]

List the installed packages that have updates, for every target applied on this machine.
This covers everything the targets install, whether it comes from apt, cargo, uv or a vendor's installer.
Checking needs no sudo and installs nothing.

Commands:
  apply   List the updates, ask, then install them all
USAGE
}

# Call packages() of a target, with run_step replaced by the given function. Runs in a subshell, so targets don't mix.
# UPDATES_FILE is a path unique to each step, and is the same for a step in every pass.
updates_each_step() (
    handler="$1" UPDATES_TARGET="$2"
    source "${SCRIPT_DIR}/targets/${UPDATES_TARGET}.sh"
    step=0
    run_step() {
        local func="$1" check_cmd="${2:-}"
        shift $(( $# < 2 ? $# : 2 ))
        step=$((step + 1))
        UPDATES_FILE="${UPDATES_DIR}/${UPDATES_TARGET}.$(printf '%03d' "$step")"
        "$handler" "$func" "$check_cmd" "$@"
    }
    packages
    wait
)

# Check one step in the background. Its updates go to $UPDATES_FILE, and any problem to a file next to it.
updates_check_step() {
    local func="$1" check_cmd="$2" name="${1#install_}" file="$UPDATES_FILE"
    shift 2
    if [[ -n "$check_cmd" ]] && ! command -v "$check_cmd" &>/dev/null; then
        echo "$name" > "${file}.missing"
    elif ! declare -F "outdated_${name}" >/dev/null; then
        echo "${name}: ${func} has no outdated_${name} function" > "${file}.failed"
    else
        {
            if ! "outdated_${name}" "$@" > "$file" 2> "${file}.stderr" </dev/null; then
                { echo "${name}: the check failed"; sed 's/^/  /' "${file}.stderr"; } > "${file}.failed"
            fi
        } &
    fi
}

# Update one step, if the check found updates for it. A failure doesn't stop the other updates.
updates_apply_step() {
    local func="$1" name="${1#install_}"
    shift 2
    [[ -s "$UPDATES_FILE" ]] || return 0
    declare -F "update_${name}" >/dev/null && func="update_${name}"
    log "Running ${func}..."
    if "$func" "$@"; then
        log "Finished running ${func}"
    else
        log "Error: ${func} failed"
        echo "$name" > "${UPDATES_FILE}.update-failed"
    fi
}

# Print the contents of every step's file with the given suffix
updates_collect() {
    find "$UPDATES_DIR" -name "*.[0-9][0-9][0-9]$1" -print0 | sort -z | xargs -0r cat
}

updates_main() {
    local apply="" targets target updates missing problems failed status=0
    case "${1:-}" in
        "") ;;
        apply) apply="yes" ;;
        -h|--help|help) updates_usage; return 0 ;;
        *) log "Error: invalid command '${1}'. Must be: apply. Run 'encamp updates help'."; return 1 ;;
    esac
    if (( $# > 1 )); then
        log "Error: 'encamp updates ${1}' takes no arguments. Run 'encamp updates help'."
        return 1
    fi

    mapfile -t targets < <(cat "${STATE_DIR}/targets" 2>/dev/null)
    if (( ${#targets[@]} == 0 )); then
        log "Error: no targets applied on this machine (run: encamp apply <target>)"
        return 1
    fi
    for target in "${targets[@]}"; do
        if [[ ! -f "${SCRIPT_DIR}/targets/${target}.sh" ]]; then
            log "Error: unknown target '${target}' in ${STATE_DIR}/targets"
            return 1
        fi
    done

    UPDATES_DIR=$(mktemp -d) || return 1
    trap 'rm -rf "$UPDATES_DIR"' EXIT

    log "Checking for updates (targets: $(IFS=,; echo "${targets[*]}" | sed 's/,/, /g'))..."
    source "${SCRIPT_DIR}/lib/install_via.sh"
    if ! refresh_apt_check; then
        log "Error: could not refresh the apt package lists. apt results may be out of date"
        status=1
    fi
    for target in "${targets[@]}"; do
        updates_each_step updates_check_step "$target"
    done

    updates=$(updates_collect "")
    missing=$(updates_collect .missing | paste -sd, | sed 's/,/, /g')
    problems=$(updates_collect .failed)
    if [[ -n "$updates" ]]; then
        { printf 'PACKAGE\tINSTALLED\tLATEST\n'; echo "$updates"; } | column -t -s $'\t'
    elif [[ -z "$problems" && "$status" -eq 0 ]]; then
        log "Everything is up to date"
    else
        log "No updates found"
    fi
    [[ -z "$missing" ]] || log "Not installed (run: encamp apply <target> packages): ${missing}"
    if [[ -n "$problems" ]]; then
        log "Error: could not check these:"
        echo "$problems"
        status=1
    fi

    [[ -n "$updates" ]] || return $status
    if [[ -z "$apply" ]]; then
        log "To install the updates, run: encamp updates apply"
        return $status
    fi
    if ! confirm "Install these updates?"; then
        log "No updates installed"
        return $status
    fi
    for target in "${targets[@]}"; do
        updates_each_step updates_apply_step "$target"
    done
    failed=$(updates_collect .update-failed | paste -sd, | sed 's/,/, /g')
    if [[ -n "$failed" ]]; then
        log "Error: these updates failed: ${failed}. Fix the cause and run 'encamp updates apply' again"
        return 1
    fi
    log "All updates installed"
    return $status
}
