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
if [[ "$*" == *"HEAD..@{upstream}"* ]]; then echo "${MOCK_GIT_BEHIND:-0}"
elif [[ "$3" == "rev-list" ]]; then echo "${MOCK_GIT_AHEAD:-0}"; fi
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
    assert_mock_called "git" "commit -m Update config-user from testhost [0-9]"
}

@test "encamp sync push uses custom message when supplied" {
    run_push $'\n' 1 1 "my custom message"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "commit -m my custom message$"
}

# --- pull ---

@test "encamp sync pull fetches and rebases without --quiet" {
    run_sync "pull"
    [ "$status" -eq 0 ]
    assert_mock_called "git" "fetch"
    assert_mock_called "git" "rebase --rebase-merges @{upstream}"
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

# --- diverged branches, with real git repositories ---

# A clone in SHARE_DIR with one unpushed commit, and a remote that has gained a commit from another machine.
# $1: the file the other machine changed (default: other.conf). Use local.conf to make the two commits conflict.
setup_diverged() {
    rm "${MOCK_BIN}/git"
    export GIT_CONFIG_GLOBAL="${TEST_TMPDIR}/gitconfig" GIT_CONFIG_NOSYSTEM=1
    REMOTE="${TEST_TMPDIR}/remote.git"
    REPO="${TEST_HOME}/.local/share/encamp"
    OTHER="${TEST_TMPDIR}/other"
    git config --global user.name test
    git config --global user.email test@example.com
    git config --global init.defaultBranch main
    # sync points origin at the SSH alias, so send that to the local remote
    git config --global "url.${REMOTE}.insteadOf" "github-1npo:1npo/encamp.git"

    git init -q --bare "${REMOTE}"
    git clone -q "${REMOTE}" "${OTHER}"
    printf 'base\n' | tee "${OTHER}/local.conf" "${OTHER}/other.conf" "${OTHER}/dirty.conf" > /dev/null
    git -C "${OTHER}" add -A
    git -C "${OTHER}" commit -qm base
    git -C "${OTHER}" push -q origin main
    mkdir -p "$(dirname "${REPO}")"
    git clone -q "${REMOTE}" "${REPO}"

    echo "theirs" > "${OTHER}/${1:-other.conf}"
    git -C "${OTHER}" commit -qam theirs
    git -C "${OTHER}" push -q origin main
    echo "ours" > "${REPO}/local.conf"
    git -C "${REPO}" commit -qam ours
}

@test "encamp sync pull rebases unpushed commits when the branches have diverged" {
    setup_diverged
    run_sync pull
    [ "$status" -eq 0 ]
    [ "$(cat "${REPO}/local.conf")" = "ours" ]
    [ "$(cat "${REPO}/other.conf")" = "theirs" ]
    [ "$(git -C "${REPO}" log --format=%s | paste -sd,)" = "ours,theirs,base" ]
}

@test "encamp sync pull keeps uncommitted edits when the branches have diverged" {
    setup_diverged
    echo "edited" > "${REPO}/dirty.conf"
    run_sync pull
    [ "$status" -eq 0 ]
    [ "$(cat "${REPO}/dirty.conf")" = "edited" ]
    [ -z "$(git -C "${REPO}" stash list)" ]
}

@test "encamp sync pull keeps unpushed merge commits" {
    setup_diverged
    git -C "${REPO}" switch -qc feat/x
    echo "x" > "${REPO}/x.conf"
    git -C "${REPO}" add -A
    git -C "${REPO}" commit -qm x
    git -C "${REPO}" switch -q main
    git -C "${REPO}" merge -q --no-ff -m "Merge feat/x" feat/x
    run_sync pull
    [ "$status" -eq 0 ]
    [ "$(git -C "${REPO}" log --merges --format=%s)" = "Merge feat/x" ]
}

@test "encamp sync push pulls in new remote commits, pushes, then re-stows" {
    setup_diverged
    mkdir -p "${TEST_HOME}/.local/state/encamp"
    echo "headless-workstation" > "${TEST_HOME}/.local/state/encamp/targets"
    run_push "y" "" ""
    [ "$status" -eq 0 ]
    [ "$(git -C "${REMOTE}" log --format=%s main | paste -sd,)" = "ours,theirs,base" ]
    assert_mock_called "stow"
}

@test "encamp sync changes nothing when unpushed commits conflict with upstream" {
    setup_diverged local.conf
    echo "edited" > "${REPO}/dirty.conf"
    local command before
    before=$(git -C "${REPO}" rev-parse HEAD)
    for command in pull push; do
        # push: decline the commit, accept the push
        run env HOME="${TEST_HOME}" PATH="${MOCK_BIN}:${PATH}" bash "${SYNC}" sync "${command}" <<< $'n\ny'
        [ "$status" -eq 1 ]
        [[ "$output" =~ "Conflicting files:"$'\n'"===> local.conf" ]]
        [ "$(git -C "${REPO}" rev-parse HEAD)" = "${before}" ]
        [ "$(git -C "${REPO}" symbolic-ref --short HEAD)" = "main" ]
        [ "$(cat "${REPO}/local.conf")" = "ours" ]
        [ "$(cat "${REPO}/dirty.conf")" = "edited" ]
        [ -z "$(git -C "${REPO}" stash list)" ]
        [ "$(git -C "${REMOTE}" log -1 --format=%s main)" = "theirs" ]
    done
}
