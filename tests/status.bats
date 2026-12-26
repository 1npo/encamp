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
    [[ "$output" =~ "Targets      -> base, desktop" ]]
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
    [[ "$output" =~ "Branch       -> main" ]]
    [[ "$output" =~ "1 uncommitted change (encamp sync push)" ]]
    [[ "$output" =~ "1 ahead, 2 behind" ]]
}

@test "status counts uncommitted changes" {
    mkdir -p "${TEST_HOME}/.local/share/encamp/.git"
    make_mock_cmd "git" 0 'case "$*" in
  *rev-parse*) echo main ;;
  *status*) printf " M a.txt\n?? b.txt\n D c.txt\n" ;;
  *rev-list*) echo "0	0" ;;
esac'
    run_main status
    [[ "$output" =~ "3 uncommitted changes (encamp sync push)" ]]
}

# A git mock with an upstream. $1: "behind<TAB>ahead" counts, $2: exit code of git fetch
mock_git_upstream() {
    mkdir -p "${TEST_HOME}/.local/share/encamp/.git"
    make_mock_cmd "git" 0 "case \"\$3\" in
  rev-parse) echo main ;;
  rev-list) printf '%b\\n' '$1' ;;
  fetch) echo \"env: \${GIT_TERMINAL_PROMPT} \${GIT_SSH_COMMAND}\" >> \"\${MOCK_LOG}\"; exit ${2:-0} ;;
esac"
}

@test "status fetches before comparing, without prompting" {
    mock_git_upstream '0\t0'
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Upstream     -> 0 ahead, 0 behind"$'\n' ]]
    grep -A100 'fetch --quiet' "${MOCK_LOG}" | grep -q 'rev-list'
    grep -q '^env: 0 ssh -o BatchMode=yes -o ConnectTimeout=5$' "${MOCK_LOG}"
}

@test "status suggests sync pull when behind" {
    mock_git_upstream '1\t0'
    run_main status
    [[ "$output" =~ "0 ahead, 1 behind (run: encamp sync pull)" ]]
}

@test "status says when the branches have diverged" {
    mock_git_upstream '1\t2'
    run_main status
    [[ "$output" =~ "2 ahead, 1 behind (diverged" ]]
}

@test "status still reports local state when the fetch fails" {
    mock_git_upstream '0\t2' 128
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Branch       -> main" ]]
    [[ "$output" =~ "Working tree -> clean" ]]
    [[ "$output" =~ "2 ahead, 0 behind (fetch failed, may be out of date)" ]]
    [[ "$output" =~ "Targets      -> " ]]
    [[ "$output" =~ "Command      -> " ]]
}

@test "status does not fetch without an upstream" {
    mkdir -p "${TEST_HOME}/.local/share/encamp/.git"
    make_mock_cmd "git" 0 'case "$*" in *@\{upstream\}*) exit 128 ;; esac'
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Upstream     -> none" ]]
    ! grep -q 'fetch' "${MOCK_LOG}"
}

@test "status starts with the STATUS heading and Version and Command lines, without escape codes when piped" {
    run_main status
    [ "$status" -eq 0 ]
    [[ "$output" == "STATUS"$'\n'"Version      -> encamp v"*$'\n'"Command      -> "* ]]
    [[ "$output" != *$'\033'* ]]
}

@test "status underlines the heading on a terminal" {
    run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" script -qec "bash '${MAIN}' status" /dev/null
    [ "$status" -eq 0 ]
    [[ "$output" == *$'\033[4mSTATUS\033[0m'* ]]
}

@test "status rejects arguments" {
    run_main status extra
    [ "$status" -eq 1 ]
    [[ "$output" =~ "invalid command 'extra'" ]]
}

# A real repository where the installed clone would be
make_share_repo() {
    REPO="${TEST_HOME}/.local/share/encamp"
    git init -q "${REPO}"
    echo one > "${REPO}/tracked.txt"
    git -C "${REPO}" add tracked.txt
    git -C "${REPO}" -c user.name=t -c user.email=t@example.com commit -qm init
}

@test "status changes lists modified and untracked files" {
    make_share_repo
    echo two >> "${REPO}/tracked.txt"
    touch "${REPO}/new.txt"
    run_main status changes
    [ "$status" -eq 0 ]
    [ "$output" = " M tracked.txt"$'\n'"?? new.txt" ]
}

@test "status changes says when the tree is clean" {
    make_share_repo
    run_main status changes
    [ "$status" -eq 0 ]
    [ "$output" = "===> Nothing to commit, working tree clean" ]
}

@test "status changes fails outside a git checkout" {
    run_main status changes
    [ "$status" -eq 1 ]
    [[ "$output" =~ "not a git checkout" ]]
}

@test "status changes fails when git status fails" {
    mkdir -p "${TEST_HOME}/.local/share/encamp/.git"
    make_mock_cmd "git" 128
    run_main status changes
    [ "$status" -eq 1 ]
    [[ "$output" =~ "git status failed" ]]
}

@test "status changes takes no arguments" {
    run_main status changes extra
    [ "$status" -eq 1 ]
    [[ "$output" =~ "takes no arguments" ]]
}
