#!/usr/bin/bash
#
# encamp sync: sync the encamp repository with its git remote
#
# Usage:
#   encamp sync push [message]   Commit local changes and push unpushed commits
#   encamp sync pull             Pull upstream changes and re-stow config-user
#
# Sourced by main.sh, which provides SCRIPT_DIR and sources settings.sh and utils.sh
#

sync_usage() {
    cat <<USAGE
Usage: encamp sync <command> [message]

Commands:
  push [message]   Commit local changes and push unpushed commits, confirming each
                   (default message: "Update config-user <date>"). The hostname
                   is added to the end of the message, e.g. "... (stargate)"
  pull             Pull upstream changes and re-stow config-user for each recorded target

Examples:
  encamp sync pull
  encamp sync push 'Update zsh config'
USAGE
}

# Ask a yes/no question. Enter means yes. No input at all (closed stdin) means no.
sync_confirm() {
    local reply
    if ! read -r -p "===> $1 [Y/n] " reply; then
        echo
        return 1
    fi
    [[ "${reply}" =~ ^([Yy]([Ee][Ss])?)?$ ]]
}

sync_push() {
    # Git output is left unsuppressed on purpose, as in sync_pull
    local repo="${SHARE_DIR}" ahead
    if [ -n "$(git -C "${repo}" status --porcelain)" ]; then
        git -C "${repo}" status --short
        if sync_confirm "Commit all of these changes as '${MESSAGE}'?"; then
            git -C "${repo}" add -A || { log "Error: git add failed"; return 1; }
            git -C "${repo}" commit -m "${MESSAGE}" || { log "Error: git commit failed"; return 1; }
        else
            log "Skipping commit"
        fi
    else
        log "Nothing to commit, working tree clean"
    fi
    # A clean tree can still have unpushed commits: made by hand, or left over from a failed or declined push
    if ! ahead=$(git -C "${repo}" rev-list --count '@{upstream}..HEAD'); then
        log "Error: could not compare the current branch with its upstream"
        return 1
    fi
    if [ "${ahead:-0}" -eq 0 ]; then
        log "Nothing to push"
        return 0
    fi
    git -C "${repo}" --no-pager log --oneline '@{upstream}..HEAD'
    if ! sync_confirm "Push ${ahead} commit(s)?"; then
        log "Skipping push"
        return 0
    fi
    git -C "${repo}" push
}

sync_pull() {
    # SHARE_DIR is stowed into $HOME, so its files are live config: a conflict marker in one breaks whatever reads it.
    # Local edits (made through ~/.claude/skills, systemctl, ...) are carried across the pull only when they apply
    # cleanly. When they do not, upstream wins, the edits stay in a stash, and the pull fails loudly.
    # `git pull --autostash` is not used: it exits 0 even when re-applying the stash leaves conflict markers.
    # Git output is left unsuppressed on purpose: the user should always see what the pull did.
    local repo="${SHARE_DIR}" stashed="" conflicted
    if [ -n "$(git -C "${repo}" diff --name-only --diff-filter=U)" ]; then
        log "Error: ${repo} has unresolved merge conflicts. Resolve them (git -C ${repo} status), then run again"
        return 1
    fi
    git -C "${repo}" fetch || { log "Error: git fetch failed"; return 1; }
    if [ -n "$(git -C "${repo}" status --porcelain --untracked-files=no)" ]; then
        git -C "${repo}" stash push -m "encamp-sync pull $(date '+%Y-%m-%d %H:%M')" || { log "Error: could not stash local changes in ${repo}"; return 1; }
        stashed="yes"
    fi
    if ! git -C "${repo}" merge --ff-only '@{upstream}'; then
        log "Error: ${repo} has local commits and cannot fast-forward. Push or reset them, then run again"
        [ -n "${stashed}" ] && git -C "${repo}" stash pop
        return 1
    fi
    if [ -n "${stashed}" ]; then
        if git -C "${repo}" stash apply; then
            git -C "${repo}" stash drop
        else
            conflicted=$(git -C "${repo}" diff --name-only --diff-filter=U)
            # Put the conflicted files back to upstream so no conflict marker reaches a live file; keep the other local edits
            [ -n "${conflicted}" ] && git -C "${repo}" checkout HEAD -- ${conflicted}
            git -C "${repo}" reset --quiet
            log "Error: local edits in ${repo} conflict with upstream. Upstream was kept for:"
            log "${conflicted:-  (no file reported)}"
            log "Your edits are in $(git -C "${repo}" stash list -n 1 --format='%gd (%gs)'). Make them in the source repo, then: git -C ${repo} stash drop"
            return 1
        fi
    fi
    if [ ! -f "${STATE_DIR}/targets" ]; then
        log "Warning: no targets recorded in ${STATE_DIR}/targets, skipping re-stow"
        log "Run encamp apply <target> to set targets for this machine"
        return 0
    fi
    while IFS= read -r target; do
        log "Re-stowing config-user for target: ${target}"
        source "${SCRIPT_DIR}/targets/${target}.sh"
        config_user
    done < "${STATE_DIR}/targets"
}

sync_main() {
    local command="${1:-}"
    case "$command" in
        "") sync_usage; return 1 ;;
        -h|--help|help) sync_usage; return 0 ;;
        push|pull) ;;
        *) log "Error: invalid command '${command}'. Must be one of: push, pull"; return 1 ;;
    esac

    # install.sh clones over HTTPS so that it works before SSH is set up, so point origin at the SSH alias here
    if ! git -C "${SHARE_DIR}" remote set-url origin "${SYNC_REMOTE_URL}"; then
        log "Error: could not set the origin remote to ${SYNC_REMOTE_URL}"
        return 1
    fi

    case "$command" in
        # The hostname shows which machine a commit came from
        push) MESSAGE="${2:-"Update config-user $(date '+%Y-%m-%d %H:%M')"} ($(hostname -s))"; run_step sync_push "" ;;
        pull) run_step sync_pull "" ;;
    esac
}
