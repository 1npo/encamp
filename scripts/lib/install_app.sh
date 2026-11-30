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

install_herdr() {
    curl -fsSL https://herdr.dev/install.sh | sh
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
    cargo install --git https://github.com/kennylevinsen/greetd.git greetd agreety
    sudo useradd -M -G video greeter
    sudo chmod -R go+r /etc/greetd
    sudo systemctl enable --now greetd

    # If we don't do this, the greetd will start its own audio stack before it's ready, because we have linger turned on.
    sudo -u _greetd mkdir -p /var/lib/greetd/.config/systemd/user
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/pipewire.service
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/pipewire.socket
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/pipewire-pulse.service
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/pipewire-pulse.socket
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/wireplumber.service
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/filter-chain.service
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/pulseaudio.service
    sudo -u _greetd ln -sf /dev/null /var/lib/greetd/.config/systemd/user/pulseaudio.socket
    sudo -u _greetd ls -l /var/lib/greetd/.config/systemd/user
}
