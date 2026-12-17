#!/usr/bin/env bats

load 'test_helper'

SYNC="${SCRIPTS_DIR}/main.sh"

run_sync() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${SYNC}" sync "$@"
}

# Runs encamp sync push with the given answers on stdin.
# $1: answers, $2: 1 for a dirty tree (or empty), $3: number of unpushed commits
run_push() {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" MOCK_GIT_DIRTY="$2" MOCK_GIT_AHEAD="$3" \
        bash "${SYNC}" sync push "${@:4}" <<< "$1"
}

setup() {
    setup_mock_env
    # Git mock: outputs dirty status when MOCK_GIT_DIRTY is set, clean otherwise.
    # rev-list reports MOCK_GIT_AHEAD unpushed commits (default 0).
    # The git subcommand named in MOCK_GIT_FAIL exits 1.
    make_mock_cmd "git" 0 'if [[ "$3" == "status" ]] && [[ -n "${MOCK_GIT_DIRTY}" ]]; then echo "M  file.txt"; fi
if [[ "$3" == "rev-list" ]]; then echo "${MOCK_GIT_AHEAD:-0}"; fi
if [[ -n "${MOCK_GIT_FAIL}" && "$3" == "${MOCK_GIT_FAIL}" ]]; then exit 1; fi'
    make_mock_cmd "stow" 0
    make_mock_cmd "hostname" 0 'echo "testhost"'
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

@test "encamp sync push commits then pushes when both are confirmed with Enter" {
    run_push $'\n' 1 1
    [ "$status" -eq 0 ]
    assert_mock_called "git" "add -A"
    assert_mock_called "git" "commit"
    assert_mock_called "git" "push$"
}

@test "encamp sync push accepts y and yes" {
    run_push $'y\nyes' 1 1
    [ "$status" -eq 0 ]
    assert_mock_called "git" "commit"
    assert_mock_called "git" "push$"
}

@test "encamp sync push pushes unpushed commits when the tree is clean" {
    run_push "" "" 2
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Nothing to commit" ]]
    ! grep -qE "^git:.*(add|commit)" "${MOCK_LOG}"
    assert_mock_called "git" "push$"
}

@test "encamp sync push does not push when there are no unpushed commits" {
    run_push "" "" 0
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Nothing to push" ]]
    ! grep -qE "^git:.*push$" "${MOCK_LOG}"
}

@test "encamp sync push skips the commit when declined but still offers to push" {
    run_push $'n\ny' 1 1
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Skipping commit" ]]
    ! grep -qE "^git:.*(add|commit)" "${MOCK_LOG}"
    assert_mock_called "git" "push$"
}

@test "encamp sync push does not push when declined" {
    run_push $'y\nn' 1 1
    [ "$status" -eq 0 ]
    assert_mock_called "git" "commit"
    [[ "$output" =~ "Skipping push" ]]
    ! grep -qE "^git:.*push$" "${MOCK_LOG}"
}

@test "encamp sync push does nothing when stdin is closed" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" MOCK_GIT_DIRTY=1 MOCK_GIT_AHEAD=1 \
        bash "${SYNC}" sync push < /dev/null
    [ "$status" -eq 0 ]
    ! grep -qE "^git:.*( add| commit| push$)" "${MOCK_LOG}"
}

@test "encamp sync push stops when the commit fails" {
    MOCK_GIT_FAIL=commit run_push $'\n' 1 1
    [ "$status" -eq 1 ]
    ! grep -qE "^git:.*push$" "${MOCK_LOG}"
}

@test "encamp sync push exits 1 when git push fails" {
    MOCK_GIT_FAIL=push run_push "" "" 1
    [ "$status" -eq 1 ]
}

@test "encamp sync push uses default commit message when none supplied" {
    run_push $'\n' 1 1
    [ "$status" -eq 0 ]
    assert_mock_called "git" "commit -m Update config-user .* \(testhost\)$"
}

@test "encamp sync push uses custom message when supplied" {
    run_push $'\n' 1 1 "my custom message"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "commit -m my custom message \(testhost\)$"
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
