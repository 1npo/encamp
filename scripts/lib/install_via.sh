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

# --- Update checks ---
#
# outdated_via_* takes the same package list as install_via_* and prints a "name<TAB>installed<TAB>latest" line for each
# installed package that is out of date. update_via_* upgrades them. See lib/updates.sh.

# Private package lists, so checking for updates needs no sudo and leaves the system's lists alone
APT_CHECK_DIR="${CACHE_DIR}/apt-check"
APT_CHECK_OPTS=(
    -o "Dir::State::lists=${APT_CHECK_DIR}/lists"
    -o "Dir::Cache=${APT_CHECK_DIR}/cache"
    -o Debug::NoLocking=1
)

refresh_apt_check() {
    mkdir -p "${APT_CHECK_DIR}/lists/partial" "${APT_CHECK_DIR}/cache/archives/partial"
    apt-get "${APT_CHECK_OPTS[@]}" -qq --error-on=any update
}

outdated_via_apt() {
    LC_ALL=C apt-cache "${APT_CHECK_OPTS[@]}" policy "$@" | awk '
        /^[^ ]/ { name = $1; sub(/:$/, "", name) }
        $1 == "Installed:" { installed = $2 }
        $1 == "Candidate:" && installed != "(none)" && $2 != installed { print name "\t" installed "\t" $2 }'
    return "${PIPESTATUS[0]}"
}

update_via_apt() {
    sudo apt-get update -qq || return 1
    sudo apt-get -q -y -o Dpkg::Progress-Fancy=0 -o Dpkg::Use-Pty=0 install --only-upgrade "$@"
}

outdated_via_cargo() {
    local crate installed latest failed=0
    for crate in "$@"; do
        installed=$(cargo install --list | awk -v crate="$crate" '$1 == crate { sub(/^v/, "", $2); sub(/:$/, "", $2); print $2 }')
        [[ -n "$installed" ]] || continue
        # crates.io refuses requests without a User-Agent
        latest=$(curl -fsSL --max-time 30 -A encamp "https://crates.io/api/v1/crates/${crate}" | jq -r '.crate.max_stable_version // empty')
        report_outdated "$crate" "$installed" "$latest" || failed=1
    done
    return $failed
}

update_via_cargo() {
    install_via_cargo "$@"
}

outdated_via_pip() {
    local outdated
    [[ -x "${VENV_DIR}/bin/python" ]] || return 0
    outdated=$(VIRTUAL_ENV="$VENV_DIR" uv pip list --quiet --outdated --format json) || return 1
    jq -r '.[] | select(.name | IN($ARGS.positional[])) | [.name, .version, .latest_version] | @tsv' --args "$@" <<< "$outdated"
}

update_via_pip() {
    VIRTUAL_ENV="$VENV_DIR" uv pip install --upgrade "$@"
}
