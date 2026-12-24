#!/usr/bin/env bats

load 'test_helper'

FINGERPRINT="31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"

setup() {
    setup_mock_env
    make_mock_only_sudo
    make_mock_cmd "curl" 0
    make_mock_cmd "apt-get" 0
    make_mock_cmd "gpg" 0 "echo 'fpr:::::::::${GPG_FPR:-$FINGERPRINT}:'"
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    source "${SCRIPTS_DIR}/lib/install_via.sh"
}

teardown() {
    teardown_mock_env
}

@test "install_claude runs the native installer" {
    run install_claude
    [ "$status" -eq 0 ]
    assert_mock_called "curl" "https://claude.ai/install.sh"
}

@test "install_claude_desktop adds Anthropic's apt repo and installs claude-desktop" {
    run install_claude_desktop
    [ "$status" -eq 0 ]
    assert_mock_called "curl" "https://downloads.claude.ai/claude-desktop/key.asc"
    assert_mock_called "sudo" "tee /etc/apt/sources.list.d/claude-desktop.list"
    assert_mock_called "apt-get" "install.* claude-desktop"
}

@test "install_claude_desktop never uses the community claude-desktop-unofficial package" {
    run install_claude_desktop
    ! grep -q "unofficial\|claude-desktop-debian" "${MOCK_LOG}"
}

@test "install_claude_desktop refuses a signing key with the wrong fingerprint" {
    GPG_FPR="0000000000000000000000000000000000000000"
    make_mock_cmd "gpg" 0 "echo 'fpr:::::::::${GPG_FPR}:'"
    run install_claude_desktop
    [ "$status" -eq 1 ]
    assert_mock_called "sudo" "rm -f"
    ! grep -q "claude-desktop.list" "${MOCK_LOG}"
}

@test "install_claude_desktop fails when the key download fails" {
    make_mock_cmd "curl" 22
    run install_claude_desktop
    [ "$status" -eq 1 ]
    ! grep -q "claude-desktop.list" "${MOCK_LOG}"
}
