#!/usr/bin/env bats

load 'test_helper'

INSTALL="${PROJECT_ROOT}/install.sh"

setup() {
    setup_mock_env
    TEST_SHARE="${TEST_HOME}/.local/share/encamp"
    TEST_BIN="${TEST_HOME}/.local/bin"
    # Create stub scripts so install.sh can chmod them after symlinking
    mkdir -p "${TEST_SHARE}/scripts"
    touch "${TEST_SHARE}/scripts/main.sh"
    make_mock_cmd "git" 0
}

teardown() {
    teardown_mock_env
}

# --- repository cloning ---

@test "install.sh clones repo on fresh install" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "clone"
}

@test "install.sh logs done after successful install" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Done" ]]
}

# --- symlinks ---

@test "install.sh creates encamp symlink in BIN_DIR" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    [ -L "${TEST_BIN}/encamp" ]
}

@test "install.sh does not create an encamp-sync symlink and removes a stale one" {
    mkdir -p "${TEST_BIN}"
    ln -s "${TEST_SHARE}/scripts/sync.sh" "${TEST_BIN}/encamp-sync"
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    [ ! -e "${TEST_BIN}/encamp-sync" ] && [ ! -L "${TEST_BIN}/encamp-sync" ]
}

@test "install.sh encamp symlink points to main.sh" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    local target
    target="$(readlink "${TEST_BIN}/encamp")"
    [ "${target}" = "${TEST_SHARE}/scripts/main.sh" ]
}

