#!/usr/bin/env bats

load 'test_helper'

# The fake installer records where it was told to install and which HOME it got
setup() {
    setup_mock_env
    make_mock_cmd "curl" 0 'while (( $# )); do
    [[ "$1" == "-o" ]] && echo "echo \"installer: \$* HOME=\$HOME\" >> \"\$MOCK_LOG\"" > "$2"
    shift
done'
    source "${SCRIPTS_DIR}/lib/install_app.sh"
}

teardown() {
    teardown_mock_env
}

@test "install_antigravity runs Google's installer into BIN_DIR" {
    run install_antigravity
    [ "$status" -eq 0 ]
    assert_mock_called "curl" "https://antigravity.google/cli/install.sh"
    assert_mock_called "installer" "--dir ${BIN_DIR} "
}

@test "install_antigravity gives the installer a throwaway HOME and removes it" {
    run install_antigravity
    local used
    used=$(sed -n 's/^installer: .* HOME=//p' "${MOCK_LOG}")
    [ -n "$used" ] && [ "$used" != "$HOME" ]
    [ ! -e "$used" ]
}

@test "install_antigravity fails when the installer can't be downloaded" {
    make_mock_cmd "curl" 22
    run install_antigravity
    [ "$status" -ne 0 ]
    assert_mock_not_called "installer"
}

@test "outdated_antigravity compares agy's version with the release manifest" {
    make_mock_cmd "agy" 0 'echo "1.0.0"'
    make_mock_cmd "curl" 0 'echo "{\"version\": \"1.2.0\"}"'
    run outdated_antigravity
    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'antigravity\t1.0.0\t1.2.0')" ]
}
