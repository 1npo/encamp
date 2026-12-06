# Configs

## Content

- [Configs](#configs)
  - [Content](#content)
  - [Overview](#overview)
  - [User configurations](#user-configurations)
    - [Adding or modifying user configurations](#adding-or-modifying-user-configurations)
  - [System configurations](#system-configurations)
    - [Adding system configurations for a new host](#adding-system-configurations-for-a-new-host)
    - [Important note](#important-note)
  - [Synchronizing configurations across machines](#synchronizing-configurations-across-machines)

## Overview

Configuration files are split into two categories: **user configs** and **system configs**.

They're stored in `configs/user/` and `configs/system/` respectively.

## User configurations

**Location:** `configs/user/`

User configs are dotfiles managed with [GNU Stow](https://www.gnu.org/software/stow/). Each subdirectory is a stow package, and its contents mirror the structure relative to `$HOME`. For example, `stow` will symlink `configs/user/git/.gitconfig` to `~/.gitconfig`.

Each target's `config_user` function lists which packages to stow for that machine type. Running `encamp apply <target> config-user` calls `stow --restow` on each package idempotently, which updates the symlinks to reflect the current state of the repo.

`~/.claude` is a single symlink to the `claude` package's `.claude/`, so Claude Code stores its credentials, chat history, and other private files inside the repo. `.gitignore` ignores everything there except `settings.json` and `statusline-command.sh`.

Skills are not part of this repo. The `base` target's `packages` module clones [1npo/skills](https://github.com/1npo/skills) into `~/.agents/skills` and symlinks `~/.claude/skills` to it. Edit and commit skills in that clone. The installer refuses to replace a real `~/.claude/skills` directory, so move it aside first.

Gists are not part of this repo either. The `base` target's `packages` module clones [1npo/gists](https://github.com/1npo/gists) into `~/.local/bin/gists`, or fast-forwards an existing clone, and the `zsh` package puts its `gists/` folder (`~/.local/bin/gists/gists`) on `PATH`. The `lan-services` target's `nas-backup` timer runs `nas_backup.py` from there, with its config in the `nas-backup` package. That config only names `pass` entries, so it holds no secrets.

Extra figlet fonts are not part of this repo either. The `base` target's `packages` module clones [xero/figlet-fonts](https://github.com/xero/figlet-fonts) into `~/.local/share/figlet`, or fast-forwards an existing clone. The `zsh` package's `figlet` alias passes that directory with `-d`, and `.zlogin` uses its `Nancyj` font for the login banner.

If `~/.claude` already exists as a directory, Stow links the package's files inside it instead. It won't replace an existing regular file: if the machine has its own `~/.claude/settings.json` or `~/.claude/statusline-command.sh`, move it aside before re-stowing the `claude` package.

Stow creates this single symlink only if `~/.claude` doesn't exist yet. On a new machine, run `config-user` before starting Claude Code.

### Adding or modifying user configurations

1. Add or edit files inside the appropriate package directory under `configs/user/`
2. If adding a new package:
   1. Create the directory and populate it with files mirroring their target paths relative to `$HOME`
   2. Add the new package name to the `config_user` function in the relevant target script(s)
3. Run `encamp sync push` to commit and push the change

## System configurations

**Location:** `configs/system/`

System configs are plain files that get copied (with `sudo`) to their absolute paths on the filesystem. Unlike user configs, stow is not used here.

The directory structure mirrors the filesystem root. For example, `configs/system/portal/etc/network/interfaces` gets copied to `/etc/network/interfaces` on the host named `portal`.

There are two layers:

| Directory | Applied to |
|---|---|
| `configs/system/_base/` | Installed on every host, regardless of hostname |
| `configs/system/<hostname>/` | Installed only the host with this hostname |

The `_base` layer is applied first, then the host-specific layer overwrites any overlapping files.

### Adding system configurations for a new host

1. Create `configs/system/<hostname>/`
2. Add files using the full path structure relative to `/`
    - For example, to manage `/etc/foo/bar.conf`, create `configs/system/<hostname>/etc/foo/bar.conf`
3. Run `encamp apply <target> config-system` on that host to apply the changes

### Important note

Unlike user configurations, system configurations are copied, not symlinked.

Files that already exist on the machine at the same path(s) defined in `configs/system/` will be overwritten by the files in `configs/system/`.

Changes made to these files on the machine will not be reflected back into the repo automatically.

If you change these files on the machine, you must also apply those changes to the corresponding files in `configs/system/`.

Once you've applied the changes to `configs/system/`, use `encamp sync` to keep the repo up to date on the remote and each machine in the fleet.

## Greeter configuration

greetd's configuration is a system config like any other: `configs/system/<hostname>/etc/greetd/config.toml` runs `wlgreet` as the greeter, and `configs/system/stargate/etc/greetd/wlgreet.toml` sets the session it starts. `encamp apply desktop config-system` copies them to `/etc/greetd/`. `install_greetd` only installs the package and enables the service.

## Synchronizing configurations across machines

`encamp sync` doesn't synchronize system configurations. See the [important note](#important-note) above for more information.

`encamp sync` synchronizes user configurations across machines with git and stow. It sets `origin` to `github-1npo:1npo/encamp.git` before each command, so it authenticates with the `github-1npo` identity in `~/.ssh/config`. The machine needs that entry and its private key.

- `encamp sync push [message]` does the following:
  1. If there are uncommitted changes, lists them and asks to commit. On yes, stages all of them and commits with the given message (or a default timestamped message)
  2. If the branch is ahead of its upstream (as of the last fetch), lists the unpushed commits and asks to push them

- `encamp sync pull` does the following:
  1. Pulls from the remote
  2. Re-stows all user config packages for each target recorded in `~/.local/state/encamp/targets`



