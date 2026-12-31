#!/usr/bin/bash
#
# Provision a base installation on all targets
#

_import() {
    local script_dir=$(dirname $(realpath "${BASH_SOURCE[0]}"))

    source "${script_dir}/../settings.sh"
    source "${script_dir}/../lib/utils.sh"
    source "${script_dir}/../lib/install_via.sh"
    source "${script_dir}/../lib/install_app.sh"
    source "${script_dir}/../lib/install_services.sh"
    source "${script_dir}/../lib/install_configs.sh"
}
_import
unset -f _import

packages() {
    local PACKAGES_APT=(
        zsh
        fd-find
        fzf
        glow
        jq
        zip
        unzip
        btop
        tmux
        lnav
        curl
        stow
        pass
        ufw
        socat
        rsync
        rclone
        samba
        smbclient
        cifs-utils
        wireguard
        openvpn
        ca-certificates
        psmisc
        python3
        build-essential
        default-jre
        ninja-build
        gettext
        cmake
        git
        gh
        figlet
        minisign
        kitty-terminfo
        systemd-coredump
    )
    local PACKAGES_CARGO=(
        vivid
        cargo-deb
    )
    local PACKAGES_PIP=(
        pandas
        numpy
        matplotlib
        openpyxl
        uvicorn
        requests
        dateutils
    )

    run_step install_via_apt "" "${PACKAGES_APT[@]}"
    run_step install_rust cargo
    run_step install_via_cargo "" "${PACKAGES_CARGO[@]}"
    run_step install_uv uv
    run_step install_via_pip "" "${PACKAGES_PIP[@]}"
    run_step install_fnm fnm
    run_step install_bitwarden bw
    run_step install_gcloud gcloud
    run_step install_neovim nvim "deb"
    run_step install_claude claude
    run_step install_antigravity agy
    run_step install_skills ""
    run_step install_user_scripts ""
    run_step install_figlet_fonts ""
}

config_user() {
    local CONFIGS=(
        git
        zsh
        nvim
        tmux
        sqlite
        ssh
        smb
        systemd
        python_keyring
        gnupg
        wallpapers
    )
    run_step install_user_configs "" "${CONFIGS[@]}"
}

config_system() {
    run_step install_system_configs ""
}

services() {
    local USER_SERVICES=(
        ssh-agent.service
    )
    run_step install_user_services "" "${USER_SERVICES[@]}"
    # run_step install_system_services
}
