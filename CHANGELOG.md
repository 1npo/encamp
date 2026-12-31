# Changelog

All notable changes to this project will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).

## [Unreleased]

### Added

- `base` installs the Antigravity CLI (`agy`).
- `encamp updates` lists the installed packages that have updates, and `encamp updates apply` installs them.
- `encamp status changes` lists uncommitted changes.
- `headless-workstation` runs SonarQube as a system service on `diatom`.
- `lan-services` schedules Gmail and Google Calendar backups, and links the NAS backup config.

### Changed

- `base` now installs the Google Cloud CLI, instead of `lan-services`.
- `desktop` installs the NVIDIA driver from NVIDIA's apt repository and builds the latest Sway from source, because Debian's versions flicker.
- Neovim is built from the latest release instead of the development branch.
- `rclone.conf` is no longer tracked, so each machine keeps its own.
- `portal` uses its wireless interface at `192.168.1.9`, and `diatom` moves to `192.168.1.7`.

### Removed

- `lan-services` no longer installs goldman.

### Fixed

- `sync pull` and `sync push` work when both this machine and the remote have new commits.
- The `services` module leaves enabled and running units alone.
- Running the Google Cloud CLI install again no longer duplicates its apt repository.

## [0.15.1] - 2026-12-24

### Fixed

- `ssh-run-all` commands load `env.zsh`.

## [0.15.0] - 2026-12-24

### Added

- `ssh-run-all` runs a command on every machine.

## [0.14.0] - 2026-12-23

### Added

- `load-ssh-keys` zsh function.
- `desktop` installs the graphics and runtime libraries that Steam needs.
- User guide, developer guide and MIT license.

### Changed

- The `jev-gmail-labeler` config and service are renamed to `gmail-joy`.

### Fixed

- `config-system` lists the system files that differ and asks before it overwrites them.

## [0.13.1] - 2026-12-16

### Fixed

- `sync push` adds the hostname only to the default commit message, not to your own.

## [0.13.0] - 2026-12-16

### Added

- `sync push` commit messages include the hostname.

### Changed

- User scripts come from `1npo/scripts`, which replaces `1npo/gists`, and are cloned to `~/.local/bin/scripts`.
- `~/.claude` is no longer tracked.

### Removed

- The `goldman-listen` user service.

## [0.12.0] - 2026-12-06

### Added

- `base` installs the `xero/figlet-fonts` collection.

## [0.11.0] - 2026-12-05

### Added

- `base` installs Claude Code, and `desktop` installs Claude Desktop.

## [0.10.0] - 2026-12-02

### Added

- `base` installs `1npo/gists`.
- `lan-services` backs up the NAS every day.

## [0.9.0] - 2026-12-01

### Added

- `base` installs skills from `1npo/skills`.

## [0.8.0] - 2026-11-30

### Removed

- herdr and its config, from `headless-workstation`.

## [0.7.1] - 2026-11-30

### Removed

- The herdr `SessionStart` hook from the Claude Code settings.

## [0.7.0] - 2026-11-30

### Added

- Claude Code settings and status line are synced between machines.

## [0.6.5] - 2026-11-30

### Changed

- `status` output has an underlined `STATUS` heading.

## [0.6.4] - 2026-11-30

### Changed

- `status` separates labels from values with arrows.

## [0.6.3] - 2026-11-30

### Changed

- `status` aligns its values, with equals signs after the labels.

## [0.6.2] - 2026-11-30

### Added

- `base` installs `kitty-terminfo`.

### Fixed

- `status` fetches from the remote before it compares.
- `stargate` uses the right network interface name.

## [0.6.1] - 2026-11-30

### Added

- System configs for `stargate`.

### Fixed

- `sync push` pushes commits that weren't pushed yet, and asks before it commits and pushes.

## [0.6.0] - 2026-11-30

### Added

- `encamp apply`, `encamp sync`, `encamp status`, `encamp version` and `encamp help`.
- `encamp guides` lists and reads the setup guides, including a new SSH keys guide.
- Wallpapers and `glow`.

### Changed

- `sync` uses the `github-1npo` SSH identity.

### Removed

- **Breaking:** `encamp <target>` and `encamp-sync`. Use `encamp apply <target>` and `encamp sync`.

## [0.5.1] - 2026-11-30

### Fixed

- zsh loads the personal config after oh-my-zsh, so it overrides the defaults.

## [0.5.0] - 2026-11-30

### Added

- Noctalia config.
- `desktop` installs swaylock and dmenu.

### Changed

- zsh loads the personal config before oh-my-zsh.
- fuzzel uses the Berkeley Mono font.
- `diatom` moves to `192.168.1.200`.

## [0.4.2] - 2026-11-30

### Changed

- Neovim's `lazy-lock.json` is no longer tracked.

### Fixed

- `kitty.app` is on `PATH`.

## [0.4.1] - 2026-11-30

### Fixed

- zsh keeps the terminal's `TERM`.

## [0.4.0] - 2026-11-30

### Changed

- `desktop` installs greetd from apt and uses wlgreet as the greeter.

### Security

- Private Claude Code files are ignored by Git.

## [0.3.1] - 2026-11-29

### Fixed

- `base` no longer lists `gh` as a user config.

## [0.3.0] - 2026-11-29

### Added

- `base` installs the GitHub CLI (`gh`).

## [0.2.4] - 2026-11-29

### Fixed

- `config-system` skips hosts that have no system configs.

## [0.2.3] - 2026-11-29

### Fixed

- `desktop` installs Steam from Valve's package, which no longer conflicts with Debian's.

## [0.2.2] - 2026-11-29

### Fixed

- `desktop` installs `xdg-utils`, because `xdg-open` is not an apt package.

## [0.2.1] - 2026-11-29

### Fixed

- Installing pip packages creates the general venv if it is missing.

## [0.2.0] - 2026-11-29

### Added

- The `base`, `desktop`, `headless-workstation` and `lan-services` targets, with `packages`, `config-user`, `config-system` and `services` modules.
- `install.sh` sets up a new machine, even one without git, curl or sudo.
- `encamp-sync` pushes and pulls config changes.
- User configs linked with Stow, system configs for each host, and systemd services.
- `encamp secrets` sets up and unlocks a `pass` store.
- Setup guides.

### Security

- Shell history and SSH files in subfolders are ignored by Git.

## [0.1.0] - 2026-06-06

### Added

- First Bash version, which replaces the earlier Python one.
