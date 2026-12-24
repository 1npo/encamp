#!/usr/bin/env bats

load 'test_helper'

# Fingerprint of the trixie archive key that install_nvidia_drivers pins first
GOOD_FPRS="04B54C3CDCA79751B16BC6B5225629DF75B188BD
5E04A1E3223A19A20706E20F9904613D4CCE68C6
41587F7DB8C774BCCF131416762F67A0B2C39DE4"

setup() {
    setup_mock_env
    make_mock_only_sudo
    make_mock_cmd "dpkg" 0
    make_mock_cmd "apt-get" 0
    make_mock_cmd "dkms" 0
    # Echo every pinned fingerprint, so each key file's check passes
    make_mock_cmd "gpg" 0 "printf 'fpr:::::::::%s:\n' ${GOOD_FPRS//$'\n'/ }"
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    source "${SCRIPTS_DIR}/lib/install_via.sh"
}

teardown() {
    teardown_mock_env
}

@test "install_nvidia_drivers installs the driver, headers and firmware" {
    run install_nvidia_drivers
    [ "$status" -eq 0 ]
    assert_mock_called "apt-get" "install.* linux-headers-amd64 nvidia-driver firmware-misc-nonfree"
}

@test "install_nvidia_drivers verifies the Debian keyring before touching apt sources" {
    run install_nvidia_drivers
    assert_mock_called "dpkg" "-V debian-archive-keyring"
    assert_mock_called "gpg" "--show-keys --with-colons /usr/share/keyrings/debian-archive-trixie-automatic.pgp"
    assert_mock_called "gpg" "--show-keys --with-colons /usr/share/keyrings/debian-archive-trixie-security-automatic.pgp"
    assert_mock_called "gpg" "--show-keys --with-colons /usr/share/keyrings/debian-archive-trixie-stable.pgp"
}

@test "install_nvidia_drivers enables contrib and non-free" {
    run install_nvidia_drivers
    assert_mock_called "sudo" "sed -i -E .*non-free"
}

@test "install_nvidia_drivers refuses a keyring with the wrong fingerprint" {
    make_mock_cmd "gpg" 0 "echo 'fpr:::::::::0000000000000000000000000000000000000000:'"
    run install_nvidia_drivers
    [ "$status" -eq 1 ]
    ! grep -q "apt-get: .*install" "${MOCK_LOG}"
    ! grep -q "sed -i" "${MOCK_LOG}"
}

@test "install_nvidia_drivers refuses a modified keyring package" {
    make_mock_cmd "dpkg" 1
    run install_nvidia_drivers
    [ "$status" -eq 1 ]
    ! grep -q "apt-get: .*install" "${MOCK_LOG}"
}

@test "install_nvidia_drivers stops when apt update fails" {
    make_mock_cmd "apt-get" 100
    run install_nvidia_drivers
    [ "$status" -eq 1 ]
}

@test "install_nvidia_drivers leaves /etc/modprobe.d to the system configs" {
    run install_nvidia_drivers
    ! grep -q "modprobe.d\|update-initramfs" "${MOCK_LOG}"
}
