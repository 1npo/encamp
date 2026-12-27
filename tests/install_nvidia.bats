#!/usr/bin/env bats

load 'test_helper'

# Fingerprint of the trixie archive key that install_nvidia_drivers pins first
GOOD_FPRS="04B54C3CDCA79751B16BC6B5225629DF75B188BD
5E04A1E3223A19A20706E20F9904613D4CCE68C6
41587F7DB8C774BCCF131416762F67A0B2C39DE4"

NVIDIA_FPR="02182E60104FCDC26EAE1B8597A5D4CB8793F200"

setup() {
    setup_mock_env
    make_mock_only_sudo
    make_mock_cmd "dpkg" 0 '[[ "$1" == --print-foreign-architectures ]] && echo i386'
    make_mock_cmd "apt-get" 0
    make_mock_cmd "curl" 0
    make_mock_cmd "dpkg-deb" 0
    make_mock_cmd "tar" 0
    make_mock_cmd "dpkg-query" 0
    make_mock_cmd "linux-version" 0 'if [[ "$1" == sort ]]; then sort -V; else printf "6.12.9+deb13-amd64\n6.12.122+deb13-amd64\n"; fi'
    make_mock_cmd "dkms" 0 'echo "nvidia/595.1.2, 6.12.122+deb13-amd64, x86_64: installed"'
    # Echo every pinned fingerprint, so each Debian key file's check passes
    make_mock_cmd "gpg" 0 "case \"\$*\" in
        *key.gpg) echo 'fpr:::::::::${NVIDIA_FPR}:' ;;
        *) printf 'fpr:::::::::%s:\n' ${GOOD_FPRS//$'\n'/ } ;;
    esac"

    export PCI_DEVICES_DIR="${TEST_TMPDIR}/pci" MODPROBE_DIR="${TEST_TMPDIR}/modprobe.d"
    make_gpu 0x10de 0x030000
    mkdir -p "$MODPROBE_DIR"
    echo "blacklist nouveau" > "${MODPROBE_DIR}/nvidia.conf"

    source "${SCRIPTS_DIR}/lib/install_app.sh"
    source "${SCRIPTS_DIR}/lib/install_via.sh"
}

make_gpu() {
    mkdir -p "${PCI_DEVICES_DIR}/0000:01:00.0"
    echo "$1" > "${PCI_DEVICES_DIR}/0000:01:00.0/vendor"
    echo "$2" > "${PCI_DEVICES_DIR}/0000:01:00.0/class"
}

teardown() {
    teardown_mock_env
}

@test "install_nvidia_drivers installs the driver, headers, firmware and 32-bit libraries" {
    run install_nvidia_drivers
    [ "$status" -eq 0 ]
    assert_mock_called "apt-get" "install.* linux-headers-amd64 nvidia-open firmware-misc-nonfree nvidia-driver-libs:i386"
}

@test "install_nvidia_drivers leaves out the 32-bit libraries without the i386 architecture" {
    make_mock_cmd "dpkg" 0
    run install_nvidia_drivers
    [ "$status" -eq 0 ]
    ! grep -q "i386$" "${MOCK_LOG}"
}

@test "install_nvidia_drivers does nothing without an NVIDIA GPU" {
    make_gpu 0x1002 0x030000    # an AMD GPU
    run install_nvidia_drivers
    [ "$status" -eq 0 ]
    assert_mock_not_called "sudo"
    make_gpu 0x10de 0x040300    # an NVIDIA audio device
    run install_nvidia_drivers
    [ "$status" -eq 0 ]
    assert_mock_not_called "sudo"
}

@test "install_nvidia_drivers pins the branch and downloads before it installs" {
    run install_nvidia_drivers
    local pin download install
    pin=$(grep -n "^apt-get: .*nvidia-driver-pinning-595" "${MOCK_LOG}" | head -1 | cut -d: -f1)
    download=$(grep -n "^apt-get: .*--download-only .*nvidia-open" "${MOCK_LOG}" | head -1 | cut -d: -f1)
    install=$(grep -n "^apt-get: .*nvidia-open" "${MOCK_LOG}" | grep -v download-only | head -1 | cut -d: -f1)
    [ "$pin" -lt "$download" ]
    [ "$download" -lt "$install" ]
}

@test "install_nvidia_drivers refuses NVIDIA's key if it has the wrong fingerprint" {
    NVIDIA_FPR="0000000000000000000000000000000000000000"
    make_mock_cmd "gpg" 0 "case \"\$*\" in
        *key.gpg) echo 'fpr:::::::::${NVIDIA_FPR}:' ;;
        *) printf 'fpr:::::::::%s:\n' ${GOOD_FPRS//$'\n'/ } ;;
    esac"
    run install_nvidia_drivers
    [ "$status" -eq 1 ]
    [[ "$output" =~ "not the expected" ]]
    ! grep -q "apt-get: .*install\|nvidia.list" "${MOCK_LOG}"
}

@test "install_nvidia_drivers fails when the module was not built for the newest kernel" {
    make_mock_cmd "dkms" 0 'echo "nvidia/595.1.2, 6.12.9+deb13-amd64, x86_64: installed"'
    run install_nvidia_drivers
    [ "$status" -eq 1 ]
    [[ "$output" =~ "not built for kernel 6.12.122+deb13-amd64" ]]
}

@test "install_nvidia_drivers restores the nouveau blacklist when the swap loses it" {
    rm "${MODPROBE_DIR}/nvidia.conf"
    make_mock_cmd "dpkg-query" 0 'printf "rc  nvidia-alternative\nii  nvidia-open\n"'
    make_mock_cmd "apt-get" 0 '[[ "$*" == *--force-confmiss* ]] && echo "blacklist nouveau" > "${MODPROBE_DIR}/nvidia.conf"'
    run install_nvidia_drivers
    [ "$status" -eq 0 ]
    assert_mock_called "apt-get" "purge nvidia-alternative$"
    assert_mock_called "apt-get" "--reinstall nvidia-kernel-support"
}

@test "install_nvidia_drivers fails when the nouveau blacklist can't be restored" {
    rm "${MODPROBE_DIR}/nvidia.conf"
    run install_nvidia_drivers
    [ "$status" -eq 1 ]
    [[ "$output" =~ "does not blacklist nouveau" ]]
}

@test "outdated_nvidia_drivers reports the newest version of the pinned branch" {
    make_mock_cmd "dpkg-query" 0 'echo "installed 550.163.01-2"'
    make_mock_cmd "dpkg" 0
    make_mock_cmd "gzip" 0 'cat >/dev/null; for v in 595.9.1-1 595.112.13-1 620.1.2-1; do printf "Package: nvidia-open\nVersion: %s\n\n" $v; done'
    run outdated_nvidia_drivers
    [ "$output" = "$(printf 'nvidia-driver\t550.163.01-2\t595.112.13-1')" ]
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
