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

# --- Argument validation ---

@test "main.sh exits 1 with no arguments" {
    run_main
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Usage:" ]]
}

@test "main.sh exits 1 with unknown command" {
    run_main "not_a_real_command"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "unknown command" ]]
}

@test "main.sh apply exits 1 with invalid target" {
    run_main "apply" "not_a_real_target"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "invalid target" ]]
}

@test "main.sh apply exits 1 with no target" {
    run_main "apply"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "needs a target" ]]
}

@test "main.sh help prints usage and exits 0" {
    for arg in help -h --help; do
        run_main "$arg"
        [ "$status" -eq 0 ]
        [[ "$output" =~ "Usage:" ]]
        [[ "$output" =~ "encamp guides" ]]
        [[ "$output" =~ "encamp-sync" ]]
    done
}

@test "main.sh unknown command error lists commands and points to help" {
    run_main "guide"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "apply, sync, status, guides, secrets, help" ]]
    [[ "$output" =~ "encamp help" ]]
}

@test "main.sh --version prints the version without the banner" {
    run_main "--version"
    [ "$status" -eq 0 ]
    [[ "$output" =~ ^"encamp v" ]]
    [[ ! "$output" =~ "Starting" ]]
}

@test "main.sh exits 1 with invalid module" {
    run_main "apply" "base" "not_a_real_module"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "invalid module" ]]
}

# --- apply / legacy form ---

@test "main.sh legacy '<target> <module>' form still works and warns" {
    make_mock_cmd "stow" 0
    run_main "base" "config-user"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "deprecated" ]]
    [[ "$output" =~ "encamp apply base" ]]
}

@test "main.sh apply does not print the deprecation note" {
    make_mock_cmd "stow" 0
    run_main "apply" "base" "config-user"
    [ "$status" -eq 0 ]
    [[ ! "$output" =~ "deprecated" ]]
}

@test "main.sh sync dispatches to sync and prints no banner" {
    run_main "sync"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Usage: encamp sync" ]]
    [[ ! "$output" =~ "Starting" ]]
}

# --- State file ---

@test "main.sh records target in state file on successful run" {
    make_mock_cmd "stow" 0
    run_main "apply" "base" "config-user"
    [ "$status" -eq 0 ]
    local state_file="${TEST_HOME}/.local/state/encamp/targets"
    [ -f "${state_file}" ]
    grep -q "^base$" "${state_file}"
}

@test "main.sh does not duplicate target in state file on repeated runs" {
    make_mock_cmd "stow" 0
    run_main "apply" "base" "config-user"
    run_main "apply" "base" "config-user"
    local state_file="${TEST_HOME}/.local/state/encamp/targets"
    local count
    count=$(grep -c "^base$" "${state_file}")
    [ "${count}" -eq 1 ]
}

@test "main.sh records each distinct target separately" {
    make_mock_cmd "stow" 0
    make_mock_cmd "hostname" 0 'echo "testhost"'
    run_main "apply" "base" "config-user"
    run_main "apply" "headless-workstation" "config-user"
    local state_file="${TEST_HOME}/.local/state/encamp/targets"
    grep -q "^base$" "${state_file}"
    grep -q "^headless-workstation$" "${state_file}"
}
