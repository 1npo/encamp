#!/usr/bin/bash
#
# Defines user settings
#

TARGETS=(
    base
    desktop
    headless-workstation
    lan-services
)

# Remote used by encamp sync. The host is an alias from ~/.ssh/config, which selects the SSH identity.
SYNC_REMOTE_URL="github-1npo:1npo/encamp.git"

# Skills live in their own repo, cloned to ~/.agents/skills and exposed to Claude Code as ~/.claude/skills
SKILLS_REPO_URL="https://github.com/1npo/skills.git"
SKILLS_DIR="${HOME}/.agents/skills"
CLAUDE_SKILLS_LINK="${HOME}/.claude/skills"

# Assorted single-file scripts, cloned into ~/.local/bin/scripts. The scripts themselves live in its
# scripts/ folder, which configs/user/zsh adds to PATH.
USER_SCRIPTS_REPO_URL="https://github.com/1npo/scripts.git"
USER_SCRIPTS_DIR="${HOME}/.local/bin/scripts"

# Extra figlet fonts (Nancyj and many more), cloned to the directory the figlet alias in
# configs/user/zsh points at with -d
FIGLET_FONTS_REPO_URL="https://github.com/xero/figlet-fonts.git"
FIGLET_FONTS_DIR="${HOME}/.local/share/figlet"

# Branch of the NVIDIA driver to install from NVIDIA's apt repo. Sway needs 555 or later to render without flicker.
NVIDIA_DRIVER_BRANCH="595"

ARCH="x86_64"  # One of x86_64, arm64

BIN_DIR="${HOME}/.local/bin"
STATE_DIR="${HOME}/.local/state/encamp"
SHARE_DIR="${HOME}/.local/share/encamp"
CACHE_DIR="${HOME}/.cache/encamp"
mkdir -p "$BIN_DIR" "$STATE_DIR" "$SHARE_DIR" "$CACHE_DIR"

CREATE_GENERAL_VENV="true"
VENV_DIR="${HOME}/.venv"
VENV_PYTHON="${VENV_DIR}/bin/python"
