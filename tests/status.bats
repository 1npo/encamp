#!/usr/bin/env bats

load 'test_helper'

MAIN="${SCRIPTS_DIR}/main.sh"

run_main() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${MAIN}" "$@"
}

setup() {
    setup_mock_env
}

teardown() {
    teardown_mock_env
}

@test "status prints the version and no startup banner" {
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "encamp v" ]]
    [[ ! "$output" =~ "Starting" ]]
}

@test "status reports no targets when none are applied" {
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "none applied" ]]
}

@test "status lists applied targets" {
    mkdir -p "${TEST_HOME}/.local/state/encamp"
    printf 'base\ndesktop\n' > "${TEST_HOME}/.local/state/encamp/targets"
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Targets:    base, desktop" ]]
}

@test "status reports a non-git checkout" {
    run_main status
    [[ "$output" =~ "not a git checkout" ]]
}

@test "status reports a dirty tree and upstream counts" {
    mkdir -p "${TEST_HOME}/.local/share/encamp/.git"
    make_mock_cmd "git" 0 'case "$*" in
  *rev-parse*) echo main ;;
  *status*) echo " M file.txt" ;;
  *rev-list*) echo "2	1" ;;
esac'
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Branch:     main" ]]
    [[ "$output" =~ "uncommitted changes" ]]
    [[ "$output" =~ "1 ahead, 2 behind" ]]
}

@test "status rejects arguments" {
    run_main status extra
    [ "$status" -eq 1 ]
}
