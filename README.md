# encamp

encamp sets up new Debian machines and keeps their configs in sync: it installs packages, deploys user and system configuration, and enables systemd services from one Git repository.

## Contents

- [Example output](#example-output)
- [Usage](#usage)
- [Install](#install)
- [Documentation](#documentation)
- [License](#license)

## Example output

`encamp status` shows what is set up on a machine:

```text
STATUS
Version      -> encamp v0.15.1
Command      -> /home/user/.local/bin/encamp
Repository   -> /home/user/.local/share/encamp
Branch       -> main
Working tree -> clean
Upstream     -> 0 ahead, 0 behind
Targets      -> base, headless-workstation
```

## Usage

A **target** is a type of machine, such as `desktop`. Apply `base` first, then the target for the machine ([install encamp](#install) before this):

```sh
encamp apply base
encamp apply desktop
```

`apply` installs software with `sudo`, links dotfiles into your home directory with `stow`, and copies system files to `/etc` when applying system configs.

| Command | Does |
|---|---|
| `encamp apply <target> [module]` | Set up this machine |
| `encamp sync <push\|pull>` | Sync configs with the Git remote |
| `encamp status [changes]` | Show the version, applied targets and repository state, or list uncommitted changes |
| `encamp updates [apply]` | List installed packages that have updates, or install the updates |
| `encamp guides [list\|<name>]` | Browse or read the setup guides |
| `encamp secrets <command>` | Manage secrets in a `pass` store |

`encamp updates` lists the updates for the software your applied targets install. It needs no `sudo` and installs nothing (excerpt):

```text
$ encamp updates
===> Checking for updates (targets: base, headless-workstation)...
PACKAGE          INSTALLED   LATEST
uv               0.11.19     0.14.0
pandas           3.0.3       3.1.2
bitwarden-cli    2025.11.0   2026.11.2
dotnet-sdk-10.0  10.0.403-1  10.0.405-1
===> To install the updates, run: encamp updates apply
```

`encamp updates apply` lists them, asks, then installs them all. See [encamp updates](docs/user-guide.md#encamp-updates).

## Install

You need Debian and an account that can use `sudo`.

```sh
wget -qO- https://raw.githubusercontent.com/1npo/encamp/main/install.sh | bash
```

This clones the repository to `~/.local/share/encamp` and links `~/.local/bin/encamp`. See [Installation](docs/user-guide.md#installation) for details.

## Documentation

For users, in the [user guide](docs/user-guide.md):

- [Getting started](docs/user-guide.md#getting-started)
- [Usage by task](docs/user-guide.md#usage-by-task)
- [Command reference](docs/user-guide.md#command-reference)
- [Troubleshooting](docs/user-guide.md#troubleshooting)
- [Setup guides](docs/user-guide.md#setup-guides)

For contributors, in the [developer guide](docs/developer-guide.md):

- [Getting started](docs/developer-guide.md#getting-started)
- [Architecture](docs/developer-guide.md#architecture)
- [How to make changes](docs/developer-guide.md#how-to-make-changes)
- [Testing](docs/developer-guide.md#testing)

## License

MIT. See [LICENSE](LICENSE).
