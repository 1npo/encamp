#!/usr/bin/bash
#
# encamp secrets: one pass store encrypted to your GnuPG key. CLI apps and systemd
# user services read it with `pass show` while gpg-agent holds the key's passphrase.
#
# See docs/guides/secrets.md
#

SECRETS_STORE="${PASSWORD_STORE_DIR:-${HOME}/.password-store}"

secrets_usage() {
    cat << EOF
Usage: encamp secrets <command>

Commands:
  init [--key <fingerprint>]
            Set up the pass store with your GnuPG key (creating the key or the
            store if missing), and unlock it
  unlock    Cache your key's passphrase in gpg-agent. Run it once after each
            reboot; services can read the store until gpg-agent forgets it
  status    Show the key, whether the store is unlocked, and the store

Examples:
  encamp secrets init
  encamp secrets unlock
  encamp secrets status
EOF
}

secrets_primary_fprs() {
    # stdin: gpg --with-colons key listing; prints each primary key's fingerprint
    awk -F: '/^(sec|pub):/ {want = 1; next} /^fpr:/ && want {print $10; want = 0}'
}

# The key the store is encrypted to (first recipient in its root .gpg-id), or with
# no store, your only secret key.
secrets_key() {
    local id fpr
    if [[ -f "${SECRETS_STORE}/.gpg-id" ]]; then
        id=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "${SECRETS_STORE}/.gpg-id" | head -n1)
        fpr=$(gpg --batch --list-secret-keys --with-colons "$id" 2> /dev/null | secrets_primary_fprs | head -n1)
        [[ -n "$fpr" ]] || { log "Error: no secret key for ${id} (from ${SECRETS_STORE}/.gpg-id)" >&2; return 1; }
        echo "$fpr"
        return 0
    fi
    fpr=$(gpg --batch --list-secret-keys --with-colons 2> /dev/null | secrets_primary_fprs)
    case $(printf '%s' "$fpr" | grep -c .) in
        1) echo "$fpr" ;;
        0) log "Error: no GnuPG secret key. Run: encamp secrets init" >&2; return 1 ;;
        *) log "Error: several secret keys; choose one with: encamp secrets init --key <fingerprint>" >&2; return 1 ;;
    esac
}

# Keygrips of the key's encryption-capable (sub)keys: the ones decryption caches.
secrets_keygrips() {
    gpg --batch --with-keygrip --with-colons --list-secret-keys "$1" 2> /dev/null \
        | awk -F: '/^(sec|ssb):/ {enc = ($12 ~ /e/)} /^grp:/ && enc {print $10}'
}

secrets_unlocked() {
    local grip
    for grip in $(secrets_keygrips "$1"); do
        gpg-connect-agent "keyinfo ${grip}" /bye 2> /dev/null | awk '$1 == "S" && $7 == "1" {found = 1} END {exit !found}' \
            && return 0
    done
    return 1
}

secrets_cache_days() {
    local seconds
    seconds=$(gpgconf --list-options gpg-agent 2> /dev/null | awk -F: '$1 == "max-cache-ttl" {print ($10 != "" ? $10 : $8)}')
    [[ "$seconds" =~ ^[0-9]+$ ]] && echo $((seconds / 86400))
}

secrets_unlock() {
    local fpr
    fpr=$(secrets_key) || return 1
    if secrets_unlocked "$fpr"; then
        log "Already unlocked: gpg-agent holds the passphrase for ${fpr}"
        return 0
    fi
    # Point pinentry at this terminal (needed over SSH), then decrypt something
    # small so gpg-agent asks for the passphrase and caches it.
    GPG_TTY=$(tty) && export GPG_TTY
    gpg-connect-agent updatestartuptty /bye > /dev/null 2>&1
    echo "encamp-unlock" | gpg --batch --quiet --trust-model always --encrypt --recipient "$fpr" \
        | gpg --quiet --decrypt > /dev/null || { log "Error: unlock failed"; return 1; }
    if secrets_unlocked "$fpr"; then
        log "Unlocked: services can read the store for up to $(secrets_cache_days) days, or until gpg-agent restarts"
    else
        log "Error: gpg-agent did not cache the passphrase; check default-cache-ttl in ~/.gnupg/gpg-agent.conf"
        return 1
    fi
}

secrets_init() {
    local key="" fpr id found=false days
    while (($#)); do
        case "$1" in
            --key) [[ -n "${2:-}" ]] || { log "Error: --key needs a fingerprint"; return 1; }; key="$2"; shift ;;
            *) log "Error: unknown option: $1"; return 1 ;;
        esac
        shift
    done

    if [[ -n "$key" ]]; then
        fpr=$(gpg --batch --list-secret-keys --with-colons "$key" 2> /dev/null | secrets_primary_fprs | head -n1)
        [[ -n "$fpr" ]] || { log "Error: no secret key ${key} in your keyring"; return 1; }
    elif ! fpr=$(secrets_key 2> /dev/null); then
        if gpg --batch --list-secret-keys --with-colons 2> /dev/null | grep -q '^sec:'; then
            secrets_key > /dev/null  # prints why (several keys, or the store's key is missing)
            return 1
        fi
        local name email
        log "No GnuPG key found; creating one (gpg asks for its passphrase)"
        read -rp "Your name: " name
        read -rp "Your email: " email
        [[ -n "$name" && -n "$email" ]] || { log "Error: name and email are required"; return 1; }
        gpg --quick-generate-key "${name} <${email}>" default default never || { log "Error: key generation failed"; return 1; }
        fpr=$(gpg --batch --list-secret-keys --with-colons "$email" | secrets_primary_fprs | head -n1)
    fi
    log "GnuPG key: ${fpr}"

    if [[ ! -f "${SECRETS_STORE}/.gpg-id" ]]; then
        pass init "$fpr" > /dev/null || { log "Error: pass init failed"; return 1; }
        log "Created the pass store at ${SECRETS_STORE}"
    else
        while IFS= read -r id; do
            gpg --batch --list-keys --with-colons "$id" 2> /dev/null | grep -q "^fpr:.*:${fpr}:" && found=true
        done < <(sed -e 's/#.*//' -e 's/[[:space:]]//g' -e '/^$/d' "${SECRETS_STORE}/.gpg-id")
        $found || { log "Error: ${SECRETS_STORE}/.gpg-id does not list ${fpr}"; return 1; }
        log "pass store: ${SECRETS_STORE}"
    fi

    days=$(secrets_cache_days)
    if [[ -n "$days" ]] && ((days < 1)); then
        log "Warning: gpg-agent forgets the passphrase within a day. Run: encamp apply base config-user (stows ~/.gnupg/gpg-agent.conf)"
    fi

    secrets_unlock || return 1
    log "Done"
}

secrets_status() {
    local fpr count
    if fpr=$(secrets_key 2> /dev/null); then
        log "GnuPG key: ${fpr}"
        if secrets_unlocked "$fpr"; then
            log "Unlocked: yes (gpg-agent keeps it up to $(secrets_cache_days) days)"
        else
            log "Unlocked: no. Run: encamp secrets unlock"
        fi
    else
        log "GnuPG key: none. Run: encamp secrets init"
    fi
    if [[ -f "${SECRETS_STORE}/.gpg-id" ]]; then
        count=$(find "$SECRETS_STORE" -path "${SECRETS_STORE}/.git" -prune -o -type f -name '*.gpg' -print | wc -l)
        log "pass store: ${SECRETS_STORE} (${count} entries)"
    else
        log "pass store: none at ${SECRETS_STORE}"
    fi
}

secrets_main() {
    local command="${1:-}"
    shift 2> /dev/null
    case "$command" in
        init) secrets_init "$@" ;;
        unlock) secrets_unlock ;;
        status) secrets_status ;;
        "" | -h | --help | help) secrets_usage; [[ -n "$command" ]] ;;
        *) log "Error: invalid secrets command '${command}'. Must be one of: init, unlock, status"; return 1 ;;
    esac
}
