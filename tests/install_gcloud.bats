#!/usr/bin/env bats

load 'test_helper'

setup() {
    setup_mock_env
    make_mock_only_sudo
    make_mock_cmd "curl" 0 "echo key"
    make_mock_cmd "gpg" 0 'cat > "${@: -1}"'
    make_mock_cmd "tee" 0 'cat >> "${@: -1}"'
    make_mock_cmd "apt-get" 0
    make_mock_cmd "gcloud" 0
    source "${SCRIPTS_DIR}/lib/install_app.sh"
    GCLOUD_KEYRING="${TEST_TMPDIR}/cloud.google.gpg"
    GCLOUD_APT_LIST="${TEST_TMPDIR}/google-cloud-sdk.list"
}

teardown() {
    teardown_mock_env
}

@test "install_gcloud: a fresh machine gets the key, the repository and the package" {
    run install_gcloud

    [ "$status" -eq 0 ]
    [ -s "$GCLOUD_KEYRING" ]
    [ "$(grep -c "cloud-sdk main" "$GCLOUD_APT_LIST")" -eq 1 ]
    assert_mock_called "apt-get" "install google-cloud-cli"
}

@test "install_gcloud: a second run doesn't add the repository or fetch the key again" {
    install_gcloud
    : > "$MOCK_LOG"

    run install_gcloud

    [ "$status" -eq 0 ]
    [ "$(grep -c "cloud-sdk main" "$GCLOUD_APT_LIST")" -eq 1 ]
    assert_mock_not_called "curl"
    assert_mock_not_called "tee"
}

@test "install_gcloud: a failed key download fails without adding the repository" {
    make_mock_cmd "curl" 22

    run install_gcloud

    [ "$status" -eq 1 ]
    [ ! -e "$GCLOUD_APT_LIST" ]
}
