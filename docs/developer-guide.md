# Developer guide

How to maintain encamp. To use it, see the [user guide](user-guide.md).

## Contents

- [Overview](#overview)
- [Getting started](#getting-started)
- [Repository layout](#repository-layout)
- [Architecture](#architecture)
- [How to make changes](#how-to-make-changes)
  - [Add a package](#add-a-package)
  - [Add a user config](#add-a-user-config)
  - [Add a system config](#add-a-system-config)
  - [Add a user service](#add-a-user-service)
  - [Add a target](#add-a-target)
  - [Add a command](#add-a-command)
- [Testing](#testing)
- [Code conventions](#code-conventions)
- [Build and release](#build-and-release)
- [Debugging](#debugging)
- [Gotchas](#gotchas)
- [LLM prompts](#llm-prompts)

## Overview

encamp is a set of Bash scripts that provision Debian machines and keep their configs in step. It uses [GNU Stow](https://www.gnu.org/software/stow/) for dotfiles, systemd for services and [Bats](https://bats-core.readthedocs.io/) for tests.

## Getting started

You need Bash, Git, Stow and Bats 1.11 or later (`sudo apt install bats`).

```sh
git clone https://github.com/1npo/encamp.git
cd encamp
bats tests
bash scripts/main.sh help
```

See [Testing](#testing) for tests that fail today.

> [!IMPORTANT]
> A dev clone's scripts still work on `~/.local/share/encamp` (`SHARE_DIR`): `apply`, `sync` and `status` read configs and Git state from there, not from your checkout. Don't run `apply` to try a change; use the tests.

## Repository layout

```text
install.sh               bootstrap: clone and link the command
VERSION                  version string
scripts/
  main.sh                entry point and argument checks
  settings.sh            paths, repository URLs, target list
  lib/                   one file per concern
  targets/               one script per target
configs/
  user/<package>/        Stow packages, mirroring $HOME
  system/_base/          system files for hosts that have a directory
  system/<hostname>/     system files for one host
docs/                    user guide, developer guide, setup guides
tests/                   Bats tests and test_helper.bash
```

## Architecture

```mermaid
flowchart LR
    user([You]) --> main[scripts/main.sh]
    boot[install.sh] -- "clone, link" --> repo[("~/.local/share/encamp")]
    main --> cmds["lib/sync.sh, status.sh,<br/>guides.sh, secrets.sh"]
    main --> target["targets/&lt;target&gt;.sh"]
    target --> libs["lib/install_*.sh"]
    libs --> repo
    libs --> sys["apt, /etc, systemd"]
    cmds --> remote[("Git remote")]
    cmds --> store[("gpg-agent, pass")]
```

### The target interface

A target script defines four functions, and `main.sh` calls the one that matches the module:

| Function | Module | Calls |
|---|---|---|
| `packages` | `packages` | `install_via_*` and `install_*` |
| `config_user` | `config-user` | `install_user_configs` |
| `config_system` | `config-system` | `install_system_configs` |
| `services` | `services` | `install_user_services` |

All four must exist, because `all` calls each. `config_user` must be safe to call on its own: `sync pull` sources the target and calls only that.

### Steps

`run_step <function> <check_command> [args...]` in [`lib/utils.sh`](../scripts/lib/utils.sh) runs one install step. If `check_command` is on `PATH`, it skips the step; pass `""` to always run it. A non-zero exit stops encamp.

### Where code goes

| File | Holds |
|---|---|
| `lib/install_via.sh` | Installs through a package manager |
| `lib/install_app.sh` | One `install_<app>` function per application |
| `lib/install_configs.sh` | Stow and system file copies |
| `lib/install_services.sh` | systemd units |
| `lib/<command>.sh` | One command's logic and usage text |
| `targets/*.sh` | Lists of what to install. No install logic |

### Command dispatch

`main.sh` sources `settings.sh` and `lib/utils.sh`, then:

- runs `help`, `version`, `guides`, `sync` and `status` before the startup banner, because they're interactive or their output is read directly
- runs `secrets` and `apply` after it

### State and external systems

| What | Used by | Notes |
|---|---|---|
| `~/.local/state/encamp/targets` | `apply` writes; `sync pull` and `status` read | One target per line |
| Git remote | `sync`, `status` | SSH alias `github-1npo` |
| [1npo/skills](https://github.com/1npo/skills) | `install_skills` | Skills are edited there, not here |
| [1npo/scripts](https://github.com/1npo/scripts) | `install_user_scripts` | On `PATH` through the `zsh` package; the NAS backup runs from it |
| [xero/figlet-fonts](https://github.com/xero/figlet-fonts) | `install_figlet_fonts` | Used by the zsh login banner |
| 1npo/goldman (private) | `install_goldman` | Installed as a uv tool |
| `pass` and gpg-agent | `secrets` | See the [secrets guide](guides/secrets.md) |

### Design decisions

- **User configs are linked, system configs are copied.** Editing a dotfile edits the repository. System files need `sudo`, and changes made to them on a machine don't come back.
- **`sync` points `origin` at an SSH alias.** `install.sh` clones over HTTPS, which works before SSH is set up.
- **`sync pull` stashes instead of using `git pull --autostash`.** Autostash exits 0 even when it leaves conflict markers, and these files are live configs.
- **`~/.claude` and skills aren't tracked.** Claude Code rewrites its own settings, which left every machine with uncommitted changes. On machines set up earlier, `~/.claude` still links into the ignored `configs/user/claude/`.

## How to make changes

### Add a package

1. For apt, cargo or pip, add the name to the list in the target's `packages()`.
2. Otherwise, write `install_<app>` in `scripts/lib/install_app.sh` (copy `install_figlet_fonts` or `install_claude_desktop`) and add `run_step install_<app> <command>` to the target. Return non-zero on failure.
3. Add a test in `tests/` with mocked commands (copy `tests/install_claude.bats`).
4. Update [Targets](user-guide.md#targets).

### Add a user config

1. Put the files in `configs/user/<package>/`, mirroring their paths under `$HOME`.
2. For a new package, add its name to `CONFIGS` in the target's `config_user()`.
3. Check `git status` for keys, tokens or state, and add them to `.gitignore`.

### Add a system config

1. Create `configs/system/<hostname>/` (`hostname -s`).
2. Add files under their full path from `/`: `configs/system/<hostname>/etc/foo.conf` becomes `/etc/foo.conf`.
3. On that host, run `encamp apply <target> config-system`.

`_base` is copied first and the host's files overwrite it. Neither is copied to a host without its own directory.

For greetd, `etc/greetd/config.toml` sets the greeter and `etc/greetd/wlgreet.toml` the session it starts (see `configs/system/stargate`).

### Add a user service

1. Put the unit in `configs/user/systemd/.config/systemd/user/`.
2. Add its name to `USER_SERVICES` in the target's `services()`. For a timer, list the service and the timer.
3. A missing unit file stops the step, so keep the name exact.
4. Update [Targets](user-guide.md#targets), including anything the service needs.

`install_system_services` exists, but no target calls it.

### Add a target

1. Create `scripts/targets/<name>.sh` with the four functions. Copy `headless-workstation.sh`.
2. Add `<name>` to `TARGETS` in `scripts/settings.sh`.
3. Add its configs and services as above.
4. Update the target tables in the [user guide](user-guide.md#targets).

### Add a command

1. Create `scripts/lib/<command>.sh` with `<command>_main` and a usage function. Copy `status.sh`.
2. Dispatch it in `scripts/main.sh`, and add it to `usage()` and the unknown command message.
3. Add `tests/<command>.bats`.
4. Update the [command reference](user-guide.md#command-reference) and the README table.

### Rename or remove

Search the repository for the old name. A renamed target stays in each machine's `targets` file, and `sync pull` then fails to source it. A renamed user service stays enabled on machines that have it.

## Testing

```sh
bats tests                              # everything
bats tests/status.bats                  # one file
bats tests/status.bats -f "arguments"   # tests whose name matches
```

To add a test, put a `@test` block in the file for that script, call `setup_mock_env` in `setup` and `teardown_mock_env` in `teardown`, and fake every command that touches the system. Call a function that may `exit` through `run bash -c "source ...; <function>"`.

`tests/test_helper.bash` provides a temporary `HOME` (`setup_mock_env`), fake commands that log their arguments (`make_mock_cmd`), `sudo` fakes and `assert_mock_called`. Name a file after the command or function it covers.

**Note (2026-12-23):** four tests fail, two in `install_claude.bats` and two in `install_nvidia.bats`. In the first Claude Desktop failure, the no-op `sudo` fake logs `sudo curl` without running the `curl` fake, so the assertion on `curl` can't match. The others haven't been diagnosed.

Not covered: real installs, downloads, service startup and the target lists. Check those by applying the target on a machine or VM you can rebuild. There's no coverage tool.

`tests/guides.bats` expects guides named `secrets` and `ssh-agent`.

## Code conventions

Nothing enforces these: there's no linter or formatter configuration.

- Start scripts with `#!/usr/bin/bash` and a comment saying what the file is.
- Indent with four spaces.
- Load libraries through the `_import` function pattern.
- Print messages with `log`, and start failures with `Error:`.
- Run privileged commands with `sudo` on the single command.
- When you pin a signing key, check its fingerprint before trusting it (see `install_claude_desktop`).

## Build and release

There's nothing to build and no CI. Machines get changes from `main` with `encamp sync pull`.

The version is in `VERSION`, in `MAJOR.MINOR.PATCH` form. A release is a `chore/release-X.Y.Z` branch that changes it, merged into `main` with `--no-ff` and pushed.

## Debugging

- Trace a command: `bash -x scripts/main.sh status`
- Run one module: `encamp apply <target> <module>`
- Read service logs: `journalctl --user -u <name>`
- See what Stow would do: `stow --dir ~/.local/share/encamp/configs/user --target ~ --restow --simulate --verbose <package>`

## Gotchas

- **`config-user` hides Stow failures.** `install_user_configs` returns the last package's status only.
- **`apply` records the target first.** A failed or partial run still adds it to the `targets` file. Delete the line to undo.
- **Stow can link a whole directory.** New files a program writes there, including keys, land in the repository. `.gitignore` covers the known ones.
- **`run_step` with no check command** (`run_step install_system_configs`) passes the function its own name as an argument. It works because those functions ignore arguments.
- **`ubooquity`, `gcloud` and `goldman` run every time**, since they have no check command.
- **Empty `USER_SERVICES`** returns early, so `desktop` doesn't enable lingering by itself.

## LLM prompts

These prompts haven't been tried as written.

```text
Read AGENTS.md, README.md and docs/developer-guide.md. A test is failing: <paste output>.
Find the cause and say whether the script or the test is wrong before changing anything.
`bats tests/<file>.bats` must pass.
```

```text
Read AGENTS.md and docs/developer-guide.md, including "How to make changes".
Add <feature> in the style of the existing scripts, with tests and doc updates.
Don't run `encamp apply` on this machine. `bats tests` must show no new failures.
```

```text
Read docs/developer-guide.md. Review the diff against main for unsafe sudo use,
unverified downloads, secrets in configs/, and docs that are now out of date.
```
