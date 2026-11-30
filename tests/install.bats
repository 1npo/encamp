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
    touch "${TEST_SHARE}/scripts/sync.sh"
    make_mock_cmd "git" 0
}

teardown() {
    teardown_mock_env
}

# --- prerequisites ---

@test "install.sh installs git when it is not in PATH" {
    # Only mocks and the few coreutils install.sh needs are in PATH, so nothing real can be installed
    local tool
    for tool in mkdir ln chmod; do
        ln -s "$(command -v "${tool}")" "${MOCK_BIN}/${tool}"
    done
    rm -f "${MOCK_BIN}/git"
    make_mock_cmd "curl" 0
    make_mock_cmd "su" 0
    make_noop_sudo
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}" /bin/bash "${INSTALL}"
    [[ "$output" =~ "Required command not found: git" ]]
    assert_mock_called "sudo" "apt install -y git"
}

# --- repository cloning ---

@test "install.sh clones repo on fresh install" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "clone"
}

@test "install.sh pulls instead of cloning when repo already exists" {
    mkdir -p "${TEST_SHARE}/.git"
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "already exists" ]]
    assert_mock_called "git" "pull origin main"
    run grep -E "^git:.*clone" "${MOCK_LOG}"
    [ "$status" -eq 1 ]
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

@test "install.sh creates encamp-sync symlink in BIN_DIR" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    [ -L "${TEST_BIN}/encamp-sync" ]
}

@test "install.sh encamp symlink points to main.sh" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    local target
    target="$(readlink "${TEST_BIN}/encamp")"
    [ "${target}" = "${TEST_SHARE}/scripts/main.sh" ]
}

@test "install.sh encamp-sync symlink points to sync.sh" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${INSTALL}"
    [ "$status" -eq 0 ]
    local target
    target="$(readlink "${TEST_BIN}/encamp-sync")"
    [ "${target}" = "${TEST_SHARE}/scripts/sync.sh" ]
}
