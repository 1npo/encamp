#!/usr/bin/bash
#
# Provision a machine with a graphical desktop environment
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
        # kde-plasma-desktop
        xdg-utils
        qbittorrent
        vlc
        feh
        dmenu
        fuzzel
        swaylock
        grimshot
        wlgreet
    )

    local PACKAGES_APT_STEAM=(
        libc6:amd64
        libc6:i386
        libegl1:amd64
        libegl1:i386
        libgbm1:amd64
        libgbm1:i386
        libgl1-mesa-dri:amd64
        libgl1-mesa-dri:i386
        libgl1:amd64
        libgl1:i386
        steam-libs-amd64:amd64
    )

    run_step install_via_apt "" "${PACKAGES_APT[@]}"
    # After the apt packages: wlgreet pulls in Debian's older sway, which this replaces
    run_step install_sway ""
    run_step install_kitty kitty
    run_step install_vscode code
    run_step install_steam steam
    # Steam's graphics/runtime libraries. This must come after install_steam,
    # which enables the i386 architecture and provides steam-libs-amd64.
    run_step install_via_apt "" "${PACKAGES_APT_STEAM[@]}"
    run_step install_obsidian obsidian
    run_step install_claude_desktop claude-desktop
    run_step install_noctalia noctalia
    run_step install_nvidia_drivers ""
    run_step install_greetd ""
}

config_user() {
    local CONFIGS=(
        dms
        fuzzel
        kitty
        niri
        irssi
        sway
        noctalia
    )
    run_step install_user_configs "" "${CONFIGS[@]}"
}

config_system() {
    run_step install_system_configs
}

services() {
    local USER_SERVICES=()
    run_step install_user_services "" "${USER_SERVICES[@]}"
    # run_step install_system_services
}
