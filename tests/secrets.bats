#!/usr/bin/env bats

load 'test_helper'

MAIN="${SCRIPTS_DIR}/main.sh"

run_secrets() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" PASSWORD_STORE_DIR="${STORE}" \
        BW_STATE="${BW_STATE}" bash "${MAIN}" secrets "$@"
}

# Like run_secrets, with an unlocked Bitwarden session (for push and restore).
run_mirror() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" PASSWORD_STORE_DIR="${STORE}" \
        BW_STATE="${BW_STATE}" BW_SESSION="test-session" bash "${MAIN}" secrets "$@"
}

# gpg mock: one secret key KEYFPR with encryption subkey keygrip GRIP1.
make_mock_gpg() {
    make_mock_cmd "gpg" 0 '
case "$*" in
    *--decrypt*) cat > /dev/null; echo "encamp-unlock"; [[ -n "${MOCK_UNLOCK_FILE:-}" ]] && touch "${MOCK_UNLOCK_FILE}" ;;
    *--encrypt*) cat ;;
    *--list-secret-keys*|*--list-keys*)
        [[ -n "${MOCK_NO_KEYS:-}" ]] && exit 0
        echo "sec:u:4096:1:KEYID:1:::::::scESC:"
        echo "fpr:::::::::KEYFPR:"
        echo "ssb:u:4096:1:SUBID:1::::::e:"
        echo "fpr:::::::::SUBFPR:"
        echo "grp:::::::::GRIP1:"
        ;;
esac'
}

# gpg-connect-agent mock: GRIP1 is cached once MOCK_UNLOCK_FILE exists.
make_mock_agent() {
    make_mock_cmd "gpg-connect-agent" 0 '
if [[ "$1" == "keyinfo GRIP1" ]]; then
    cached="-"; [[ -f "${MOCK_UNLOCK_FILE}" ]] && cached="1"
    echo "S KEYINFO GRIP1 D - - ${cached} P - - -"
    echo "OK"
fi'
}

# A pass mock that keeps entries as plaintext in <store>/<path>.gpg.
make_mock_pass() {
    cat > "${MOCK_BIN}/pass" << 'MOCK_EOF'
#!/usr/bin/bash
echo "pass: $*" >> "${MOCK_LOG}"
store="${PASSWORD_STORE_DIR}"
case "$1" in
    show) cat "${store}/$2.gpg" ;;
    insert)
        shift
        force=false
        while [[ "$1" == --* ]]; do [[ "$1" == "--force" ]] && force=true; shift; done
        [[ -f "${store}/$1.gpg" ]] && ! $force && exit 1
        mkdir -p "$(dirname "${store}/$1.gpg")"
        cat > "${store}/$1.gpg"
        ;;
    init) ;;
    *) exit 2 ;;
esac
MOCK_EOF
    chmod +x "${MOCK_BIN}/pass"
}

# A bw mock backed by a JSON file: {status, folders: [...], items: [...]}.
make_mock_bw() {
    cat > "${MOCK_BIN}/bw" << 'MOCK_EOF'
#!/usr/bin/bash
echo "bw: $*" >> "${MOCK_LOG}"
state="${BW_STATE}"
save() { local tmp; tmp=$(mktemp); cat > "$tmp"; mv "$tmp" "$state"; }
next_id() { echo "$1$(jq '[.folders[], .items[]] | length' "$state")"; }
case "$1" in
    status) jq '{status}' "$state" ;;
    login) ;;
    unlock) exit 1 ;;
    sync) echo "Syncing complete." ;;
    encode) base64 -w0 ;;
    list)
        case "$2" in
            folders) jq '.folders' "$state" ;;
            items) jq --arg f "$4" '[.items[] | select(.folderId == $f)]' "$state" ;;
        esac
        ;;
    get) jq --arg id "$3" '.items[] | select(.id == $id)' "$state" ;;
    create)
        obj=$(base64 -d)
        id=$(next_id "$2")
        key=$([[ "$2" == folder ]] && echo folders || echo items)
        jq --argjson o "$obj" --arg id "$id" --arg k "$key" '.[$k] += [$o + {id: $id}]' "$state" | save
        jq -n --argjson o "$obj" --arg id "$id" '$o + {id: $id}'
        ;;
    edit)
        obj=$(base64 -d)
        jq --argjson o "$obj" --arg id "$3" '.items |= map(if .id == $id then $o + {id: $id} else . end)' "$state" | save
        ;;
    delete) jq --arg id "$3" '.items |= map(select(.id != $id))' "$state" | save ;;
    *) exit 2 ;;
esac
MOCK_EOF
    chmod +x "${MOCK_BIN}/bw"
}

add_entry() {
    mkdir -p "$(dirname "${STORE}/$1.gpg")"
    printf '%s\n' "$2" > "${STORE}/$1.gpg"
}

bw_items() {
    jq -r '.items[] | "\(.name)=\(.notes)"' "${BW_STATE}" | sort
}

setup() {
    setup_mock_env
    STORE="${TEST_TMPDIR}/store"
    export MOCK_UNLOCK_FILE="${TEST_TMPDIR}/unlocked"
    mkdir -p "${STORE}"
    echo "KEYFPR" > "${STORE}/.gpg-id"
    make_mock_gpg
    make_mock_agent
    make_mock_cmd "gpgconf" 0 'echo "max-cache-ttl:24:2:set maximum PIN cache lifetime:3:3:N:7200::34560000"'
    make_mock_cmd "tty" 0 'echo /dev/pts/9'
    BW_STATE="${TEST_TMPDIR}/bw.json"
    echo '{"status": "unlocked", "folders": [], "items": []}' > "${BW_STATE}"
    make_mock_pass
    make_mock_bw
}

teardown() {
    teardown_mock_env
}

# --- Arguments ---

@test "encamp secrets with no command prints usage and exits 1" {
    run_secrets
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Usage: encamp secrets" ]]
}

@test "encamp secrets help prints usage and exits 0" {
    run_secrets "help"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Usage: encamp secrets" ]]
}

@test "encamp secrets rejects an invalid command" {
    run_secrets "rotate"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "invalid secrets command" ]]
}

@test "encamp secrets init rejects an unknown option" {
    run_secrets "init" "--everything"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "unknown option" ]]
}

@test "encamp secrets does not record a target in the state file" {
    run_secrets "status"
    [ ! -f "${TEST_HOME}/.local/state/encamp/targets" ] || ! grep -q "secrets" "${TEST_HOME}/.local/state/encamp/targets"
}

# --- unlock ---

@test "encamp secrets unlock decrypts once so gpg-agent caches the passphrase" {
    run_secrets "unlock"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Unlocked: services can read the store for up to 400 days" ]]
    assert_mock_called "gpg" "--encrypt --recipient KEYFPR"
    assert_mock_called "gpg" "--decrypt"
    assert_mock_called "gpg-connect-agent" "updatestartuptty"
}

@test "encamp secrets unlock does nothing when already unlocked" {
    touch "${MOCK_UNLOCK_FILE}"
    run_secrets "unlock"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Already unlocked" ]]
    ! grep -q "^gpg:.*--decrypt" "${MOCK_LOG}"
}

@test "encamp secrets unlock fails when gpg-agent does not cache the passphrase" {
    export MOCK_UNLOCK_FILE="${TEST_TMPDIR}/never/created"
    run_secrets "unlock"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "did not cache the passphrase" ]]
}

@test "encamp secrets unlock fails when the store's key is not in the keyring" {
    export MOCK_NO_KEYS=1
    run_secrets "unlock"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "no secret key for KEYFPR" ]]
}

# --- init ---

@test "encamp secrets init creates the pass store when there is none" {
    rm "${STORE}/.gpg-id"
    run_secrets "init" "--no-bw"
    [ "$status" -eq 0 ]
    assert_mock_called "pass" "init KEYFPR"
    [[ "$output" =~ "GnuPG key: KEYFPR" ]]
}

@test "encamp secrets init keeps an existing store encrypted to the key" {
    run_secrets "init" "--no-bw"
    [ "$status" -eq 0 ]
    assert_mock_not_called "pass"
    [[ "$output" =~ "pass store: ${STORE}" ]]
}

@test "encamp secrets init fails when the store is encrypted to another key" {
    echo "OTHERKEY" > "${STORE}/.gpg-id"
    make_mock_cmd "gpg" 0 '
case "$*" in
    *--list-secret-keys*OTHERKEY*) ;;
    *--list-keys*OTHERKEY*) echo "pub:u:4096:1:X:1:::::::scESC:"; echo "fpr:::::::::OTHERFPR:" ;;
    *--list-secret-keys*) echo "sec:u:4096:1:KEYID:1:::::::scESC:"; echo "fpr:::::::::KEYFPR:" ;;
esac'
    run_secrets "init" "--key" "KEYFPR" "--no-bw"
    [ "$status" -eq 1 ]
    [[ "$output" =~ ".gpg-id does not list KEYFPR" ]]
}

@test "encamp secrets init unlocks the store" {
    run_secrets "init" "--no-bw"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Unlocked" ]]
}

@test "encamp secrets init warns when gpg-agent forgets the passphrase within a day" {
    make_mock_cmd "gpgconf" 0 'echo "max-cache-ttl:24:2:set maximum PIN cache lifetime:3:3:N:7200::7200"'
    run_secrets "init" "--no-bw"
    [[ "$output" =~ "forgets the passphrase within a day" ]]
}

@test "encamp secrets init logs in to Bitwarden when the CLI is logged out" {
    echo '{"status": "unauthenticated", "folders": [], "items": []}' > "${BW_STATE}"
    run_secrets "init"
    [ "$status" -eq 0 ]
    assert_mock_called "bw" "login"
}

# --- status ---

@test "encamp secrets status reports the key, lock state, store, and Bitwarden" {
    echo '{"status": "locked", "folders": [], "items": []}' > "${BW_STATE}"
    echo "x" > "${STORE}/a.gpg"
    run_secrets "status"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "GnuPG key: KEYFPR" ]]
    [[ "$output" =~ "Unlocked: no. Run: encamp secrets unlock" ]]
    [[ "$output" =~ "(1 entries)" ]]
    [[ "$output" =~ "Bitwarden CLI: locked" ]]
}

@test "encamp secrets status says when the store is unlocked" {
    touch "${MOCK_UNLOCK_FILE}"
    run_secrets "status"
    [[ "$output" =~ "Unlocked: yes (gpg-agent keeps it up to 400 days)" ]]
}

# --- push and restore: arguments ---

@test "encamp secrets says to log in when Bitwarden is unauthenticated" {
    echo '{"status": "unauthenticated", "folders": [], "items": []}' > "${BW_STATE}"
    run_mirror "push"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "bw login" ]]
}

# --- push ---

@test "encamp secrets push creates the mirror folder and one note per entry" {
    add_entry "plaid/client_id" "id-123"
    add_entry "plaid/secret" "secret-abc"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Created Bitwarden folder 'pass'" ]]
    [[ "$output" =~ "2 created, 0 updated, 0 deleted, 0 unchanged" ]]
    [ "$(jq -r '.folders[0].name' "${BW_STATE}")" = "pass" ]
    [ "$(bw_items)" = "$(printf 'plaid/client_id=id-123\nplaid/secret=secret-abc')" ]
}

@test "encamp secrets push records the entry path in a pass_path field" {
    add_entry "gcp/key.json" "{}"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [ "$(jq -r '.items[0].fields[] | select(.name == "pass_path") | .value' "${BW_STATE}")" = "gcp/key.json" ]
}

@test "encamp secrets push keeps multi-line entries exactly" {
    add_entry "gcp/key.json" "$(printf '{\n  "type": "service_account"\n}')"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [ "$(jq -r '.items[0].notes' "${BW_STATE}")" = "$(printf '{\n  "type": "service_account"\n}')" ]
}

@test "encamp secrets push a second time changes nothing" {
    add_entry "plaid/secret" "secret-abc"
    run_mirror "push"
    : > "${MOCK_LOG}"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "0 created, 0 updated, 0 deleted, 1 unchanged" ]]
    ! grep -qE "^bw: (create|edit|delete)" "${MOCK_LOG}"
}

@test "encamp secrets push updates a note whose entry changed" {
    add_entry "plaid/secret" "old-value"
    run_mirror "push"
    add_entry "plaid/secret" "new-value"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Updated plaid/secret" ]]
    [ "$(bw_items)" = "plaid/secret=new-value" ]
}

@test "encamp secrets push deletes notes whose entry is gone" {
    add_entry "plaid/secret" "secret-abc"
    add_entry "old/thing" "gone-soon"
    run_mirror "push"
    rm "${STORE}/old/thing.gpg"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Deleted old/thing" ]]
    [ "$(bw_items)" = "plaid/secret=secret-abc" ]
}

@test "encamp secrets push leaves items without a pass_path field alone" {
    jq '.folders = [{id: "f0", name: "pass"}] | .items = [{id: "i9", folderId: "f0", name: "hand-made", notes: "keep"}]' \
        "${BW_STATE}" > "${BW_STATE}.new" && mv "${BW_STATE}.new" "${BW_STATE}"
    run_mirror "push"
    [ "$status" -eq 0 ]
    [ "$(bw_items)" = "hand-made=keep" ]
}

@test "encamp secrets push never puts entry text on a command line" {
    add_entry "plaid/secret" "very-secret-value-42"
    run_mirror "push"
    add_entry "plaid/secret" "another-secret-value-43"
    run_mirror "push"
    [ "$status" -eq 0 ]
    ! grep -q "secret-value" "${MOCK_LOG}"
}

@test "encamp secrets push reports entries too large for a Bitwarden note and mirrors the rest" {
    add_entry "big/blob" "$(head -c 8000 /dev/zero | tr '\0' 'x')"
    add_entry "plaid/secret" "secret-abc"
    run_mirror "push"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "big/blob is 8000 characters" ]]
    [ "$(bw_items)" = "plaid/secret=secret-abc" ]
}

@test "encamp secrets push --dry-run changes nothing" {
    add_entry "plaid/secret" "secret-abc"
    run_mirror "push" "--dry-run"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Would create Bitwarden folder 'pass'" ]]
    [[ "$output" =~ "Would create plaid/secret" ]]
    run_mirror "push" "--dry-run"
    [ "$status" -eq 0 ]
    ! grep -qE "^bw: (create|edit|delete)" "${MOCK_LOG}"
    [ "$(jq '.items | length' "${BW_STATE}")" -eq 0 ]
}

@test "encamp secrets push --folder uses the named folder" {
    add_entry "plaid/secret" "secret-abc"
    run_mirror "push" "--folder" "machine-secrets"
    [ "$status" -eq 0 ]
    [ "$(jq -r '.folders[0].name' "${BW_STATE}")" = "machine-secrets" ]
}

# --- restore ---

@test "encamp secrets restore creates entries that are missing from the store" {
    add_entry "plaid/secret" "secret-abc"
    add_entry "gcp/key.json" "$(printf '{\n  "a": 1\n}')"
    run_mirror "push"
    rm -r "${STORE}/plaid" "${STORE}/gcp"
    run_mirror "restore"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "2 created, 0 overwritten, 0 differ, 0 unchanged" ]]
    [ "$(cat "${STORE}/plaid/secret.gpg")" = "secret-abc" ]
    [ "$(cat "${STORE}/gcp/key.json.gpg")" = "$(printf '{\n  "a": 1\n}')" ]
}

@test "encamp secrets restore leaves differing entries alone without --force" {
    add_entry "plaid/secret" "from-bitwarden"
    run_mirror "push"
    add_entry "plaid/secret" "local-edit"
    run_mirror "restore"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Differs from Bitwarden (use --force to overwrite): plaid/secret" ]]
    [ "$(cat "${STORE}/plaid/secret.gpg")" = "local-edit" ]
}

@test "encamp secrets restore --force overwrites differing entries" {
    add_entry "plaid/secret" "from-bitwarden"
    run_mirror "push"
    add_entry "plaid/secret" "local-edit"
    run_mirror "restore" "--force"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Overwrote plaid/secret" ]]
    [ "$(cat "${STORE}/plaid/secret.gpg")" = "from-bitwarden" ]
}

@test "encamp secrets restore counts identical entries as unchanged and writes nothing" {
    add_entry "plaid/secret" "same"
    run_mirror "push"
    : > "${MOCK_LOG}"
    run_mirror "restore"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "0 created, 0 overwritten, 0 differ, 1 unchanged" ]]
    ! grep -q "^pass: insert" "${MOCK_LOG}"
}

@test "encamp secrets restore never deletes store entries missing from Bitwarden" {
    add_entry "local/only" "stay"
    jq '.folders = [{id: "f0", name: "pass"}]' "${BW_STATE}" > "${BW_STATE}.new" && mv "${BW_STATE}.new" "${BW_STATE}"
    run_mirror "restore"
    [ "$status" -eq 0 ]
    [ -f "${STORE}/local/only.gpg" ]
}

@test "encamp secrets restore skips items whose path would leave the store" {
    jq '.folders = [{id: "f0", name: "pass"}] | .items = [{id: "i1", folderId: "f0", name: "x", notes: "evil",
        fields: [{name: "pass_path", value: "../escape", type: 0}]}]' \
        "${BW_STATE}" > "${BW_STATE}.new" && mv "${BW_STATE}.new" "${BW_STATE}"
    run_mirror "restore"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "unsafe path" ]]
    [ ! -e "${TEST_TMPDIR}/escape.gpg" ]
}

@test "encamp secrets restore --dry-run writes nothing" {
    add_entry "plaid/secret" "secret-abc"
    run_mirror "push"
    rm -r "${STORE}/plaid"
    run_mirror "restore" "--dry-run"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Would create plaid/secret" ]]
    [ ! -e "${STORE}/plaid/secret.gpg" ]
}

@test "encamp secrets restore fails when the pass store is not initialized" {
    rm "${STORE}/.gpg-id"
    run_mirror "restore"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "encamp secrets init" ]]
}

@test "encamp secrets restore fails when the mirror folder does not exist" {
    run_mirror "restore"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "folder 'pass' does not exist" ]]
}

@test "encamp secrets push rejects an unknown option" {
    run_mirror "push" "--everything"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "unknown option" ]]
}
