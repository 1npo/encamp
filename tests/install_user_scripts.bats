#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_mock_cmd "git" 0 'if [ "$1" = clone ]; then mkdir -p "${3}/.git"; fi'
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    USER_SCRIPTS_DIR="${TEST_HOME}/.local/bin/scripts"
}

teardown() {
    teardown_mock_env
}

@test "install_user_scripts clones the repo into USER_SCRIPTS_DIR" {
    run install_user_scripts
    [ "$status" -eq 0 ]
    assert_mock_called "git" "clone ${USER_SCRIPTS_REPO_URL} ${USER_SCRIPTS_DIR}"
    [ -d "${USER_SCRIPTS_DIR}/.git" ]
}

@test "install_user_scripts pulls when the clone already exists" {
    mkdir -p "${USER_SCRIPTS_DIR}/.git"
    run install_user_scripts
    [ "$status" -eq 0 ]
    assert_mock_called "git" "pull --ff-only"
}

@test "install_user_scripts fails when the clone fails" {
    make_mock_cmd "git" 1
    run install_user_scripts
    [ "$status" -eq 1 ]
}
