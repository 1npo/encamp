#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_mock_cmd "git" 0 'if [ "$1" = clone ]; then mkdir -p "${3}/.git"; fi'
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    FIGLET_FONTS_DIR="${TEST_HOME}/.local/share/figlet"
}

teardown() {
    teardown_mock_env
}

@test "install_figlet_fonts clones the repo into FIGLET_FONTS_DIR" {
    run install_figlet_fonts
    [ "$status" -eq 0 ]
    assert_mock_called "git" "clone ${FIGLET_FONTS_REPO_URL} ${FIGLET_FONTS_DIR}"
    [ -d "${FIGLET_FONTS_DIR}/.git" ]
}

@test "install_figlet_fonts pulls when the clone already exists" {
    mkdir -p "${FIGLET_FONTS_DIR}/.git"
    run install_figlet_fonts
    [ "$status" -eq 0 ]
    assert_mock_called "git" "pull --ff-only"
}

@test "install_figlet_fonts fails when the clone fails" {
    make_mock_cmd "git" 1
    run install_figlet_fonts
    [ "$status" -eq 1 ]
}
