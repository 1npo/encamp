#!/usr/bin/env bats

load 'test_helper'

# These run a copy of the scripts with a made-up target, so that no real installer is involved
setup() {
    setup_mock_env
    make_mock_cmd "apt-get" 0
    cp -r "${SCRIPTS_DIR}" "${PROJECT_ROOT}/VERSION" "${TEST_TMPDIR}/"
    MAIN="${TEST_TMPDIR}/scripts/main.sh"
    mkdir -p "${HOME}/.local/state/encamp"
    echo "fake" > "${HOME}/.local/state/encamp/targets"
    write_target 'run_step install_foo "" one two; run_step install_bar ""'
}

teardown() {
    teardown_mock_env
}

# foo is out of date and has only install_foo. bar is out of date and has update_bar. baz is up to date.
write_target() {
    cat > "${TEST_TMPDIR}/scripts/targets/fake.sh" <<TARGET
source "\$(dirname "\${BASH_SOURCE[0]}")/../lib/utils.sh"
install_foo() { echo "install_foo: \$*" >> "${MOCK_LOG}"; }
outdated_foo() { printf 'foo\t1.0\t2.0\n'; echo "outdated_foo: \$*" >> "${MOCK_LOG}"; }
install_bar() { echo "install_bar:" >> "${MOCK_LOG}"; }
update_bar() { echo "update_bar:" >> "${MOCK_LOG}"; }
outdated_bar() { printf 'bar\t3.0\t4.0\n'; }
install_baz() { echo "install_baz:" >> "${MOCK_LOG}"; }
outdated_baz() { :; }
install_broken() { echo "install_broken:" >> "${MOCK_LOG}"; return 1; }
outdated_broken() { printf 'broken\t1\t2\n'; }
install_offline() { :; }
outdated_offline() { echo "no network" >&2; return 1; }
install_new() { :; }
packages() { $1; }
TARGET
}

@test "encamp updates lists updates and installs nothing" {
    run bash "$MAIN" updates
    [ "$status" -eq 0 ]
    [[ "$output" =~ foo\ +1\.0\ +2\.0 ]]
    [[ "$output" =~ bar\ +3\.0\ +4\.0 ]]
    assert_mock_called "outdated_foo" "one two"
    ! grep -q "^install_\|^update_" "${MOCK_LOG}"
}

@test "encamp updates never uses sudo" {
    make_noop_sudo
    run bash "$MAIN" updates
    assert_mock_not_called "sudo"
}

@test "encamp updates says when everything is up to date" {
    write_target 'run_step install_baz ""'
    run bash "$MAIN" updates
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Everything is up to date" ]]
}

@test "encamp updates apply uses update_<name>, or install_<name> with the step's arguments" {
    write_target 'run_step install_baz ""; run_step install_foo "" one two; run_step install_bar ""'
    run bash "$MAIN" updates apply <<< "y"
    [ "$status" -eq 0 ]
    assert_mock_called "install_foo" "one two"
    assert_mock_called "update_bar"
    assert_mock_not_called "install_bar"
    assert_mock_not_called "install_baz"
}

@test "encamp updates apply installs nothing when declined or stdin is closed" {
    run bash "$MAIN" updates apply <<< "n"
    run bash "$MAIN" updates apply < /dev/null
    ! grep -q "^install_\|^update_" "${MOCK_LOG}"
}

@test "encamp updates apply carries on after a failed update, then exits 1" {
    write_target 'run_step install_broken ""; run_step install_foo ""'
    run bash "$MAIN" updates apply <<< "y"
    [ "$status" -eq 1 ]
    [[ "$output" =~ "these updates failed: broken" ]]
    assert_mock_called "install_foo"
}

@test "encamp updates reports a failed check, and still lists the others" {
    write_target 'run_step install_offline ""; run_step install_foo ""'
    run bash "$MAIN" updates
    [ "$status" -eq 1 ]
    [[ "$output" =~ "offline: the check failed" ]]
    [[ "$output" =~ "no network" ]]
    [[ "$output" =~ foo\ +1\.0 ]]
}

@test "encamp updates reports an installer that has no update check" {
    write_target 'run_step install_new ""'
    run bash "$MAIN" updates
    [ "$status" -eq 1 ]
    [[ "$output" =~ "has no outdated_new function" ]]
}

@test "encamp updates lists apps that aren't installed separately" {
    write_target 'run_step install_foo not-a-real-command'
    run bash "$MAIN" updates
    [ "$status" -eq 0 ]
    [[ "$output" =~ "Not installed".*"foo" ]]
    assert_mock_not_called "outdated_foo"
}

@test "encamp updates needs an applied target" {
    rm "${HOME}/.local/state/encamp/targets"
    run bash "$MAIN" updates
    [ "$status" -eq 1 ]
    [[ "$output" =~ "no targets applied" ]]
}

@test "encamp updates rejects unknown arguments" {
    run bash "$MAIN" updates bogus
    [ "$status" -eq 1 ]
    run bash "$MAIN" updates apply bogus
    [ "$status" -eq 1 ]
}

@test "every installer that a target runs has an update check" {
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    source "${SCRIPTS_DIR}/lib/install_via.sh"
    local func missing=""
    for func in $(sed -n '/^packages()/,/^}/p' "${SCRIPTS_DIR}"/targets/*.sh | grep -oP '^\s*run_step \Kinstall_\w+' | sort -u); do
        declare -F "outdated_${func#install_}" >/dev/null || missing+=" ${func}"
    done
    [ -z "$missing" ] || fail "Add an outdated_<app> function for:${missing}"
}

@test "report_outdated compares versions, and fails when one is unknown" {
    source "${SCRIPTS_DIR}/lib/utils.sh"
    [ "$(report_outdated x 1.9 1.10)" = "$(printf 'x\t1.9\t1.10')" ]
    [ -z "$(report_outdated x 1.10 1.9)" ]
    [ -z "$(report_outdated x 1.10 1.10)" ]
    [ -n "$(report_outdated x 0.13.0-dev-2229+gabc 0.13.0)" ]
    run report_outdated x 1.0 ""
    [ "$status" -eq 1 ]
}

@test "outdated_via_apt lists only installed packages with a newer version" {
    source "${SCRIPTS_DIR}/lib/install_via.sh"
    make_mock_cmd "apt-cache" 0 'cat <<OUT
old:
  Installed: 1.0
  Candidate: 2.0
current:
  Installed: 1.0
  Candidate: 1.0
absent:
  Installed: (none)
  Candidate: 1.0
OUT'
    run outdated_via_apt old current absent
    [ "$status" -eq 0 ]
    [ "$output" = "$(printf 'old\t1.0\t2.0')" ]
}
