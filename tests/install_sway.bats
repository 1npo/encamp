#!/usr/bin/env bats

load 'test_helper'

SWAY_FPR="34FF9526CFEF0E97A340E2E40FDE7BE0E88F5E48"

setup() {
    setup_mock_env
    make_mock_only_sudo
    make_mock_cmd "apt-get" 0
    make_mock_cmd "tar" 0
    make_mock_cmd "dpkg-query" 0 'echo "installed 1.10.1-2"'
    # Release redirects, and sway's meson.build
    make_mock_cmd "curl" 0 'case "$*" in
        *releases/latest*) printf "https://github.com/swaywm/sway/releases/tag/1.12" ;;
        *meson.build*) printf "project(\nwlroots_version = ['\''>=0.20.0'\'', '\''<0.21.0'\'']\n" ;;
    esac'
    make_mock_cmd "git" 0 'printf "abc\trefs/tags/%s\n" 0.19.3 0.20.0-rc5 0.20.9 0.20.10 0.21.0'
    make_mock_cmd "gpg" 0 "[[ \"\$*\" == *--verify* ]] && echo '[GNUPG:] VALIDSIG ${SWAY_FPR} 2026-05-25 1 0 4 0 1 10 00 ${SWAY_FPR}'"
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    source "${SCRIPTS_DIR}/lib/install_via.sh"
}

teardown() {
    teardown_mock_env
}

@test "latest_sway_package_version pairs sway with the newest wlroots it supports" {
    run latest_sway_package_version
    [ "$status" -eq 0 ]
    [ "$output" = "1.12+wlroots0.20.10" ]
}

@test "outdated_sway reports an older sway, and an older wlroots built into the same sway" {
    run outdated_sway
    [ "$output" = "$(printf 'sway\t1.10.1-2\t1.12+wlroots0.20.10')" ]
    make_mock_cmd "dpkg-query" 0 'echo "installed 1.12+wlroots0.20.9"'
    run outdated_sway
    [ "$output" = "$(printf 'sway\t1.12+wlroots0.20.9\t1.12+wlroots0.20.10')" ]
}

@test "outdated_sway fails when the latest version can't be found" {
    make_mock_cmd "curl" 22
    run outdated_sway
    [ "$status" -ne 0 ]
}

@test "install_sway does nothing when the latest version is installed" {
    make_mock_cmd "dpkg-query" 0 'echo "installed 1.12+wlroots0.20.10"'
    run install_sway
    [ "$status" -eq 0 ]
    [[ "$output" =~ "already the latest" ]]
    assert_mock_not_called "sudo"
}

@test "install_sway refuses a release signed by another key" {
    make_mock_cmd "gpg" 0 "[[ \"\$*\" == *--verify* ]] && echo '[GNUPG:] VALIDSIG 0000 2026-05-25 1 0 4 0 1 10 00 0000'"
    run install_sway
    [ "$status" -eq 1 ]
    [[ "$output" =~ "not signed by the sway release key" ]]
    assert_mock_not_called "tar"
    assert_mock_not_called "sudo"
}
