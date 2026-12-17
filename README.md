# encamp

The tool I use to provision new Debian systems on my network and keep their user & system configs synchronized.

This is a personal project - read the contents before running these scripts on your machine.

## Contents

- [encamp](#encamp)
  - [Contents](#contents)
  - [Installation](#installation)
  - [Usage](#usage)
    - [encamp](#encamp-1)
      - [Examples](#examples)
    - [encamp guides](#encamp-guides)
    - [encamp sync](#encamp-sync)
    - [encamp status](#encamp-status)
      - [Examples](#examples-1)
  - [Documentation](#documentation)
    - [Project Documentation](#project-documentation)
    - [Guides](#guides)
  - [LLM Usage Disclosure](#llm-usage-disclosure)

## Installation

Run the bootstrap script on the target machine:

```sh
wget -qO- https://raw.githubusercontent.com/1npo/encamp/main/install.sh | bash
```

This clones the repository to `~/.local/share/encamp` and adds `encamp` to `~/.local/bin` as a symlink.

## Usage

### Commands

```
encamp <command> [args]
```

| Command | Description |
|---|---|
| `apply <target> [module]` | Set up this machine |
| `sync <push\|pull> [message]` | Sync the repository with its git remote |
| `status` | Show the version, applied targets and repository state |
| `guides [list\|<name>]` | Browse or read the guides |
| `secrets <command>` | Manage secrets |
| `help` | Show usage |

### encamp apply

```
encamp apply <target> [module]
```

**Targets** define the machine type:

| Target | Description |
|---|---|
| `base` | Common baseline for all machines |
| `desktop` | Machines with a graphical desktop environment |
| `headless-workstation` | Machines serving as workstations without a GUI |
| `lan-services` | Machines providing network services to the LAN |
| `iot-node` | Machines that are embedded or small IoT devices |

**Modules** select what to install:

| Module | Description |
|---|---|
| `all` | Installs everything (default) |
| `packages` | Installs applications (via curl or a package manager) |
| `config-user` | Installs user configurations (via stow) |
| `config-system` | Installs system configuration (per hostname) |
| `services` | Enables systemd user and system services |

#### Examples

Set up a fresh desktop machine:

```sh
encamp apply base
encamp apply desktop
```

Install desktop-specific packages only:

```sh
encamp apply desktop packages
```

Apply desktop-specific user configurations only:

```sh
encamp apply desktop config-user
```

### encamp secrets

Keeps every machine secret in one `pass` store encrypted to your GnuPG key, readable by CLI apps and systemd user services while gpg-agent holds the passphrase. See the [secrets guide](docs/guides/secrets.md).

```
encamp secrets <command>
```

| Command | Description |
|---|---|
| `init [--key <fingerprint>]` | Set up the key and the store, and unlock it |
| `unlock` | Cache the key's passphrase in gpg-agent (once after each reboot) |
| `status` | Show the key, whether the store is unlocked, and the store |

### encamp guides

Browse and read the Markdown guides in `docs/guides/` from the terminal. It needs `fzf` and `glow`, which the `base` target installs.

```
encamp guides [list|<name>]
```

| Command | Description |
|---|---|
| *(none)* | Open the browser: a fuzzy-searchable list with a rendered preview. Enter reads the guide in a pager |
| `list` | Print the guide names |
| `<name>` | Read one guide in the pager, e.g. `encamp guides secrets` |

In the browser, type to filter, `ctrl-/` toggles the preview, and `ctrl-d`/`ctrl-u` scroll it. Set `GLOW_STYLE` (default `dark`) to change the theme.

### encamp sync

Synchronizes user configurations with the git remote.

`encamp sync` connects over SSH using the `github-1npo` host alias, so each machine needs that entry in `~/.ssh/config` and its private key. Before each `pull` or `push`, it sets the repository's `origin` remote to `github-1npo:1npo/encamp.git`.

```
encamp sync <command> [message]
```

| Command | Description |
|---|---|
| `pull` | Pull latest changes from the remote and re-stow configurations |
| `push [message]` | Commit local changes, then push any unpushed commits to the remote |

`push` asks before it commits and again before it pushes. Press Enter to accept (`[Y/n]`); any other answer than `y` or `yes` skips that step, and so does closed input. If you skip the commit, it still offers to push earlier commits. Commit messages end with the machine's hostname, e.g. `updated zsh config (globule)`.

#### Examples

```sh
encamp sync pull
encamp sync push "updated zsh config"
```

### encamp status

Shows the version, whether the `encamp` command is installed, the repository path, branch, working tree state (with the number of uncommitted changes), how far it is ahead of or behind its upstream, and the targets applied on this machine.

Before comparing, `status` runs `git fetch`, which doesn't change your branch or files. It never prompts for a password or passphrase, and it gives up after about 10 seconds. If the fetch fails (for example, with no network, or with an SSH key that needs a passphrase and isn't loaded in your SSH agent), `status` still reports everything, and marks the upstream counts as `(fetch failed, may be out of date)`.

```
encamp status
```

## Documentation

### Project Documentation

See [docs/](docs/) for reference materials to help you understand and maintain this project.

| Document | Description |
|---|---|
| [Architecture](docs/architecture.md) | How `encamp` is structured and how its components work together |
| [Configs](docs/configs.md) | How user and system configurations are organized and managed |
| [Adding a new machine](docs/new-machine.md) | A checklist for onboarding a new host |

### Guides

See [docs/guides/](docs/guides/) for instructions on how to perform some manual setups.

- [GPG agent, pass, and keyring](docs/guides/gpg-agent-pass-keyring.md)
- [Niri with DankMaterialShell](docs/guides/niri-with-dmr.md)
- [Neovim plugins](docs/guides/nvim-plugins.md)
- [Secrets: pass and gpg-agent](docs/guides/secrets.md)
- [SSH agent](docs/guides/ssh-agent.md)
- [SSH keys: log in to a server from a new machine](docs/guides/ssh-keys.md)
- [tmux plugins](docs/guides/tmux-plugins.md)

## LLM Usage Disclosure

The tasks listed below were performed by or with the aid of a LLM (Claude Sonnet 4.6, Claude Code):

- Writing the first draft of this README.md
- Writing the first drafts of the project documentation
- Troubleshooting errors
- Writing the test suite
- Writing `docs/developers.md`
- Suggesting and implementing various best practice changes:
  - Reorganizing the project layout to reduce complexity and number of files needed
  - Implementing the following code using the conventions and style used in other modules:
    - `scripts/lib/install_services.sh`
    - `scripts/lib/install_configs.sh`
    - `scripts/lib/sync.sh`, `scripts/lib/status.sh`
    - `install.sh`
    - The following functions in `scripts/lib/install_app.sh`:
      - `install_obsidian`
      - `install_proton_bridge`
    - The method used in the header of all scripts to safely import the library scripts
    - The `run_step` function in `scripts/lib/utils.sh`
- Writing the secrets tooling and its guide (Claude Opus 5.5, Claude Code): `encamp secrets` (`scripts/lib/secrets.sh`), `tests/secrets.bats`, and `docs/guides/secrets.md`
