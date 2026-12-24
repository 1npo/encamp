#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_pass_through_sudo
    make_mock_cmd "systemctl" 0
    make_mock_cmd "hostname" 0 'echo "testhost"'
    source "${SCRIPTS_DIR}/lib/install_services.sh"
    SHARE_DIR="${TEST_TMPDIR}/share"
    mkdir -p "${TEST_HOME}/.config/systemd/user"
}

teardown() {
    teardown_mock_env
}

# --- install_user_services ---

@test "install_user_services returns 0 with no services" {
    run install_user_services
    [ "$status" -eq 0 ]
    [[ "$output" =~ "No user services to enable" ]]
}

@test "install_user_services returns 1 when service file is missing" {
    run install_user_services missing.service
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Error: service definition not found" ]]
}

@test "install_user_services returns 1 if any service in list is missing" {
    touch "${TEST_HOME}/.config/systemd/user/foo.service"
    run install_user_services foo.service bar.service
    [ "$status" -eq 1 ]
    [[ "$output" =~ "Error: service definition not found" ]]
}

# A systemctl where only the named units are already enabled or running.
mock_unit_states() {
    local enabled="$1" active="$2"
    make_mock_cmd "systemctl" 0 "
        case \"\$2\" in
            is-enabled) [[ ' ${enabled} ' == *\" \${!#} \"* ]] || exit 1 ;;
            is-active) [[ ' ${active} ' == *\" \${!#} \"* ]] || exit 1 ;;
        esac"
    make_mock_cmd "whiptail" 0
    make_mock_cmd "loginctl" 0 'echo "Linger=yes"'
    local unit
    for unit in "${@:3}"; do
        touch "${TEST_HOME}/.config/systemd/user/${unit}"
    done
}

@test "install_user_services enables and offers to start a new service" {
    mock_unit_states "" "" foo.service
    run install_user_services foo.service
    [ "$status" -eq 0 ]
    grep -q "systemctl: --user enable foo.service" "${MOCK_LOG}"
    grep -q "whiptail: .*foo.service" "${MOCK_LOG}"
    grep -q "systemctl: --user start foo.service" "${MOCK_LOG}"
}

@test "install_user_services leaves an enabled, running service alone" {
    mock_unit_states "foo.service" "foo.service" foo.service
    run install_user_services foo.service
    [ "$status" -eq 0 ]
    run grep -qE "systemctl: --user (enable|start) foo.service" "${MOCK_LOG}"
    [ "$status" -eq 1 ]
    run grep -q "whiptail" "${MOCK_LOG}"
    [ "$status" -eq 1 ]
}

@test "install_user_services offers to start an enabled service that is stopped" {
    mock_unit_states "foo.service" "" foo.service
    run install_user_services foo.service
    [ "$status" -eq 0 ]
    run grep -q "systemctl: --user enable foo.service" "${MOCK_LOG}"
    [ "$status" -eq 1 ]
    grep -q "systemctl: --user start foo.service" "${MOCK_LOG}"
}

@test "install_user_services does not offer to start a service that has a timer" {
    mock_unit_states "job.service" "" job.service job.timer
    run install_user_services job.service job.timer
    [ "$status" -eq 0 ]
    run grep -q "systemctl: --user start job.service" "${MOCK_LOG}"
    [ "$status" -eq 1 ]
    grep -q "systemctl: --user start job.timer" "${MOCK_LOG}"
}

# --- install_system_services ---

@test "install_system_services returns 0 when no service dir exists" {
    run install_system_services
    [ "$status" -eq 0 ]
    [[ "$output" =~ "No system services" ]]
}

@test "install_system_services returns 0 when service dir is empty" {
    local svc_dir="${SHARE_DIR}/configs/system/testhost/etc/systemd/system"
    mkdir -p "${svc_dir}"
    run install_system_services
    [ "$status" -eq 0 ]
    [[ "$output" =~ "No system services" ]]
}

@test "install_system_services calls systemctl when service files exist" {
    local svc_dir="${SHARE_DIR}/configs/system/testhost/etc/systemd/system"
    mkdir -p "${svc_dir}"
    echo "[Unit]" > "${svc_dir}/test.service"
    run install_system_services
    [ "$status" -eq 0 ]
    assert_mock_called "systemctl"
}

@test "install_system_services finds services at configs/system not encamp/configs/system" {
    local correct_svc_dir="${SHARE_DIR}/configs/system/testhost/etc/systemd/system"
    mkdir -p "${correct_svc_dir}"
    echo "[Unit]" > "${correct_svc_dir}/test.service"
    run install_system_services
    [ "$status" -eq 0 ]
    assert_mock_called "systemctl"
}
