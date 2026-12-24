#!/usr/bin/bash
#
# Defines functions used to install user- and system-level configuration files
#

_import() {
    local script_dir=$(dirname $(realpath "${BASH_SOURCE[0]}"))

    source "${script_dir}/../settings.sh"
    source "${script_dir}/utils.sh"
}
_import; unset -f _import

install_user_configs() {
    local configs_dir="${SHARE_DIR}/configs/user"
    local packages=("$@")
    if [ ${#packages[@]} -eq 0 ]; then
        log "No dotfile packages to stow."
        return 0
    fi
    for pkg in "${packages[@]}"; do
        stow --dir="${configs_dir}" --target="${HOME}" --restow "${pkg}"
    done
}

install_system_configs() {
    local configs_dir="${SHARE_DIR}/configs/system"
    local host=$(hostname -s)

    if [ ! -d "${configs_dir}/${host}" ]; then
        log "Error: no system configs found for host '${host}' in ${configs_dir}, skipping."
        return 0
    fi

    # Map each destination to its source. Host files replace _base files with the same path.
    local -A sources=()
    local layer src
    for layer in "${configs_dir}/_base" "${configs_dir}/${host}"; do
        [ -d "${layer}" ] || continue
        while IFS= read -r src; do
            sources["${SYSTEM_ROOT:-}/${src#${layer}/}"]="${src}"
        done < <(find "${layer}" -type f)
    done

    # Ask before replacing any file on this machine that differs from the repo's copy
    local dest reply=""
    local changed=()
    for dest in "${!sources[@]}"; do
        if sudo test -e "${dest}" && ! sudo cmp -s "${sources[$dest]}" "${dest}"; then
            changed+=("${dest}")
        fi
    done
    if [ ${#changed[@]} -gt 0 ]; then
        log "Warning: these files differ from the repository and will be overwritten:"
        printf '  %s\n' "${changed[@]}" | sort
        read -r -p "===> Overwrite them? [y/N] " reply || echo
        if [[ ! "${reply}" =~ ^[Yy]([Ee][Ss])?$ ]]; then
            log "Skipping system configs: nothing was copied"
            return 0
        fi
    fi

    for dest in "${!sources[@]}"; do
        sudo mkdir -p "$(dirname "${dest}")"
        sudo cp "${sources[$dest]}" "${dest}"
    done
}
