#!/usr/bin/bash
#
# encamp secrets: one pass store encrypted to your GnuPG key. CLI apps and systemd
# user services read it with `pass show` while gpg-agent holds the key's passphrase.
#
# push and restore mirror the store into a Bitwarden folder: one secure note per
# entry, whose name and hidden "pass_path" field hold the entry path and whose notes
# hold its text. Secrets only travel through pipes: never through command-line
# arguments, here-strings, or temporary files.
#
# See docs/guides/secrets.md
#

SECRETS_STORE="${PASSWORD_STORE_DIR:-${HOME}/.password-store}"

secrets_usage() {
    cat << EOF
Usage: encamp secrets <command> [options]

Commands:
  init [--key <fingerprint>] [--no-bw]
            Set up the pass store with your GnuPG key (creating the key or the
            store if missing), unlock it, and log in to Bitwarden
  unlock    Cache your key's passphrase in gpg-agent. Run it once after each
            reboot; services can read the store until gpg-agent forgets it
  status    Show the key, whether the store is unlocked, the store, and Bitwarden
  push [--dry-run] [--folder <name>]
            Mirror the store into Bitwarden: create, update, and delete notes so
            the folder matches the store exactly
  restore [--dry-run] [--force] [--folder <name>]
            Write the Bitwarden mirror into the store. Missing entries are
            created; entries that differ are only overwritten with --force.
            Nothing is deleted from the store.

Options:
  --dry-run        Show what would change without changing anything
  --force          restore: overwrite entries that differ from Bitwarden
  --folder <name>  Bitwarden folder that holds the mirror (default: pass, or \$PASS_BW_FOLDER)

Environment:
  PASSWORD_STORE_DIR  pass store (default: ~/.password-store)
  BW_SESSION          an unlocked Bitwarden session; when unset, push and restore
                      ask for your master password

Examples:
  encamp secrets init
  encamp secrets unlock
  encamp secrets push --dry-run
  encamp secrets push
  encamp secrets restore --force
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
    local key="" no_bw=false fpr id found=false days
    while (($#)); do
        case "$1" in
            --key) [[ -n "${2:-}" ]] || { log "Error: --key needs a fingerprint"; return 1; }; key="$2"; shift ;;
            --no-bw) no_bw=true ;;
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
        log "Warning: gpg-agent forgets the passphrase within a day. Run: encamp base config-user (stows ~/.gnupg/gpg-agent.conf)"
    fi

    secrets_unlock || return 1

    if ! $no_bw && command -v bw > /dev/null 2>&1; then
        if [[ "$(bw status 2> /dev/null | jq -r '.status')" == "unauthenticated" ]]; then
            log "Logging in to Bitwarden..."
            bw login > /dev/null || log "Warning: bw login failed; run it later, then: encamp secrets push"
        fi
    fi
    log "Done. Mirror the store to Bitwarden with: encamp secrets push"
}

secrets_status() {
    local fpr count status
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
    if command -v bw > /dev/null 2>&1; then
        status=$(bw status 2> /dev/null | jq -r '.status')
        log "Bitwarden CLI: ${status:-unknown}"
    else
        log "Bitwarden CLI: not installed"
    fi
}

# --- Bitwarden mirror --------------------------------------------------------------

SECRETS_BW_FOLDER="${PASS_BW_FOLDER:-pass}"
SECRETS_BW_MAX_NOTE_CHARS=7000  # Bitwarden caps encrypted notes at 10,000 characters
SECRETS_BW_DRY_RUN=false
SECRETS_BW_FORCE=false
SECRETS_BW_FAILED=0

secrets_die() {
    log "Error: $*" >&2
    exit 1
}

secrets_bw_require_cmds() {
    local cmd
    for cmd in "$@"; do
        command -v "$cmd" > /dev/null 2>&1 || secrets_die "${cmd} is not installed"
    done
}

secrets_bw_sha() {
    sha256sum | cut -d' ' -f1
}

# An entry path must stay inside the store: no absolute paths, no "..", no empty parts.
secrets_bw_valid_entry_path() {
    local path="$1"
    [[ -n "$path" && "$path" != /* && "$path" != *//* && "$path" != */ ]] || return 1
    [[ "/${path}/" != */../* && "/${path}/" != */./* ]] || return 1
    [[ "$path" != *$'\n'* && "$path" != *$'\t'* ]] || return 1
}

secrets_bw_unlock() {
    local status
    status=$(bw status 2> /dev/null | jq -r '.status') || secrets_die "bw status failed"
    case "$status" in
        unlocked) ;;
        locked)
            local password
            [[ -r /dev/tty ]] || secrets_die "Bitwarden is locked and there is no terminal. Set BW_SESSION (bw unlock --raw)"
            read -rsp "Bitwarden master password: " password < /dev/tty || secrets_die "no password entered"
            echo > /dev/tty
            BW_SESSION=$(PASS_BW_SYNC_PASSWORD="$password" bw unlock --passwordenv PASS_BW_SYNC_PASSWORD --raw 2> /dev/null)
            unset password
            [[ -n "$BW_SESSION" ]] || secrets_die "bw unlock failed (wrong password?)"
            export BW_SESSION
            ;;
        unauthenticated) secrets_die "Bitwarden is not logged in. Run: bw login" ;;
        *) secrets_die "unexpected bw status: ${status}" ;;
    esac
    bw sync > /dev/null || secrets_die "bw sync failed"
}

secrets_bw_folder_id() {
    bw list folders 2> /dev/null \
        | jq -r --arg name "$SECRETS_BW_FOLDER" '[.[] | select(.name == $name)][0].id // empty'
}

secrets_bw_create_folder() {
    jq -n --arg name "$SECRETS_BW_FOLDER" '{name: $name}' | bw encode | bw create folder 2> /dev/null \
        | jq -r '.id'
}

# Prints "<pass_path>\t<item id>" for every mirror item that carries a pass_path field.
secrets_bw_mirror_index() {
    local items="$1"
    printf '%s' "$items" | jq -r '
        .[] | ((.fields // []) | map(select(.name == "pass_path")) | .[0].value) as $path
        | select($path != null) | [$path, .id] | @tsv'
}

secrets_bw_mirror_notes() {
    local items="$1" id="$2"
    printf '%s' "$items" | jq -j --arg id "$id" '.[] | select(.id == $id) | .notes // ""'
}

secrets_bw_store_entries() {
    [[ -d "$SECRETS_STORE" ]] || secrets_die "no pass store at ${SECRETS_STORE}"
    find "$SECRETS_STORE" -path "${SECRETS_STORE}/.git" -prune -o -type f -name '*.gpg' -printf '%P\n' \
        | sed 's/\.gpg$//' | LC_ALL=C sort
}

# Runs `pass show`, keeping the text exactly but without trailing newlines.
secrets_bw_pass_content() {
    local out
    out=$(pass show "$1") || return 1
    printf '%s' "$out"
}

secrets_bw_note_json() {
    # stdin: the entry's text; $1: entry path; $2: folder id
    jq -Rs --arg path "$1" --arg folder "$2" '{
        organizationId: null, collectionIds: null, folderId: $folder,
        type: 2, secureNote: {type: 0}, reprompt: 0, favorite: false,
        name: $path, notes: .,
        fields: [{name: "pass_path", value: $path, type: 0}]
    }'
}

secrets_bw_push() {
    secrets_bw_require_cmds pass bw jq sha256sum
    secrets_bw_unlock

    local fid
    fid=$(secrets_bw_folder_id)
    if [[ -z "$fid" ]]; then
        if $SECRETS_BW_DRY_RUN; then
            log "Would create Bitwarden folder '${SECRETS_BW_FOLDER}'"
        else
            fid=$(secrets_bw_create_folder) && [[ -n "$fid" ]] || secrets_die "could not create folder '${SECRETS_BW_FOLDER}'"
            log "Created Bitwarden folder '${SECRETS_BW_FOLDER}'"
        fi
    fi

    local items="[]"
    if [[ -n "$fid" ]]; then
        items=$(bw list items --folderid "$fid" 2> /dev/null) || secrets_die "bw list items failed"
    fi

    local -A mirror=()
    local path id
    while IFS=$'\t' read -r path id; do
        [[ -n "$path" ]] && mirror["$path"]="$id"
    done < <(secrets_bw_mirror_index "$items")

    local created=0 updated=0 deleted=0 unchanged=0 content
    local -A seen=()
    while IFS= read -r path; do
        seen["$path"]=1
        if ! secrets_bw_valid_entry_path "$path"; then
            log "Skipping entry with an unsupported name: ${path}" >&2
            SECRETS_BW_FAILED=1
            continue
        fi
        if ! content=$(secrets_bw_pass_content "$path"); then
            log "Error: could not decrypt ${path}" >&2
            SECRETS_BW_FAILED=1
            continue
        fi
        if ((${#content} > SECRETS_BW_MAX_NOTE_CHARS)); then
            log "Error: ${path} is ${#content} characters; Bitwarden notes hold about ${SECRETS_BW_MAX_NOTE_CHARS}" >&2
            SECRETS_BW_FAILED=1
            continue
        fi
        id="${mirror[$path]:-}"
        if [[ -z "$id" ]]; then
            if $SECRETS_BW_DRY_RUN; then
                log "Would create ${path}"
            else
                printf '%s' "$content" | secrets_bw_note_json "$path" "$fid" | bw encode \
                    | bw create item > /dev/null 2>&1 || { log "Error: could not create ${path}" >&2; SECRETS_BW_FAILED=1; continue; }
                log "Created ${path}"
            fi
            ((created++))
        elif [[ "$(printf '%s' "$content" | secrets_bw_sha)" == "$(secrets_bw_mirror_notes "$items" "$id" | secrets_bw_sha)" ]]; then
            ((unchanged++))
        else
            if $SECRETS_BW_DRY_RUN; then
                log "Would update ${path}"
            else
                printf '%s' "$items" | jq --arg id "$id" '.[] | select(.id == $id)' \
                    | jq --rawfile notes /dev/fd/3 '.notes = $notes' 3< <(printf '%s' "$content") \
                    | bw encode | bw edit item "$id" > /dev/null 2>&1 \
                    || { log "Error: could not update ${path}" >&2; SECRETS_BW_FAILED=1; continue; }
                log "Updated ${path}"
            fi
            ((updated++))
        fi
    done < <(secrets_bw_store_entries)

    for path in "${!mirror[@]}"; do
        [[ -n "${seen[$path]:-}" ]] && continue
        if $SECRETS_BW_DRY_RUN; then
            log "Would delete ${path} (moves to the Bitwarden trash)"
        else
            bw delete item "${mirror[$path]}" > /dev/null 2>&1 \
                || { log "Error: could not delete ${path}" >&2; SECRETS_BW_FAILED=1; continue; }
            log "Deleted ${path} (in the Bitwarden trash for 30 days)"
        fi
        ((deleted++))
    done

    local verb="Mirrored"
    $SECRETS_BW_DRY_RUN && verb="Would mirror"
    log "${verb}: ${created} created, ${updated} updated, ${deleted} deleted, ${unchanged} unchanged"
    return "$SECRETS_BW_FAILED"
}

secrets_bw_restore() {
    secrets_bw_require_cmds pass bw jq sha256sum
    [[ -f "${SECRETS_STORE}/.gpg-id" ]] || secrets_die "no pass store at ${SECRETS_STORE}. Run: encamp secrets init"
    secrets_bw_unlock

    local fid
    fid=$(secrets_bw_folder_id)
    [[ -n "$fid" ]] || secrets_die "Bitwarden folder '${SECRETS_BW_FOLDER}' does not exist"
    local items
    items=$(bw list items --folderid "$fid" 2> /dev/null) || secrets_die "bw list items failed"

    local created=0 overwritten=0 differ=0 unchanged=0 path id notes current
    while IFS=$'\t' read -r path id; do
        [[ -n "$path" ]] || continue
        if ! secrets_bw_valid_entry_path "$path"; then
            log "Skipping item with an unsafe path: ${path}" >&2
            SECRETS_BW_FAILED=1
            continue
        fi
        notes=$(secrets_bw_mirror_notes "$items" "$id")
        if [[ -f "${SECRETS_STORE}/${path}.gpg" ]]; then
            if ! current=$(secrets_bw_pass_content "$path"); then
                log "Error: could not decrypt ${path}" >&2
                SECRETS_BW_FAILED=1
                continue
            fi
            if [[ "$(printf '%s' "$current" | secrets_bw_sha)" == "$(printf '%s' "$notes" | secrets_bw_sha)" ]]; then
                ((unchanged++))
                continue
            fi
            if ! $SECRETS_BW_FORCE; then
                log "Differs from Bitwarden (use --force to overwrite): ${path}"
                ((differ++))
                continue
            fi
            if $SECRETS_BW_DRY_RUN; then
                log "Would overwrite ${path}"
            else
                printf '%s\n' "$notes" | pass insert --multiline --force "$path" > /dev/null \
                    || { log "Error: could not write ${path}" >&2; SECRETS_BW_FAILED=1; continue; }
                log "Overwrote ${path}"
            fi
            ((overwritten++))
        else
            if $SECRETS_BW_DRY_RUN; then
                log "Would create ${path}"
            else
                printf '%s\n' "$notes" | pass insert --multiline "$path" > /dev/null \
                    || { log "Error: could not write ${path}" >&2; SECRETS_BW_FAILED=1; continue; }
                log "Created ${path}"
            fi
            ((created++))
        fi
    done < <(secrets_bw_mirror_index "$items")

    local verb="Restored"
    $SECRETS_BW_DRY_RUN && verb="Would restore"
    log "${verb}: ${created} created, ${overwritten} overwritten, ${differ} differ, ${unchanged} unchanged"
    return "$SECRETS_BW_FAILED"
}

secrets_mirror_options() {
    while (($#)); do
        case "$1" in
            --folder) [[ -n "${2:-}" ]] || secrets_die "--folder needs a name"; SECRETS_BW_FOLDER="$2"; shift ;;
            --dry-run) SECRETS_BW_DRY_RUN=true ;;
            --force) SECRETS_BW_FORCE=true ;;
            *) secrets_die "unknown option: $1" ;;
        esac
        shift
    done
}

secrets_main() {
    local command="${1:-}"
    shift 2> /dev/null
    case "$command" in
        init) secrets_init "$@" ;;
        unlock) secrets_unlock ;;
        status) secrets_status ;;
        push) set -o pipefail; secrets_mirror_options "$@"; secrets_bw_push ;;
        restore) set -o pipefail; secrets_mirror_options "$@"; secrets_bw_restore ;;
        "" | -h | --help | help) secrets_usage; [[ -n "$command" ]] ;;
        *) log "Error: invalid secrets command '${command}'. Must be one of: init, unlock, status, push, restore"; return 1 ;;
    esac
}
