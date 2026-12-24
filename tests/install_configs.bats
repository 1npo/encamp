#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_noop_sudo
    make_mock_cmd "stow" 0
    make_mock_cmd "hostname" 0 'echo "testhost"'
    source "${SCRIPTS_DIR}/lib/install_configs.sh"
    # Override SHARE_DIR to use test temp dir
    SHARE_DIR="${TEST_TMPDIR}/share"
    mkdir -p "${SHARE_DIR}/configs/user"
}

teardown() {
    teardown_mock_env
}

# --- install_user_configs ---

@test "install_user_configs returns 0 with no packages" {
    run install_user_configs
    [ "$status" -eq 0 ]
    [[ "$output" =~ "No dotfile packages to stow" ]]
}

@test "install_user_configs calls stow for each package" {
    run install_user_configs git zsh
    [ "$status" -eq 0 ]
    local stow_calls
    stow_calls=$(grep -c "^stow:" "${MOCK_LOG}")
    [ "${stow_calls}" -eq 2 ]
}

@test "install_user_configs passes --dir pointing to configs/user" {
    run install_user_configs git
    [ "$status" -eq 0 ]
    assert_mock_called "stow" "configs/user"
}

@test "install_user_configs passes --target pointing to HOME" {
    run install_user_configs git
    [ "$status" -eq 0 ]
    assert_mock_called "stow" "${HOME}"
}

@test "install_user_configs passes --restow and package name" {
    run install_user_configs git
    [ "$status" -eq 0 ]
    assert_mock_called "stow" "--restow git"
}

# --- install_system_configs ---

@test "install_system_configs logs and skips when no host config dir exists" {
    run install_system_configs
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Error: no system configs found" ]]
}

@test "install_system_configs returns 0 when host config dir exists" {
    mkdir -p "${SHARE_DIR}/configs/system/testhost"
    run install_system_configs
    [ "$status" -eq 0 ]
}

@test "install_system_configs copies _base files when _base dir exists" {
    mkdir -p "${SHARE_DIR}/configs/system/_base/etc"
    echo "base config" > "${SHARE_DIR}/configs/system/_base/etc/base.conf"
    mkdir -p "${SHARE_DIR}/configs/system/testhost"
    run install_system_configs
    [ "$status" -eq 0 ]
    assert_mock_called "sudo" "cp"
}

@test "install_system_configs skips _base when _base dir is absent" {
    mkdir -p "${SHARE_DIR}/configs/system/testhost"
    run install_system_configs
    [ "$status" -eq 0 ]
    assert_mock_not_called "sudo"
}

@test "install_system_configs copies host-specific files" {
    mkdir -p "${SHARE_DIR}/configs/system/testhost/etc"
    echo "host config" > "${SHARE_DIR}/configs/system/testhost/etc/host.conf"
    run install_system_configs
    [ "$status" -eq 0 ]
    assert_mock_called "sudo" "cp"
}

# A host config that would change one existing file (hosts) and add one new file (new.conf)
setup_overwrite() {
    make_pass_through_sudo
    SYSTEM_ROOT="${TEST_TMPDIR}/root"
    mkdir -p "${SYSTEM_ROOT}/etc" "${SHARE_DIR}/configs/system/_base/etc" "${SHARE_DIR}/configs/system/testhost/etc"
    echo "machine" > "${SYSTEM_ROOT}/etc/hosts"
    echo "repo" > "${SHARE_DIR}/configs/system/_base/etc/hosts"
    echo "new" > "${SHARE_DIR}/configs/system/testhost/etc/new.conf"
}

@test "install_system_configs lists the files it would overwrite and copies on yes" {
    setup_overwrite
    run install_system_configs <<< "y"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "will be overwritten" ]]
    [[ "$output" =~ "${SYSTEM_ROOT}/etc/hosts" ]]
    [[ ! "$output" =~ "new.conf" ]]
    [ "$(cat "${SYSTEM_ROOT}/etc/hosts")" = "repo" ]
    [ -f "${SYSTEM_ROOT}/etc/new.conf" ]
}

@test "install_system_configs copies nothing when the user just presses Enter" {
    setup_overwrite
    run install_system_configs <<< ""
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Skipping system configs" ]]
    [ "$(cat "${SYSTEM_ROOT}/etc/hosts")" = "machine" ]
    [ ! -e "${SYSTEM_ROOT}/etc/new.conf" ]
}

@test "install_system_configs copies nothing without input" {
    setup_overwrite
    run install_system_configs < /dev/null
    [ "$status" -eq 0 ]
    [ "$(cat "${SYSTEM_ROOT}/etc/hosts")" = "machine" ]
}

@test "install_system_configs does not ask when existing files are identical" {
    setup_overwrite
    echo "repo" > "${SYSTEM_ROOT}/etc/hosts"
    run install_system_configs < /dev/null
    [ "$status" -eq 0 ]
    [[ ! "$output" =~ "overwritten" ]]
    [ -f "${SYSTEM_ROOT}/etc/new.conf" ]
}

@test "install_system_configs compares the host file, not the _base file it replaces" {
    setup_overwrite
    echo "machine" > "${SHARE_DIR}/configs/system/testhost/etc/hosts"
    run install_system_configs < /dev/null
    [ "$status" -eq 0 ]
    [[ ! "$output" =~ "overwritten" ]]
    [ "$(cat "${SYSTEM_ROOT}/etc/hosts")" = "machine" ]
}
