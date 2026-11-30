#!/usr/bin/bash
#
# Entry point for encamp
#

SCRIPT_DIR=$(dirname "$(realpath "${BASH_SOURCE[0]}")")

source "${SCRIPT_DIR}/settings.sh"
source "${SCRIPT_DIR}/lib/utils.sh"

trap cleanup INT
trap cleanup SIGINT

MODULES=(
    all
    config-user
    config-system
    packages
    services
)

TARGETS_PATTERN=$(IFS="|"; echo "${TARGETS[*]}")
TARGETS_STRING=$((IFS=","; echo "${TARGETS[*]}") | sed 's/,/, /g')

MODULES_PATTERN=$(IFS="|"; echo "${MODULES[*]}")
MODULES_STRING=$((IFS=","; echo "${MODULES[*]}") | sed 's/,/, /g')

usage() {
    cat <<USAGE
encamp v${VERSION}: set up a machine from a git repo of packages, configs and services

Usage: encamp <command> [args]

Commands:
  apply <target> [module]      Set up this machine (module defaults to 'all')
  sync <push|pull> [message]   Sync the encamp repo with its git remote
  status                       Show the version, applied targets and repo state
  guides [list|<name>]         Browse or read the guides
  secrets <command>            Manage secrets (run: encamp secrets help)
  help                         Show this message

Targets: ${TARGETS_STRING}
Modules: ${MODULES_STRING}

Examples:
  encamp apply base
  encamp apply desktop packages
  encamp sync push "updated zsh config"
  encamp guides secrets

'encamp-sync <args>' is the same as 'encamp sync <args>'.
USAGE
}

# These commands never need the startup banner, so dispatch them first
COMMAND="${1:-}"
case "$COMMAND" in
    help|-h|--help) usage; exit 0 ;;
    version|-v|--version) echo "encamp v${VERSION}"; exit 0 ;;
    guides)  shift; source "${SCRIPT_DIR}/lib/guides.sh"; guides_main "$@"; exit $? ;;
    sync)    shift; source "${SCRIPT_DIR}/lib/sync.sh"; sync_main "$@"; exit $? ;;
    status)  shift; source "${SCRIPT_DIR}/lib/status.sh"; status_main "$@"; exit $? ;;
esac

log "Starting encamp v${VERSION}"

if [ $# -lt 1 ]; then
    usage
    exit 1
fi

case "$COMMAND" in
    secrets) shift; source "${SCRIPT_DIR}/lib/secrets.sh"; secrets_main "$@"; exit $? ;;
    apply)   shift ;;
    *)
        # Legacy form: 'encamp <target> [module]' is 'encamp apply <target> [module]'
        if [[ "$COMMAND" =~ ^($TARGETS_PATTERN)$ ]]; then
            log "Note: 'encamp ${COMMAND}' is deprecated. Use 'encamp apply ${COMMAND}'."
        else
            log "Error: unknown command '${COMMAND}'. Must be one of: apply, sync, status, guides, secrets, help"
            log "Run 'encamp help' for usage."
            exit 1
        fi
        ;;
esac

TARGET="${1:-}"
MODULE="${2:-all}"

if [[ -z "$TARGET" ]]; then
    log "Error: 'encamp apply' needs a target. Must be one of: $TARGETS_STRING"
    exit 1
fi

if [[ ! "$TARGET" =~ ^($TARGETS_PATTERN)$ ]]; then
    log "Error: invalid target '$TARGET'. Must be one of: $TARGETS_STRING"
    exit 1
fi

if [[ ! "$MODULE" =~ ^($MODULES_PATTERN)$ ]]; then
    log "Error: invalid module '$MODULE'. Must be one of: $MODULES_STRING"
    exit 1
fi

grep -qxF "${TARGET}" "${STATE_DIR}/targets" 2>/dev/null || echo "${TARGET}" >> "${STATE_DIR}/targets"

log "Encamping on this target: ${TARGET}"
log "Encamping this module: ${MODULE}"

source "${SCRIPT_DIR}/targets/${TARGET}.sh"

case "$MODULE" in
    all)           packages; config_user; config_system; services ;;
    packages)      packages ;;
    config-user)   config_user ;;
    config-system) config_system ;;
    services)      services ;;
esac
