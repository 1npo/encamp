#!/usr/bin/env bats

load 'test_helper'

SYNC="${SCRIPTS_DIR}/main.sh"

run_sync() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${SYNC}" sync "$@"
}

# Runs encamp sync with MOCK_GIT_DIRTY=1 to simulate a dirty working tree.
run_sync_dirty() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" MOCK_GIT_DIRTY=1 bash "${SYNC}" sync "$@"
}

setup() {
    setup_mock_env
    # Git mock: outputs dirty status when MOCK_GIT_DIRTY is set, clean otherwise.
    make_mock_cmd "git" 0 'if [[ "$*" == *"status"* ]] && [[ -n "${MOCK_GIT_DIRTY}" ]]; then echo "M  file.txt"; fi'
    make_mock_cmd "stow" 0
}

teardown() {
    teardown_mock_env
}

# --- Argument validation ---

@test "encamp sync exits 1 with no arguments" {
    run_sync
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Usage:" ]]
}

@test "encamp sync exits 1 with invalid command" {
    run_sync "deploy"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "invalid command" ]]
}

# --- remote ---

@test "encamp sync points origin at the github-1npo SSH alias before push and pull" {
    local command
    for command in push pull; do
        : > "${MOCK_LOG}"
        run_sync "${command}"
        [ "$status" -eq 0 ]
        assert_mock_called "git" "remote set-url origin github-1npo:1npo/encamp.git"
    done
}

# --- push ---

@test "encamp sync push logs Nothing to commit when working tree is clean" {
    run_sync "push"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Nothing to commit" ]]
}

@test "encamp sync push does not call git add when working tree is clean" {
    run_sync "push"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "status"
    ! grep -qE "^git:.*add" "${MOCK_LOG}"
}

@test "encamp sync push calls git add then commit then push when tree is dirty" {
    run_sync_dirty "push"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "add"
    assert_mock_called "git" "commit"
    assert_mock_called "git" "push"
}

@test "encamp sync push uses default commit message when none supplied" {
    run_sync_dirty "push"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "Update config-user"
}

@test "encamp sync push uses custom message when supplied" {
    run_sync_dirty "push" "my custom message"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "my custom message"
}

# --- pull ---

@test "encamp sync pull fetches and fast-forwards without --quiet" {
    run_sync "pull"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "fetch"
    assert_mock_called "git" "merge --ff-only @{upstream}"
}

@test "encamp sync pull warns when no targets file exists" {
    run_sync "pull"
    [ "$status" -eq 0 ]
    [[ "$output" =~ "no targets recorded" ]]
}

@test "encamp sync pull re-stows for each target in state file" {
    local state_dir="${TEST_HOME}/.local/state/encamp"
    mkdir -p "${state_dir}"
    echo "headless-workstation" > "${state_dir}/targets"
    run_sync "pull"
    [ "$status" -eq 0 ]
    assert_mock_called "stow"
}
