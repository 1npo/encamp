#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_mock_cmd "git" 0 'if [ "$1" = clone ]; then mkdir -p "${3}/.git"; fi'
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    GISTS_DIR="${TEST_HOME}/.local/bin/gists"
}

teardown() {
    teardown_mock_env
}

@test "install_gists clones the repo into GISTS_DIR" {
    run install_gists
    [ "$status" -eq 0 ]
    assert_mock_called "git" "clone ${GISTS_REPO_URL} ${GISTS_DIR}"
    [ -d "${GISTS_DIR}/.git" ]
}

@test "install_gists pulls when the clone already exists" {
    mkdir -p "${GISTS_DIR}/.git"
    run install_gists
    [ "$status" -eq 0 ]
    assert_mock_called "git" "pull --ff-only"
}

@test "install_gists fails when the clone fails" {
    make_mock_cmd "git" 1
    run install_gists
    [ "$status" -eq 1 ]
}
