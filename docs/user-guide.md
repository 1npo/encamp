# User guide

How to install and use encamp. To change encamp itself, see the [developer guide](developer-guide.md).

## Contents

- [Overview](#overview)
- [Installation](#installation)
- [Getting started](#getting-started)
- [Usage by task](#usage-by-task)
  - [Set up a new machine](#set-up-a-new-machine)
  - [Re-run one module](#re-run-one-module)
  - [Share a config change between machines](#share-a-config-change-between-machines)
  - [Check a machine](#check-a-machine)
  - [Update installed software](#update-installed-software)
  - [Run a command on every machine](#run-a-command-on-every-machine)
  - [Read a setup guide](#read-a-setup-guide)
- [Command reference](#command-reference)
  - [encamp apply](#encamp-apply)
  - [encamp sync](#encamp-sync)
  - [encamp status](#encamp-status)
  - [encamp updates](#encamp-updates)
  - [encamp guides](#encamp-guides)
  - [encamp secrets](#encamp-secrets)
- [Targets](#targets)
- [Configuration](#configuration)
- [Secrets](#secrets)
- [Setup guides](#setup-guides)
- [Troubleshooting](#troubleshooting)
- [Limitations](#limitations)

## Overview

| Term | Meaning |
|---|---|
| **Target** | A type of machine: `base`, `desktop`, `headless-workstation` or `lan-services` |
| **Module** | One part of a target: `packages`, `config-user`, `config-system` or `services` |
| **User config** | A dotfile linked into your home directory with [GNU Stow](https://www.gnu.org/software/stow/) |
| **System config** | A file copied with `sudo` to a system path such as `/etc` |

`base` is the common baseline. The other targets add to it.

## Installation

You need Debian and an account that can use `sudo`.

```sh
wget -qO- https://raw.githubusercontent.com/1npo/encamp/main/install.sh | bash
```

The installer:

1. Installs `sudo`, `git` and `curl` if any is missing, after `apt update && apt upgrade`. It asks for the root password if `sudo` isn't there.
2. Clones the repository to `~/.local/share/encamp`, or pulls `main` if it's already cloned.
3. Links `~/.local/bin/encamp` to `scripts/main.sh`.

Put `~/.local/bin` on your `PATH`, then check the installed version:

```sh
encamp version
```

**Upgrade:** run `encamp sync pull` (needs [SSH access to the repository](#share-a-config-change-between-machines)), or run the installer again.

**Uninstall:** encamp has no uninstall command, and it doesn't remove packages or system configs.

> [!IMPORTANT]
> Stowed directories such as `~/.ssh` and `~/.gnupg` can be links into `~/.local/share/encamp`, so your private keys may be stored inside the repository. Deleting it then deletes them. Move those files out first.

1. Check which files in your home directory link into the repository: `ls -la ~ ~/.config`
2. Replace each link with a real copy of what you want to keep.
3. Remove the command and the clone:

   ```sh
   rm ~/.local/bin/encamp
   rm -rf ~/.local/share/encamp
   ```

## Getting started

These steps change nothing on your machine.

1. **List the commands.**

   ```sh
   encamp help
   ```

   You see the commands, targets and modules.

2. **Check the machine.**

   ```sh
   encamp status
   ```

   On a new install, `Targets` reads `none applied (run: encamp apply <target>)`. `status` runs `git fetch` to compare with the remote.

3. **See the guides.**

   ```sh
   encamp guides list
   ```

   You see one guide name per line.

To set up the machine, go on to [Set up a new machine](#set-up-a-new-machine).

## Usage by task

### Set up a new machine

1. [Install encamp](#installation).
2. Set the hostname if needed. System configs are chosen by hostname:

   ```sh
   sudo hostnamectl set-hostname <hostname>
   ```

3. If the machine needs its own system configs, [add them](developer-guide.md#add-a-system-config) first.
4. Read the script for each target you're about to apply, in [`scripts/targets/`](../scripts/targets/). It lists what gets installed.
5. Apply `base`, then the machine's target:

   ```sh
   encamp apply base
   encamp apply <target>
   ```

6. Complete any manual [setup guides](#setup-guides).

What to expect:

- `sudo` asks for your password, and some third-party installers ask questions of their own.
- Before starting a user service or timer that isn't running, a dialog asks `Start systemd service '<name>'?`. Answering no leaves it enabled but not started. A service that has a timer isn't offered, because starting it would run the job right away.
- `base` builds Neovim from source and `desktop` builds Sway, which takes a while.
- The first failing step stops the run. Fix the cause and run the same command again.

What can go wrong:

- **System configs overwrite files** on the machine without a backup. encamp lists the files that differ and asks `Overwrite them? [y/N]`. Answering anything but `y` or `yes` copies no system configs, and the run goes on. The files include `/etc/network/interfaces`, `/etc/hosts`, `/etc/resolv.conf` and `/etc/ssh/sshd_config`. The supplied `sshd_config` turns password logins off, so [add your SSH key](guides/ssh-keys.md) before you rely on SSH.
- **Stow doesn't replace existing files** such as a default `~/.zshrc`. Move them aside first. See [Troubleshooting](#troubleshooting).

### Re-run one module

```sh
encamp apply desktop packages       # install software only
encamp apply desktop config-user    # re-link dotfiles only
encamp apply base config-system     # copy system configs again
encamp apply lan-services services  # enable services only
```

Run `base config-user` before any `services` module: the unit files come from the `base` target's `systemd` package.

### Share a config change between machines

`sync` connects over SSH as `github-1npo`, so each machine needs a `github-1npo` entry in `~/.ssh/config` and its private key. The `ssh` config that `base` stows has the entry. `sync` sets the repository's `origin` to `github-1npo:1npo/encamp.git` every time.

1. Edit the files in `~/.local/share/encamp/configs/user/`, or the linked files in your home directory.
2. On that machine, commit and push:

   ```sh
   encamp sync push "Update zsh config"
   ```

   It lists the changes and asks before committing, then lists the commits and asks before pushing. Enter means yes. If another machine has pushed since your last sync, it pulls those commits in first.

3. On each other machine:

   ```sh
   encamp sync pull
   ```

   It pulls the remote commits, rebases any unpushed ones on top, and re-links the user configs for every applied target.

> [!IMPORTANT]
> `push` stages every change in the repository (`git add -A`). Check the list before you answer, so that no key or token gets committed.

`sync` doesn't apply system configs. Run `encamp apply <target> config-system` on each machine that needs them.

If local edits conflict with the pulled changes, `pull` keeps the remote version, puts your edits in a Git stash and reports the files.

### Check a machine

```sh
encamp status
```

See the [example output](../README.md#example-output).

To see which files are uncommitted:

```sh
encamp status changes
```

### Update installed software

```sh
encamp updates          # list what has an update
encamp updates apply    # list, ask, then install all of it
```

The list covers what the applied targets install, whether it comes from apt, cargo, uv or a vendor's installer:

```text
PACKAGE        INSTALLED      LATEST
uv             0.13.10        0.14.0
pandas         3.1.1          3.1.2
sway           1.10.1-2       1.12+wlroots0.20.3
nvidia-driver  550.163.01-2   595.112.13-1
```

Run `apply` in tmux if the list has `nvidia-driver` or `sway`, and reboot afterwards. See [NVIDIA drivers](guides/nvidia-drivers.md#upgrading).

It doesn't cover the rest of the system's packages. Use `sudo apt update && sudo apt upgrade` for those.

### Run a command on every machine

The zsh config that `base` stows has an `ssh-run-all` function:

```sh
ssh-run-all uptime
ssh-run-all 'df -h / | tail -1'    # quote pipes, redirects and variables
```

It runs the command on each machine in turn, over SSH except on the one you're on, and returns non-zero if any fails. Each command gets the `PATH` and environment from [`env.zsh`](../configs/user/zsh/.zsh/config/env.zsh), but not your aliases or functions. The list of machines is the `machines=(...)` line in [`functions.zsh`](../configs/user/zsh/.zsh/config/functions.zsh).

### Read a setup guide

```sh
encamp guides              # browse with fzf and a rendered preview
encamp guides secrets      # read one guide
```

## Command reference

| Command | Does |
|---|---|
| `encamp apply <target> [module]` | Set up this machine |
| `encamp sync <push\|pull> [message]` | Sync the repository with its remote |
| `encamp status [changes]` | Show the version, applied targets and repository state, or list uncommitted changes |
| `encamp updates [apply]` | List installed packages that have updates, or install the updates |
| `encamp guides [list\|<name>]` | Browse or read the guides |
| `encamp secrets <command>` | Manage secrets |
| `encamp help`, `-h`, `--help` | Show usage |
| `encamp version`, `-v`, `--version` | Show the version |

### encamp apply

```text
encamp apply <target> [module]
```

| Module | Does |
|---|---|
| `all` (default) | The four modules below, in this order |
| `packages` | Installs software with apt, cargo, uv or a vendor installer |
| `config-user` | Links the target's Stow packages into `$HOME` |
| `config-system` | Copies `_base` and `<hostname>` system configs, [asking before it overwrites](#set-up-a-new-machine). Does nothing if the host has no directory |
| `services` | Enables the target's user services that aren't enabled, asks before starting those that aren't running, and enables lingering |

`apply` records the target in `~/.local/state/encamp/targets` before it runs the module.

### encamp sync

| Command | Does |
|---|---|
| `push [message]` | Commit local changes, then push unpushed commits, asking before each. If the remote has new commits, rebase onto them first and re-link user configs. The default message is `Update config-user from <hostname> <date>` |
| `pull` | Pull from the remote, rebasing unpushed commits, and re-link user configs |

Only `y`, `yes` or Enter accept a question. Closed input declines it.

### encamp status

```text
encamp status [changes]
```

Without an argument, it prints:

| Line | Shows |
|---|---|
| `Version` | The encamp version |
| `Command` | The path of the `encamp` link, if installed |
| `Repository` | The clone's path |
| `Branch` | The current branch |
| `Working tree` | `clean`, or the number of uncommitted changes |
| `Upstream` | Commits ahead and behind |
| `Targets` | The targets applied on this machine |

`status` runs `git fetch`, which changes no branch or file. It never prompts, and gives up after about 10 seconds. If the fetch fails, the counts are marked `(fetch failed, may be out of date)`.

`encamp status changes` lists the uncommitted changes in `~/.local/share/encamp`, in the [short format of `git status`](https://git-scm.com/docs/git-status#_short_format). It doesn't fetch. For example:

```text
 M configs/user/zsh/.zshrc
?? configs/user/foo/
```

With nothing to list, it prints `===> Nothing to commit, working tree clean`.

### encamp updates

| Command | Does |
|---|---|
| *(none)* | List the updates for every applied target. Needs no `sudo`, and installs nothing |
| `apply` | List the updates, ask, then install them all. A failed update doesn't stop the others |

Only `y`, `yes` or Enter accept the question. Software that a target lists but isn't installed is named, not installed. The exit status is 1 if a check or an update failed.

### encamp guides

| Argument | Does |
|---|---|
| *(none)* | Browse with [fzf](https://github.com/junegunn/fzf) and [glow](https://github.com/charmbracelet/glow) |
| `list` | Print the guide names |
| `<name>` | Read one guide with glow, or your pager if glow is missing |

In the browser, type to filter, press `ctrl-/` to toggle the preview, and `ctrl-d`/`ctrl-u` to scroll it.

### encamp secrets

| Command | Does |
|---|---|
| `init [--key <fingerprint>]` | Set up the GnuPG key and `pass` store, and unlock it |
| `unlock` | Cache the key's passphrase in gpg-agent (after each reboot) |
| `status` | Show the key, lock state and store |

See the [secrets guide](guides/secrets.md).

## Targets

Each script in [`scripts/targets/`](../scripts/targets/) is the full list of what it installs.

| Target | Packages | User configs | Services |
|---|---|---|---|
| `base` | Command-line tools, Rust, uv, Python libraries, Node (fnm), Bitwarden CLI, Google Cloud CLI, Neovim, Claude Code, Antigravity CLI (`agy`), skills, scripts, figlet fonts | Git, zsh, Neovim, tmux, SSH, GnuPG and other shell tools | `ssh-agent` |
| `desktop` | The latest Sway (built from source), wlgreet, kitty, VS Code, Steam, Obsidian, Claude Desktop, Noctalia, NVIDIA drivers (if there is an NVIDIA GPU), greetd | DankMaterialShell, fuzzel, kitty, niri, irssi, Sway, Noctalia | None |
| `headless-workstation` | irssi, rtorrent, .NET runtime and SDK | irssi | `cmg-util` and its timer; on `diatom`, the `sonarqube` system service |
| `lan-services` | PostgreSQL, nginx, restic, pypiserver, Proton Mail Bridge, Ubooquity | cannalerts, gmail-joy, goldman, and the NAS, Gmail and Google Calendar backups | Ubooquity, Proton Mail Bridge and its forwarder, gmail-joy, cannalerts, and the NAS, Gmail and Google Calendar backups |

Some services need things encamp doesn't set up:

| Service | Needs |
|---|---|
| `cmg-util` | A checkout of the project at `/home/nick/dev/projects/cmg-util` |
| `sonarqube` | One run of [`sonarqube.sh`](https://github.com/1npo/scripts/blob/main/scripts/sonarqube.sh), which installs Docker and writes `/etc/sonarqube` |
| `gmail-joy` | `~/.local/bin/gmail-joy` and `~/.config/gmail-joy/env` |
| `cannalerts` | `~/.local/bin/cannalerts` |
| `protonmail-bridge` | A signed-in Proton account |
| `socat-protonmail-bridge` | The host address `192.168.1.5` |
| `backup-nas` | The `pass` entries named in `~/.config/backup-nas/config.toml`, and an SSH key loaded in the agent |
| `backup-gmail`, `backup-gcal` | A config, a Google sign-in and an unlocked GPG key: see [Gmail and Google Calendar backups](https://github.com/1npo/scripts/blob/main/docs/google-backups.md) |

`sonarqube` serves `http://diatom:9000` to the LAN over plain HTTP. To set it up on `diatom`:

```sh
~/.local/bin/scripts/scripts/sonarqube.sh   # then log in as admin/admin and change the password
encamp apply headless-workstation config-system
encamp apply headless-workstation services
sudo systemctl start sonarqube
```

`services` enables system services but doesn't start them.

## Configuration

Settings are in [`scripts/settings.sh`](../scripts/settings.sh). Edit the file to change them; environment variables don't override them.

| Variable | Default | Purpose |
|---|---|---|
| `TARGETS` | the four targets | Valid target names |
| `SYNC_REMOTE_URL` | `github-1npo:1npo/encamp.git` | Remote used by `sync` |
| `SKILLS_REPO_URL`, `SKILLS_DIR`, `CLAUDE_SKILLS_LINK` | `1npo/skills`, `~/.agents/skills`, `~/.claude/skills` | Claude Code skills |
| `USER_SCRIPTS_REPO_URL`, `USER_SCRIPTS_DIR` | `1npo/scripts`, `~/.local/bin/scripts` | Standalone scripts |
| `FIGLET_FONTS_REPO_URL`, `FIGLET_FONTS_DIR` | `xero/figlet-fonts`, `~/.local/share/figlet` | Extra figlet fonts |
| `NVIDIA_DRIVER_BRANCH` | `595` | Branch of the [NVIDIA driver](guides/nvidia-drivers.md) to install |
| `ARCH` | `x86_64` | Names the Neovim package file |
| `BIN_DIR` | `~/.local/bin` | Where commands go |
| `SHARE_DIR` | `~/.local/share/encamp` | The clone encamp works from |
| `STATE_DIR` | `~/.local/state/encamp` | Record of applied targets |
| `CACHE_DIR` | `~/.cache/encamp` | Downloads and builds |
| `CREATE_GENERAL_VENV` | `true` | Create a general Python environment when uv is installed |
| `VENV_DIR` | `~/.venv` | Its location |

`GLOW_STYLE` (environment variable, default `dark`) sets the theme for `encamp guides`.

## Secrets

The repository holds no secrets. Keep them in the `pass` store that [`encamp secrets`](#encamp-secrets) sets up, and see the [secrets guide](guides/secrets.md). Configs name `pass` entries instead of holding values.

## Setup guides

Manual steps that encamp doesn't automate, or background on what it does. Read them on GitHub or with `encamp guides`.

- [Secrets: pass and gpg-agent](guides/secrets.md)
- [Keep a pass store in Git](guides/pass-git.md)
- [Python keyring with pass](guides/gpg-agent-pass-keyring.md)
- [SSH agent](guides/ssh-agent.md)
- [SSH keys: log in to a server from a new machine](guides/ssh-keys.md)
- [NVIDIA drivers](guides/nvidia-drivers.md)
- [Niri with DankMaterialShell](guides/niri-with-dmr.md)
- [Forward Proton Mail Bridge to another host](guides/socat-protonmail-bridge.md)

## Troubleshooting

| Message or symptom | Cause and fix |
|---|---|
| `encamp: command not found` | `~/.local/bin` isn't on your `PATH`. |
| `Error: 'encamp apply' needs a target. Must be one of: ...` | Add a target: `encamp apply base`. |
| `Error: invalid target '<name>'. Must be one of: ...` | Use a listed target. |
| `WARNING! stowing <package> would cause conflicts:` | A real file is where a link should go. Move it aside and re-run `config-user`. The run can still end successfully, so scroll back to check. |
| `Error: no system configs found for host '<host>' in ..., skipping.` | Not a failure. Nothing is copied, not even `_base`. To get system configs, [add a directory for the host](developer-guide.md#add-a-system-config). |
| `Skipping <step>: '<command>' is already in $PATH` | Not a failure. The software is already installed. |
| `Error: <step> failed with exit code <n>` | Read the output above it, fix the cause and re-run. |
| `Error: service definition not found: ...` | Run `encamp apply base config-user` and the target's `config-user` first. |
| `Error: git fetch failed` | Check the network and the `github-1npo` SSH entry and key. |
| `Error: could not rebase the unpushed commits in ...` | Your commits and the remote's change the same lines. Nothing was changed. Run the `git rebase` command it prints, resolve the conflicts, then run again. |
| `... has unresolved merge conflicts. ...` | Resolve them in `~/.local/share/encamp`, then run again. |
| `Error: 'encamp guides' needs fzf and glow. ...` | Run `encamp apply base packages`. |
| `<name>: the check failed` in `encamp updates` | The version lookup failed. Read the lines below it. It is often the network, or a vendor changed a page. |

encamp writes no log file; read the terminal output. For services, use `journalctl --user -u <name>`.

## Limitations

- Only Debian is supported. The NVIDIA step expects Debian trixie.
- Several installers download `amd64` or `x86_64` builds, whatever `ARCH` says.
- `sync pull` updates user configs only.
- System configs are copied one way. Changes made on the machine are overwritten if you accept the next `config-system` prompt, unless you copy them into the repository first.
- Some units and the zsh config hard-code `/home/nick` or user ID 1000.
- The Proton Mail Bridge download scrapes a web page and can break when the page changes.
