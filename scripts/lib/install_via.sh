#!/usr/bin/bash
#
# Defines functions used to install packages via package managers
#

_import() {
    local script_dir=$(dirname $(realpath "${BASH_SOURCE[0]}"))

    source "${script_dir}/../settings.sh"
    source "${script_dir}/utils.sh"
}
_import; unset -f _import

install_via_apt() {
    local packages=("$@")
    if [ ${#packages[@]} -eq 0 ]; then
        log "Nothing to install."
        return 1
    fi
    sudo apt-get update -qq
    install=(
        sudo apt-get
        -q
        -y
        -o Dpkg::Progress-Fancy=0
        -o Dpkg::Use-Pty=0
        install
        "${packages[@]}"
    )
    "${install[@]}"
}

install_via_cargo() {
    local packages=("$@")
    if [ ${#packages[@]} -eq 0 ]; then
        log "Nothing to install."
        return 1
    fi
    cargo install "${packages[@]}"
}

install_via_pip() {
    local packages=("$@")
    if [ ${#packages[@]} -eq 0 ]; then
        log "Nothing to install."
        return 1
    fi
    # install_uv is skipped when uv is already installed, so the general venv
    # may not exist yet. Create it here rather than failing.
    if [ ! -x "${VENV_DIR}/bin/python" ]; then
        log "General Python venv not found; creating it in '${VENV_DIR}'..."
        uv venv "$VENV_DIR" || return 1
    fi
    VIRTUAL_ENV="$VENV_DIR" uv pip install "${packages[@]}"
}
