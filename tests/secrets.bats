#!/usr/bin/env bats

load 'test_helper'

MAIN="${SCRIPTS_DIR}/main.sh"

run_secrets() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" PASSWORD_STORE_DIR="${STORE}" \
        bash "${MAIN}" secrets "$@"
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
    make_mock_cmd "pass" 0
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
    run_secrets "init"
    [ "$status" -eq 0 ]
    assert_mock_called "pass" "init KEYFPR"
    [[ "$output" =~ "GnuPG key: KEYFPR" ]]
}

@test "encamp secrets init keeps an existing store encrypted to the key" {
    run_secrets "init"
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
    run_secrets "init" "--key" "KEYFPR"
    [ "$status" -eq 1 ]
    [[ "$output" =~ ".gpg-id does not list KEYFPR" ]]
}

@test "encamp secrets init unlocks the store" {
    run_secrets "init"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Unlocked" ]]
}

@test "encamp secrets init warns when gpg-agent forgets the passphrase within a day" {
    make_mock_cmd "gpgconf" 0 'echo "max-cache-ttl:24:2:set maximum PIN cache lifetime:3:3:N:7200::7200"'
    run_secrets "init"
    [[ "$output" =~ "forgets the passphrase within a day" ]]
}

# --- status ---

@test "encamp secrets status reports the key, lock state, and store" {
    echo "x" > "${STORE}/a.gpg"
    run_secrets "status"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "GnuPG key: KEYFPR" ]]
    [[ "$output" =~ "Unlocked: no. Run: encamp secrets unlock" ]]
    [[ "$output" =~ "(1 entries)" ]]
}

@test "encamp secrets status says when the store is unlocked" {
    touch "${MOCK_UNLOCK_FILE}"
    run_secrets "status"
    [[ "$output" =~ "Unlocked: yes (gpg-agent keeps it up to 400 days)" ]]
}
