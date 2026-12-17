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
    # Clones the skills repo into SKILLS_DIR and points ~/.claude/skills at it.
    # Never replaces a real ~/.claude/skills: that would hide or destroy skills already there.
    if [ -d "${SKILLS_DIR}/.git" ]; then
        log "Updating skills in ${SKILLS_DIR}..."
        git -C "${SKILLS_DIR}" pull --ff-only || return 1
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
    cd "$CACHE_DIR"
    git clone https://github.com/neovim/neovim
    cd neovim
    make CMAKE_BUILD_TYPE=RelWithDebInfo
    if [[ -n "$1" ]]; then
        cd build
        cpack -G DEB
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
    # Ensure we can write files to a real directory that won't be tracked in VC
    mkdir -p ~/.config/ubooquity
)

install_dms() (
    curl -fsSL https://install.danklinux.com | sh
)

install_gcloud() (
    sudo apt update
    sudo apt upgrade
    sudo apt install ca-certificates gnupg curl
    curl https://packages.cloud.google.com/apt/doc/apt-key.gpg | sudo gpg --dearmor -o /usr/share/keyrings/cloud.google.gpg
    echo "deb [signed-by=/usr/share/keyrings/cloud.google.gpg] https://packages.cloud.google.com/apt cloud-sdk main" | sudo tee -a /etc/apt/sources.list.d/google-cloud-sdk.list
    sudo apt-get update && sudo apt-get install google-cloud-cli
    gcloud --version
)

install_goldman() (
    # Installs goldman as a uv tool (~/.local/bin/goldman), which is where its systemd units expect it.
    # Re-running pulls the latest checkout and reinstalls.
    local repo_url="git@github.com:1npo/goldman.git"
    local src_dir="${SHARE_DIR}/goldman"

    command -v uv &>/dev/null || { log "Error: uv is required to install goldman"; return 1; }

    if [[ -d "${src_dir}/.git" ]]; then
        git -C "$src_dir" pull --ff-only
    else
        git clone "$repo_url" "$src_dir"
    fi
    cd "$src_dir"
    uv tool install --reinstall .
    goldman --version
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

install_nvidia_drivers() {
    # Installs Debian's packaged proprietary NVIDIA driver (DKMS) in place of nouveau, which crashes Sway
    # on this hardware. See docs/guides/nvidia-drivers.md. A reboot is needed before the driver loads.
    #
    # Trust comes from Debian's archive keys, which apt checks on every 'apt update'. Before relying on them,
    # confirm the installed keyring matches the fingerprints Debian publishes at
    # https://ftp-master.debian.org/keys.html
    local keyring_dir="/usr/share/keyrings"
    local -A key_fingerprints=(
        [debian-archive-trixie-automatic.pgp]="04B54C3CDCA79751B16BC6B5225629DF75B188BD"
        [debian-archive-trixie-security-automatic.pgp]="5E04A1E3223A19A20706E20F9904613D4CCE68C6"
        [debian-archive-trixie-stable.pgp]="41587F7DB8C774BCCF131416762F67A0B2C39DE4"
    )
    local key fpr

    dpkg -V debian-archive-keyring || { log "Error: debian-archive-keyring has been modified"; return 1; }
    for key in "${!key_fingerprints[@]}"; do
        if ! gpg --show-keys --with-colons "${keyring_dir}/${key}" | awk -F: '$1 == "fpr" {print $10}' |
            grep -qx "${key_fingerprints[$key]}"; then
            log "Error: ${keyring_dir}/${key} does not contain Debian's published fingerprint ${key_fingerprints[$key]}"
            return 1
        fi
    done

    # Enable contrib and non-free, which is where nvidia-driver lives (non-free-firmware does not include it)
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

    # A failed signature check makes apt update exit nonzero (NO_PUBKEY, EXPKEYSIG, not signed)
    sudo apt-get update || { log "Error: apt update failed. Do not continue if it reported a signature problem"; return 1; }
    install_via_apt linux-headers-amd64 nvidia-driver firmware-misc-nonfree || return 1

    # nvidia-drm modesetting is a system config (configs/system/<host>/etc/modprobe.d), applied by config-system.
    # Debian's package already blacklists nouveau and rebuilds the initramfs for it.
    dkms status
    log "NVIDIA driver installed. Run the config-system module too, then reboot and run 'nvidia-smi' to verify."
    log "Sway needs --unsupported-gpu with this driver: see 'encamp guides nvidia-drivers'."
}
