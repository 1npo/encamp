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

@test "guides list prints every guide in docs/guides" {
    run_main guides list
    [ "$status" -eq 0 ]
    [[ "$output" =~ "secrets" ]]
    [[ "$output" =~ "ssh-agent" ]]
    [[ ! "$output" =~ ".md" ]]
}

@test "guides does not print the startup banner" {
    run_main guides list
    [[ ! "$output" =~ "Starting encamp" ]]
}

@test "guides <name> renders the guide with glow" {
    make_mock_cmd glow 0
    run_main guides secrets
    [ "$status" -eq 0 ]
    grep -q "glow: -p -s dark .*secrets.md" "${MOCK_LOG}"
}

@test "guides <name> exits 1 for an unknown guide" {
    run_main guides not-a-guide
    [ "$status" -eq 1 ]
    [[ "$output" =~ "no such guide" ]]
}

@test "guides browse exits 1 when fzf and glow are missing" {
    local clean="${TEST_TMPDIR}/clean"
    mkdir -p "${clean}"
    local cmd
    for cmd in dirname realpath basename sed grep cat; do
        ln -s "$(command -v "$cmd")" "${clean}/${cmd}"
    done
    run env HOME="${TEST_HOME}" PATH="${clean}" /usr/bin/bash "${MAIN}" guides
    [ "$status" -eq 1 ]
    [[ "$output" =~ "needs fzf and glow" ]]
}

@test "guides browse opens the selected guide" {
    make_mock_cmd glow 0
    make_mock_cmd fzf 0 'echo ssh-agent'
    run_main guides
    [ "$status" -eq 0 ]
    grep -q "glow: -p -s dark .*ssh-agent.md" "${MOCK_LOG}"
}
