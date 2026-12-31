#!/usr/bin/bash
#
# Defines functions used to download, build, and install specific applications
#

_import() {
    local script_dir=$(dirname $(realpath "${BASH_SOURCE[0]}"))

    source "${script_dir}/../settings.sh"
    source "${script_dir}/utils.sh"
}
_import
unset -f _import

install_rust() {
    curl --proto '=https' --tlsv1.2 -sSf https://sh.rustup.rs | sh
    source ~/.cargo/env
}

install_uv() {
    curl -LsSf https://astral.sh/uv/install.sh | sh

    if [[ "$CREATE_GENERAL_VENV" == "true" ]]; then
        log "Creating general Python venv in '${VENV_DIR}'..."
        uv venv "$VENV_DIR"
    fi
}

install_fnm() {
    # --skip-shell: the shell loader lives in configs/user/zsh/.zsh/config/env.zsh instead
    curl -fsSL https://fnm.vercel.app/install | bash -s -- --install-dir "$BIN_DIR" --skip-shell
    "${BIN_DIR}/fnm" install --lts
}

install_claude() {
    # Installs Claude Code with the native installer (to ~/.local/bin/claude). Re-run `claude update` to update.
    curl -fsSL https://claude.ai/install.sh | bash
}

install_antigravity() {
    # Installs the Antigravity CLI (agy) to ~/.local/bin with Google's installer, which checks the download's SHA-512.
    # The installer ends with `agy install`, which appends to ~/.zshrc, a link into this repository. A throwaway HOME
    # takes that edit instead; ~/.local/bin is already on PATH.
    local scratch status
    scratch=$(mktemp -d) || return 1
    curl -fsSL -o "${scratch}/install.sh" https://antigravity.google/cli/install.sh &&
        HOME="$scratch" bash "${scratch}/install.sh" --dir "$BIN_DIR"
    status=$?
    rm -rf "$scratch"
    (( status == 0 )) && log "agy is in ${BIN_DIR} (the installer above names its throwaway HOME)"
    return $status
}

install_claude_desktop() {
    # Installs Anthropic's official Claude Desktop (beta) from their apt repo, not a community repackaging.
    # https://code.claude.com/docs/en/desktop-linux
    local keyring="/usr/share/keyrings/claude-desktop-archive-keyring.asc"
    local fingerprint="31DDDE24DDFAB679F42D7BD2BAA929FF1A7ECACE"

    install_via_apt curl gnupg || return 1
    sudo curl -fsSLo "$keyring" https://downloads.claude.ai/claude-desktop/key.asc || return 1
    # Refuse to trust the repo unless the key is exactly Anthropic's published one
    if ! gpg --show-keys --with-colons "$keyring" | awk -F: '$1 == "fpr" {print $10}' | grep -qx "$fingerprint"; then
        log "Error: ${keyring} does not match Anthropic's signing key fingerprint. Removing it"
        sudo rm -f "$keyring"
        return 1
    fi
    echo "deb [arch=amd64,arm64 signed-by=${keyring}] https://downloads.claude.ai/claude-desktop/apt/stable stable main" |
        sudo tee /etc/apt/sources.list.d/claude-desktop.list >/dev/null || return 1
    sudo apt update || return 1
    install_via_apt claude-desktop
}

install_skills() {
    # Clones the skills repo into SKILLS_DIR (or rebases an existing clone onto upstream) and points ~/.claude/skills at it.
    # Never replaces a real ~/.claude/skills: that would hide or destroy skills already there.
    if [ -d "${SKILLS_DIR}/.git" ]; then
        log "Updating skills in ${SKILLS_DIR}..."
        git -C "${SKILLS_DIR}" pull --rebase || return 1
    else
        log "Cloning skills into ${SKILLS_DIR}..."
        mkdir -p "$(dirname "${SKILLS_DIR}")"
        git clone "${SKILLS_REPO_URL}" "${SKILLS_DIR}" || return 1
    fi

    if [ -e "${CLAUDE_SKILLS_LINK}" ] && [ ! -L "${CLAUDE_SKILLS_LINK}" ]; then
        log "Error: ${CLAUDE_SKILLS_LINK} exists and is not a symlink. Move it aside, then run again"
        return 1
    fi
    mkdir -p "$(dirname "${CLAUDE_SKILLS_LINK}")"
    ln -sfn "${SKILLS_DIR}" "${CLAUDE_SKILLS_LINK}"
    log "Linked ${CLAUDE_SKILLS_LINK} -> ${SKILLS_DIR}"
}

install_user_scripts() {
    # Clones the user scripts repo into USER_SCRIPTS_DIR, or fast-forwards an existing clone.
    if [ -d "${USER_SCRIPTS_DIR}/.git" ]; then
        log "Updating user scripts in ${USER_SCRIPTS_DIR}..."
        git -C "${USER_SCRIPTS_DIR}" pull --ff-only || return 1
    else
        log "Cloning user scripts into ${USER_SCRIPTS_DIR}..."
        mkdir -p "$(dirname "${USER_SCRIPTS_DIR}")"
        git clone "${USER_SCRIPTS_REPO_URL}" "${USER_SCRIPTS_DIR}" || return 1
    fi
}

install_figlet_fonts() {
    # Clones the figlet-fonts repo into FIGLET_FONTS_DIR, or fast-forwards an existing clone.
    if [ -d "${FIGLET_FONTS_DIR}/.git" ]; then
        log "Updating figlet fonts in ${FIGLET_FONTS_DIR}..."
        git -C "${FIGLET_FONTS_DIR}" pull --ff-only || return 1
    else
        log "Cloning figlet fonts into ${FIGLET_FONTS_DIR}..."
        mkdir -p "$(dirname "${FIGLET_FONTS_DIR}")"
        git clone "${FIGLET_FONTS_REPO_URL}" "${FIGLET_FONTS_DIR}" || return 1
    fi
}

add_microsoft_apt_repo() (
    # Adds Microsoft's apt repo once (https://learn.microsoft.com/en-us/dotnet/core/install/linux-debian)
    dpkg -s packages-microsoft-prod &>/dev/null && return 0
    . /etc/os-release
    cd "$CACHE_DIR"
    curl -fsSL -o packages-microsoft-prod.deb \
        "https://packages.microsoft.com/config/debian/${VERSION_ID}/packages-microsoft-prod.deb"
    sudo dpkg -i packages-microsoft-prod.deb
    rm packages-microsoft-prod.deb
)

install_dotnet_runtime() {
    add_microsoft_apt_repo
    install_via_apt dotnet-runtime-10.0
}

install_dotnet_sdk() {
    # The SDK builds .NET code (dotnet build, restore, tools); the runtime only runs it.
    # Microsoft's feed carries every 10.0 feature band, so apt installs or upgrades to the newest SDK.
    add_microsoft_apt_repo
    install_via_apt dotnet-sdk-10.0
}

install_bitwarden() (
    cd "$CACHE_DIR"
    deb_file=$(curl -fsSL -OJ "https://bitwarden.com/download/?app=cli&platform=linux" -w "%{filename_effective}")
    unzip "$deb_file"
    chmod +x bw
    mv bw "$BIN_DIR"
)

install_neovim() (
    # Builds the latest release. Reuses the clone from an earlier build.
    version=$(github_latest neovim/neovim) || { log "Error: could not find the latest Neovim release"; return 1; }
    cd "$CACHE_DIR" || return 1
    if [[ -d neovim/.git ]]; then
        cd neovim || return 1
        make distclean || return 1
    else
        git clone --depth 1 --branch "v${version}" https://github.com/neovim/neovim || return 1
        cd neovim || return 1
    fi
    git fetch --depth 1 --force origin "refs/tags/v${version}:refs/tags/v${version}" || return 1
    git -c advice.detachedHead=false checkout "v${version}" || return 1
    make CMAKE_BUILD_TYPE=RelWithDebInfo || return 1
    if [[ -n "$1" ]]; then
        cd build || return 1
        cpack -G DEB || return 1
        sudo dpkg -i "nvim-linux-${ARCH}.deb"
    else
        sudo make install
    fi
)

install_kitty() {
    curl -L https://sw.kovidgoyal.net/kitty/installer.sh | sh /dev/stdin
}

install_obsidian() (
    cd "$CACHE_DIR"
    latest=$(curl -fsSL https://api.github.com/repos/obsidianmd/obsidian-releases/releases/latest)
    deb_url=$(echo "$latest" | jq -r '.assets[].browser_download_url | select(test("amd64\\.deb$"))')
    deb_file=$(basename "$deb_url")
    curl -fsSL -o "$(basename "$deb_url")" "$deb_url"
    sudo dpkg -i "$deb_file"
)

install_vscode() (
    cd "$CACHE_DIR"
    deb_file=$(curl -fsSL -OJ "https://code.visualstudio.com/sha/download?build=stable&os=linux-deb-x64" -w "%{filename_effective}")
    sudo dpkg -i "$deb_file"
)

install_steam() (
    # Valve's own package (steam-launcher), not Debian's 'steam'/'steam-installer'
    # packages, which conflict with it. It needs the i386 architecture enabled.
    cd "$CACHE_DIR"
    sudo dpkg --add-architecture i386
    sudo apt update
    curl -fsSL -o steam.deb "https://cdn.fastly.steamstatic.com/client/installer/steam.deb"
    sudo apt install -y ./steam.deb
    rm steam.deb
)

install_proton_bridge() (
    # Proton has decided they want to make it difficult for their users to download their
    # deb files programmatically, so we need to scrape the URL from the knowledge base
    # page. There's no guarantee this method will work in the future.
    cd "$CACHE_DIR"
    deb_url=$(curl -s https://proton.me/support/installing-bridge-linux-deb-file |
        grep -oP 'https://proton\.me/download/bridge/protonmail-bridge_[\d.]+-\d+_amd64\.deb' |
        head -1)
    deb_url=$(curl -s https://proton.me/support/installing-bridge-linux-deb-file |
        grep -oP 'https://proton\.me/download/bridge/protonmail-bridge_[\d.]+-\d+_amd64\.deb' |
        head -1)
    deb_file=$(curl -fsSL -OJ "$deb_url" -w "%{filename_effective}")
    sudo dpkg -i "$deb_file"
)

install_ubooquity() (
    cd "$CACHE_DIR"
    download_url="http://vaemendis.net/ubooquity/service/download.php"
    zip_url=$(curl -fsSLI -o /dev/null -w "%{url_effective}" "${download_url}")
    zip_file=$(basename "$zip_url")
    curl -fsSL -O $zip_url
    unzip $zip_file
    mv Ubooquity.jar "$BIN_DIR"
    # The jar doesn't say which version it is, so record it for outdated_ubooquity
    basename "$zip_file" .zip | sed 's/^Ubooquity-//' > "${STATE_DIR}/ubooquity-version"
    # Ensure we can write files to a real directory that won't be tracked in VC
    mkdir -p ~/.config/ubooquity
)

install_dms() (
    curl -fsSL https://install.danklinux.com | sh
)

GCLOUD_KEYRING="/usr/share/keyrings/cloud.google.gpg"
GCLOUD_APT_LIST="/etc/apt/sources.list.d/google-cloud-sdk.list"

install_gcloud() (
    set -o pipefail
    repo="deb [signed-by=${GCLOUD_KEYRING}] https://packages.cloud.google.com/apt cloud-sdk main"

    sudo apt update
    sudo apt upgrade
    sudo apt install ca-certificates gnupg curl
    # Add the key and the repository only if they're missing, so that a re-run doesn't duplicate them
    if [[ ! -s "$GCLOUD_KEYRING" ]]; then
        curl -fsSL https://packages.cloud.google.com/apt/doc/apt-key.gpg |
            sudo gpg --yes --dearmor -o "$GCLOUD_KEYRING" || return 1
    fi
    if ! grep -qxF "$repo" "$GCLOUD_APT_LIST" 2>/dev/null; then
        echo "$repo" | sudo tee -a "$GCLOUD_APT_LIST" || return 1
    fi
    sudo apt-get update && sudo apt-get install google-cloud-cli && gcloud --version
)

install_noctalia() {
    wget https://pkg.noctalia.dev/deb/nickh-archive-keyring.deb && sudo dpkg -i nickh-archive-keyring.deb
    sudo wget -O /etc/apt/sources.list.d/noctalia-trixie.sources https://pkg.noctalia.dev/deb/noctalia-trixie.sources
    sudo apt update
    sudo apt install noctalia
}

install_greetd() {
    # Debian's package, not a cargo build: it also ships the systemd unit, PAM files,
    # a default /etc/greetd/config.toml and the _greetd user. The greeter is wlgreet.
    # /etc/greetd/config.toml itself is a system config: configs/system/<host>/etc/greetd/config.toml.
    install_via_apt greetd || return 1
    sudo usermod -aG video _greetd || return 1

    # --force repoints display-manager.service from SDDM (installed with kde-plasma-desktop).
    # No --now: starting greetd here could disrupt the running session. It starts at next boot.
    sudo systemctl enable --force greetd || return 1

    # If we don't do this, the greetd will start its own audio stack before it's ready, because we have linger turned on.
    local unit_dir=/var/lib/greetd/.config/systemd/user
    local unit
    sudo -u _greetd mkdir -p "$unit_dir" || return 1
    for unit in pipewire.service pipewire.socket pipewire-pulse.service pipewire-pulse.socket \
        wireplumber.service filter-chain.service pulseaudio.service pulseaudio.socket; do
        sudo -u _greetd ln -sf /dev/null "${unit_dir}/${unit}" || return 1
    done
    sudo -u _greetd ls -l "$unit_dir"
}

has_nvidia_gpu() {
    # 0x10de is NVIDIA's PCI vendor ID, and class 0x03 is a display controller
    local device
    for device in "${PCI_DEVICES_DIR:-/sys/bus/pci/devices}"/*; do
        [[ "$(cat "${device}/vendor" 2>/dev/null)" == "0x10de" && "$(cat "${device}/class" 2>/dev/null)" == 0x03* ]] && return 0
    done
    return 1
}

NVIDIA_REPO_URL="https://developer.download.nvidia.com/compute/cuda/repos/debian13/x86_64"

install_nvidia_drivers() {
    # Installs NVIDIA's driver with the open kernel modules (DKMS) from NVIDIA's apt repo. Debian only packages 550,
    # which has no explicit sync, so windows flicker under Sway. Also replaces nouveau, which crashes Sway on this
    # hardware. See docs/guides/nvidia-drivers.md. A reboot is needed before the driver loads.
    if ! has_nvidia_gpu; then
        log "No NVIDIA GPU found, skipping the driver"
        return 0
    fi

    # Before relying on Debian's archive keys, confirm the installed keyring matches the fingerprints Debian publishes
    # at https://ftp-master.debian.org/keys.html
    local keyring_dir="/usr/share/keyrings"
    local -A key_fingerprints=(
        [debian-archive-trixie-automatic.pgp]="04B54C3CDCA79751B16BC6B5225629DF75B188BD"
        [debian-archive-trixie-security-automatic.pgp]="5E04A1E3223A19A20706E20F9904613D4CCE68C6"
        [debian-archive-trixie-stable.pgp]="41587F7DB8C774BCCF131416762F67A0B2C39DE4"
    )
    local key

    dpkg -V debian-archive-keyring || { log "Error: debian-archive-keyring has been modified"; return 1; }
    for key in "${!key_fingerprints[@]}"; do
        if ! gpg --show-keys --with-colons "${keyring_dir}/${key}" | awk -F: '$1 == "fpr" {print $10}' |
            grep -qx "${key_fingerprints[$key]}"; then
            log "Error: ${keyring_dir}/${key} does not contain Debian's published fingerprint ${key_fingerprints[$key]}"
            return 1
        fi
    done

    # Enable contrib and non-free, which hold Debian's own driver, for rolling back to it
    local list_file
    for list_file in /etc/apt/sources.list /etc/apt/sources.list.d/debian.sources; do
        [[ -f "$list_file" ]] || continue
        sudo cp -n "$list_file" "${list_file}.encamp-bak" || return 1
        if [[ "$list_file" == *.sources ]]; then
            sudo sed -i -E '/^Components:/ {/ non-free( |$)/! s/$/ non-free/; / contrib( |$)/! s/$/ contrib/}' "$list_file" || return 1
        else
            sudo sed -i -E '/^deb(-src)? .*(deb\.debian\.org|security\.debian\.org)/ {/ non-free( |$)/! s/$/ non-free/; / contrib( |$)/! s/$/ contrib/}' "$list_file" || return 1
        fi
    done

    add_nvidia_apt_repo || return 1

    # A failed signature check makes apt update exit nonzero (NO_PUBKEY, EXPKEYSIG, not signed)
    sudo apt-get update || { log "Error: apt update failed. Do not continue if it reported a signature problem"; return 1; }
    # NVIDIA's own package, which holds the driver on one branch
    install_via_apt "nvidia-driver-pinning-${NVIDIA_DRIVER_BRANCH}" || return 1

    local packages=(linux-headers-amd64 nvidia-open firmware-misc-nonfree)
    # The 32-bit libraries, for Steam
    dpkg --print-foreign-architectures | grep -qx i386 && packages+=(nvidia-driver-libs:i386)

    # Download everything first, so losing the network can't interrupt the swap. apt then removes Debian's driver and
    # installs NVIDIA's in one transaction.
    sudo apt-get -q -y install --download-only "${packages[@]}" || return 1
    install_via_apt "${packages[@]}" || return 1

    repair_nvidia_modprobe_config || return 1
    check_nvidia_module || return 1

    # nvidia-drm modesetting is a system config (configs/system/<host>/etc/modprobe.d), applied by config-system.
    log "NVIDIA driver installed. Run the config-system module too, then reboot and run 'nvidia-smi' to verify."
    log "Until you reboot, newly started programs may fail to use the GPU."
    log "Sway needs --unsupported-gpu with this driver: see 'encamp guides nvidia-drivers'."
}

add_nvidia_apt_repo() {
    # NVIDIA only ships the repo's key inside a package. Take the key out, and trust it only if it is exactly the
    # expected one, instead of installing an unverified package.
    local fingerprint="02182E60104FCDC26EAE1B8597A5D4CB8793F200"
    local keyring="/usr/share/keyrings/nvidia-archive-keyring.gpg"
    local tmp found
    tmp=$(mktemp -d) || return 1

    if ! curl -fsSL -o "${tmp}/keyring.deb" "${NVIDIA_REPO_URL}/cuda-keyring_1.1-1_all.deb" ||
        ! dpkg-deb --fsys-tarfile "${tmp}/keyring.deb" |
            tar -xO ./usr/share/keyrings/cuda-archive-keyring.gpg > "${tmp}/key.gpg"; then
        log "Error: could not download NVIDIA's signing key"
        rm -rf "$tmp"
        return 1
    fi
    found=$(gpg --show-keys --with-colons "${tmp}/key.gpg" | awk -F: '$1 == "fpr" {print $10}')
    if [[ "$found" != "$fingerprint" ]]; then
        log "Error: NVIDIA's signing key has the fingerprint '${found}', not the expected ${fingerprint}"
        rm -rf "$tmp"
        return 1
    fi
    sudo install -m 644 "${tmp}/key.gpg" "$keyring" || { rm -rf "$tmp"; return 1; }
    rm -rf "$tmp"

    echo "deb [arch=amd64,i386 signed-by=${keyring}] ${NVIDIA_REPO_URL}/ /" |
        sudo tee /etc/apt/sources.list.d/nvidia.list >/dev/null || return 1
    # The repo also carries CUDA and a newer dkms. Let it supply only what the driver needs: priority 100 never
    # upgrades a Debian package, and the pinning package raises the driver itself to 1000. ":any" includes i386.
    sudo tee /etc/apt/preferences.d/encamp-nvidia >/dev/null <<'PREFS'
Package: *
Pin: origin developer.download.nvidia.com
Pin-Priority: 100

Package: src:nvidia-egl-gbm:any src:egl-wayland:any src:egl-wayland2:any src:egl-x11:any
Pin: origin developer.download.nvidia.com
Pin-Priority: 600
PREFS
}

repair_nvidia_modprobe_config() {
    # Debian's driver has a symlink at /etc/modprobe.d/nvidia.conf. dpkg can't replace it during the swap, and leaves
    # NVIDIA's file as nvidia.conf.dpkg-new. Without that file nothing stops nouveau from loading at boot.
    local conf="${MODPROBE_DIR:-/etc/modprobe.d}/nvidia.conf"
    grep -qs '^blacklist nouveau' "$conf" && return 0

    log "Restoring ${conf}, which keeps nouveau from loading..."
    local leftovers
    mapfile -t leftovers < <(dpkg-query -W -f '${db:Status-Abbrev} ${Package}\n' 'nvidia-*' 2>/dev/null | awk '$1 == "rc" {print $2}')
    if (( ${#leftovers[@]} > 0 )); then
        sudo apt-get -q -y purge "${leftovers[@]}" || return 1
    fi
    sudo rm -f "${conf}.dpkg-new" || return 1
    sudo apt-get -q -y -o Dpkg::Options::=--force-confmiss install --reinstall nvidia-kernel-support || return 1
    if ! grep -qs '^blacklist nouveau' "$conf"; then
        log "Error: ${conf} does not blacklist nouveau. Do not reboot until it does"
        return 1
    fi
}

check_nvidia_module() {
    # The driver only loads after a reboot if DKMS built it for the kernel that boots, which is the newest one
    local kernel
    kernel=$(linux-version list | linux-version sort | tail -1)
    if ! sudo dkms status | grep -F ", ${kernel}, " | grep -E "^nvidia/${NVIDIA_DRIVER_BRANCH}\..*: installed"; then
        log "Error: the NVIDIA module was not built for kernel ${kernel}. Do not reboot until 'sudo dkms autoinstall' works"
        return 1
    fi
}

outdated_nvidia_drivers() {
    local installed latest
    has_nvidia_gpu || return 0
    installed=$(deb_version nvidia-driver)
    [[ -n "$installed" ]] || return 0
    # Read NVIDIA's index directly, since the repo isn't set up on machines that still have Debian's driver
    latest=$(curl -fsSL --max-time 60 "${NVIDIA_REPO_URL}/Packages.gz" | gzip -dc |
        awk -v branch="${NVIDIA_DRIVER_BRANCH}." '$1 == "Package:" {name = $2}
            $1 == "Version:" && name == "nvidia-open" && index($2, branch) == 1 {print $2}' | sort -V | tail -1)
    report_outdated nvidia-driver "$installed" "$latest"
}

# The newest wlroots release that a Sway release builds against. Sway's meson.build has a line like:
#   wlroots_version = ['>=0.20.0', '<0.21.0']
wlroots_version_for_sway() {
    local series
    series=$(curl -fsSL --max-time 30 "https://raw.githubusercontent.com/swaywm/sway/$1/meson.build" |
        sed -nE "s/^wlroots_version = \['>=([0-9]+\.[0-9]+)\..*/\1/p")
    [[ -n "$series" ]] || return 1
    latest_git_tag https://gitlab.freedesktop.org/wlroots/wlroots.git "${series}."
}

# Print the newest release tag that is <prefix> followed by numbers, leaving out release candidates
latest_git_tag() {
    git ls-remote --tags --refs "$1" | sed 's|.*refs/tags/||' |
        awk -v prefix="$2" 'index($0, prefix) == 1 && substr($0, length(prefix) + 1) ~ /^[0-9]+(\.[0-9]+)*$/' |
        sort -V | tail -1 | grep .
}

latest_sway_package_version() {
    # wlroots is built into the package, so its version is part of the package's version: a new wlroots needs a rebuild
    local sway wlroots
    sway=$(github_latest swaywm/sway) && wlroots=$(wlroots_version_for_sway "$sway") || return 1
    echo "${sway}+wlroots${wlroots}"
}

outdated_sway() {
    local installed
    installed=$(deb_version sway)
    [[ -n "$installed" ]] || return 0
    report_outdated sway "$installed" "$(latest_sway_package_version)"
}

# Download <url> and <url>.sig into <dir>, and unpack the tarball there if the signature is from the sway and wlroots
# release key. Sway's README names the key.
fetch_sway_release() (
    url="$1" dir="$2" file=$(basename "$1")
    fingerprint="34FF9526CFEF0E97A340E2E40FDE7BE0E88F5E48"
    cd "$dir" || return 1
    curl -fsSL -O "$url" -O "${url}.sig" || { log "Error: could not download ${url}"; return 1; }
    export GNUPGHOME="${dir}/gnupg"
    if [[ ! -d "$GNUPGHOME" ]]; then
        mkdir -m 700 "$GNUPGHOME" || return 1
        curl -fsSL https://emersion.fr/.well-known/openpgpkey/hu/dj3498u4hyyarh35rkjfnghbjxug6b19 | gpg --quiet --import || return 1
    fi
    if ! gpg --status-fd 1 --verify "${file}.sig" "$file" 2>/dev/null | grep -q "^\[GNUPG:\] VALIDSIG .*${fingerprint}\$"; then
        log "Error: ${file} is not signed by the sway release key ${fingerprint}"
        return 1
    fi
    tar -xzf "$file"
)

install_sway() (
    # Builds the latest Sway release, with the latest wlroots it supports, as a Debian package that replaces Debian's.
    # NVIDIA cards need Sway 1.11 or later, which has explicit sync. See docs/guides/nvidia-drivers.md.
    version=$(latest_sway_package_version) || { log "Error: could not find the latest sway and wlroots releases"; return 1; }
    installed=$(deb_version sway)
    if [[ -n "$installed" ]] && dpkg --compare-versions "$installed" ge "$version"; then
        log "Sway ${installed} is already the latest version"
        return 0
    fi
    sway="${version%%+*}"
    wlroots="${version##*+wlroots}"
    build="${CACHE_DIR}/sway-build"
    stage="${build}/stage"

    rm -rf "$build"
    mkdir -p "$stage" || return 1
    fetch_sway_release "https://github.com/swaywm/sway/releases/download/${sway}/sway-${sway}.tar.gz" "$build" || return 1
    fetch_sway_release "https://gitlab.freedesktop.org/wlroots/wlroots/-/releases/${wlroots}/downloads/wlroots-${wlroots}.tar.gz" "$build" || return 1

    install_sway_build_deps || return 1

    # Build wlroots into sway. It needs newer libdrm and pixman than Debian has, so build those in too, instead of
    # replacing libraries the rest of the system uses.
    cd "${build}/sway-${sway}" || return 1
    mkdir -p subprojects
    mv "${build}/wlroots-${wlroots}" subprojects/wlroots || return 1
    for library in "libdrm mesa/libdrm libdrm-2." "pixman pixman/pixman pixman-0."; do
        read -r name project prefix <<< "$library"
        repo="https://gitlab.freedesktop.org/${project}.git"
        tag=$(latest_git_tag "$repo" "$prefix") || { log "Error: could not find the latest ${name}"; return 1; }
        git -c advice.detachedHead=false clone --quiet --depth 1 --branch "$tag" "$repo" "subprojects/${name}" || return 1
    done
    meson setup build --prefix=/usr --sysconfdir=/etc --buildtype=release --force-fallback-for=libdrm,pixman-1,pixman \
        -Dwerror=false -Ddefault-wallpaper=false -Dwlroots:werror=false -Dwlroots:default_library=static \
        -Dlibdrm:default_library=static -Dpixman:default_library=static \
        -Dpixman:tests=disabled -Dpixman:demos=disabled || return 1
    ninja -C build || return 1
    DESTDIR="$stage" meson install -C build --skip-subprojects --quiet || return 1

    package_sway "$stage" "$version" "${build}/sway.deb" || return 1
    install_via_apt "${build}/sway.deb" || return 1
    rm -rf "$build"
    log "Sway ${version} installed. Log out and back in to use it."
)

install_sway_build_deps() {
    local codename
    codename=$(. /etc/os-release; echo "$VERSION_CODENAME")
    if ! apt-cache policy | grep -q "debian\.org/debian ${codename}-backports/main"; then
        printf '%s\n' "Types: deb" "URIs: http://deb.debian.org/debian" "Suites: ${codename}-backports" \
            "Components: main" "Signed-By: /usr/share/keyrings/debian-archive-keyring.pgp" |
            sudo tee /etc/apt/sources.list.d/encamp-backports.sources >/dev/null || return 1
    fi
    install_via_apt build-essential dpkg-dev fakeroot meson ninja-build pkgconf scdoc glslang-tools hwdata xwayland \
        libcairo2-dev libcap-dev libdisplay-info-dev libdrm-dev libegl-dev libevdev-dev libgbm-dev \
        libgdk-pixbuf-2.0-dev libgles-dev libinput-dev libjson-c-dev liblcms2-dev libliftoff-dev libpango1.0-dev \
        libpciaccess-dev libpcre2-dev libpixman-1-dev libseat-dev libsystemd-dev libudev-dev libvulkan-dev \
        libxcb-composite0-dev libxcb-dri3-dev libxcb-errors-dev libxcb-ewmh-dev libxcb-icccm4-dev libxcb-present-dev \
        libxcb-render-util0-dev libxcb-res0-dev libxcb-xfixes0-dev libxcb-xinput-dev || return 1
    # wlroots needs newer versions of these than stable has. This also upgrades the matching runtime libraries.
    install_via_apt -t "${codename}-backports" libwayland-dev libwayland-bin libxkbcommon-dev wayland-protocols
}

package_sway() (
    # Turn an installed tree into sway.deb. It includes the two files that Debian adds to its own sway package.
    stage="$1" version="$2" deb="$3"
    mkdir -p "${stage}/etc/sway/config.d" "${stage}/usr/share/xdg-desktop-portal" "${stage}/DEBIAN" || return 1
    cat > "${stage}/etc/sway/config.d/50-systemd-user.conf" <<'CONF'
# Import variables into the systemd user environment: https://github.com/swaywm/sway/wiki#systemd-and-dbus-activation-environments
exec systemctl --user import-environment DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP

exec hash dbus-update-activation-environment 2>/dev/null && \
        dbus-update-activation-environment --systemd DISPLAY WAYLAND_DISPLAY SWAYSOCK XDG_CURRENT_DESKTOP=sway
CONF
    # The default config sets a wallpaper, which this package leaves out because Debian's sway-backgrounds has it
    sed -i 's/^output \* bg /# &/' "${stage}/etc/sway/config" || return 1
    printf '[preferred]\ndefault=wlr;gtk;\n' > "${stage}/usr/share/xdg-desktop-portal/sway-portals.conf"

    # dpkg-shlibdeps works out the library dependencies, and needs a debian/control to run
    work=$(mktemp -d) || return 1
    mkdir "${work}/debian"
    printf 'Source: sway\n\nPackage: sway\nArchitecture: amd64\n' > "${work}/debian/control"
    depends=$(cd "$work" && dpkg-shlibdeps -O "${stage}"/usr/bin/* | sed -n 's/^shlibs:Depends=//p')
    rm -rf "$work"
    [[ -n "$depends" ]] || { log "Error: could not work out sway's dependencies"; return 1; }

    cat > "${stage}/DEBIAN/control" <<CONTROL
Package: sway
Version: ${version}
Architecture: amd64
Maintainer: encamp <encamp@localhost>
Section: x11
Priority: optional
Depends: libgl1-mesa-dri, swaybg, ${depends}
Recommends: xwayland
Description: i3-compatible Wayland compositor, built by encamp
 The latest Sway release, with wlroots, libdrm and pixman built in.
CONTROL
    (cd "$stage" && find etc -type f -printf '/%p\n') > "${stage}/DEBIAN/conffiles"
    dpkg-deb --root-owner-group --build "$stage" "$deb"
)

# --- Update checks ---
#
# Every install_<app> that a target runs needs an outdated_<app>, which 'encamp updates' calls to check it. It prints a
# "name<TAB>installed<TAB>latest" line if the app is out of date (report_outdated does this), and returns non-zero if it
# can't tell. 'encamp updates apply' then runs update_<app>, or install_<app> if there is no update_<app>.

outdated_rust() {
    # Lines look like "stable-x86_64-unknown-linux-gnu - update available: 1.100.1 (...) -> 1.101.0 (...)".
    # rustup exits 100 when there are updates.
    local output code
    output=$(rustup check)
    code=$?
    (( code == 0 || code == 100 )) || return 1
    sed -nE 's/^(\S+) - update available ?: (\S+).* -> (\S+).*/\1\t\2\t\3/Ip' <<< "$output"
}
update_rust() { rustup update; }

outdated_uv() { report_outdated uv "$(uv --version | awk '{print $2}')" "$(github_latest astral-sh/uv)"; }
# Not the installer: it would also try to recreate the general venv
update_uv() { uv self update; }

outdated_fnm() {
    local lts
    report_outdated fnm "$(fnm --version | awk '{print $2}')" "$(github_latest Schniz/fnm)" || return 1
    lts=$(fnm ls-remote --lts | tail -1 | awk '{print $1}')
    [[ -n "$lts" ]] || return 1
    if ! fnm list | grep -qwF "$lts"; then
        printf 'node (LTS)\t%s\t%s\n' "$(fnm list | grep -oE 'v[0-9.]+' | sort -V | tail -1)" "$lts"
    fi
}

outdated_bitwarden() {
    local url latest
    url=$(curl -fsSLI --max-time 30 -o /dev/null -w '%{url_effective}' "https://bitwarden.com/download/?app=cli&platform=linux")
    latest=$(grep -oE 'linux-[0-9]+\.[0-9]+\.[0-9]+\.zip' <<< "$url" | head -1 | grep -oE '[0-9]+\.[0-9]+\.[0-9]+')
    report_outdated bitwarden-cli "$(bw --version 2>/dev/null)" "$latest"
}

outdated_neovim() {
    report_outdated neovim "$(nvim --version | sed -nE '1s/^NVIM v//p')" "$(github_latest neovim/neovim)"
}

outdated_claude() {
    report_outdated claude-code "$(claude --version | awk '{print $1}')" \
        "$(curl -fsSL --max-time 30 https://downloads.claude.ai/claude-code-releases/latest)"
}
update_claude() { claude update; }

outdated_antigravity() {
    local manifest="https://antigravity-cli-auto-updater-974169037036.us-central1.run.app/manifests"
    report_outdated antigravity "$(agy --version)" \
        "$(curl -fsSL --max-time 30 "${manifest}/linux_$(dpkg --print-architecture).json" | jq -r '.version // empty')"
}
update_antigravity() { agy update; }

outdated_skills() { outdated_git_clone skills "$SKILLS_DIR"; }
outdated_user_scripts() { outdated_git_clone user-scripts "$USER_SCRIPTS_DIR"; }
outdated_figlet_fonts() { outdated_git_clone figlet-fonts "$FIGLET_FONTS_DIR"; }

outdated_kitty() { report_outdated kitty "$(kitty --version | awk '{print $2}')" "$(github_latest kovidgoyal/kitty)"; }
# launch=n: don't open a kitty window afterwards
update_kitty() { curl -fsSL https://sw.kovidgoyal.net/kitty/installer.sh | sh /dev/stdin launch=n; }

outdated_obsidian() { report_outdated obsidian "$(deb_version obsidian)" "$(github_latest obsidianmd/obsidian-releases)"; }

outdated_vscode() {
    local installed
    installed=$(deb_version code)
    report_outdated vscode "${installed%%-*}" \
        "$(curl -fsSL --max-time 30 https://update.code.visualstudio.com/api/releases/stable | jq -r '.[0] // empty')"
}

outdated_proton_bridge() {
    report_outdated proton-bridge "$(deb_version protonmail-bridge)" \
        "$(curl -fsSL --max-time 30 https://proton.me/support/installing-bridge-linux-deb-file |
            grep -oP 'protonmail-bridge_\K[\d.]+-\d+(?=_amd64\.deb)' | head -1)"
}

outdated_ubooquity() {
    local url
    [[ -f "${BIN_DIR}/Ubooquity.jar" ]] || return 0
    url=$(curl -fsSLI --max-time 30 -o /dev/null -w "%{url_effective}" "http://vaemendis.net/ubooquity/service/download.php")
    # Installs from before encamp recorded the version count as version 0
    report_outdated ubooquity "$(cat "${STATE_DIR}/ubooquity-version" 2>/dev/null || echo 0)" \
        "$(grep -oP 'Ubooquity-\K[\d.]+(?=\.zip)' <<< "$url")"
}

# These come from apt repositories, which their installers set up
outdated_claude_desktop() { outdated_via_apt claude-desktop; }
update_claude_desktop() { update_via_apt claude-desktop; }
outdated_dotnet_runtime() { outdated_via_apt dotnet-runtime-10.0; }
update_dotnet_runtime() { update_via_apt dotnet-runtime-10.0; }
outdated_dotnet_sdk() { outdated_via_apt dotnet-sdk-10.0; }
update_dotnet_sdk() { update_via_apt dotnet-sdk-10.0; }
outdated_steam() { outdated_via_apt steam-launcher; }
update_steam() { update_via_apt steam-launcher; }
outdated_gcloud() { outdated_via_apt google-cloud-cli; }
update_gcloud() { update_via_apt google-cloud-cli; }
outdated_noctalia() { outdated_via_apt noctalia; }
update_noctalia() { update_via_apt noctalia; }
outdated_greetd() { outdated_via_apt greetd; }
update_greetd() { update_via_apt greetd; }
