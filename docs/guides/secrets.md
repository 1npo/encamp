# Secrets: pass, gpg-agent, and Bitwarden

Every machine secret (API keys, cloud keys, app tokens) lives in one `pass` store, encrypted to your GnuPG key. Your CLI apps and systemd user services read it with `pass show` while gpg-agent holds your key's passphrase. Bitwarden keeps a mirror of the store for recovery and for reading secrets on other devices.

## Contents

- [How it fits together](#how-it-fits-together)
- [Set up a host](#set-up-a-host)
- [After a reboot](#after-a-reboot)
- [Add and change secrets](#add-and-change-secrets)
- [Use secrets from CLI apps](#use-secrets-from-cli-apps)
- [Use secrets from systemd services](#use-secrets-from-systemd-services)
- [gpg-agent](#gpg-agent)
- [Mirror to Bitwarden](#mirror-to-bitwarden)
- [Move existing secret files into pass](#move-existing-secret-files-into-pass)
- [More hosts, a new machine, or a lost key](#more-hosts-a-new-machine-or-a-lost-key)
- [Who can read what](#who-can-read-what)
- [Troubleshooting](#troubleshooting)
- [Reference](#reference)

## How it fits together

```mermaid
flowchart LR
    you([You]) -- "encamp secrets unlock<br/>passphrase, once per boot" --> agent["gpg-agent<br/>caches the passphrase<br/>up to 400 days"]
    cli[CLI apps] -- "pass show" --> store[("pass store<br/>~/.password-store")]
    svc[systemd user services] -- "pass show" --> store
    store -. "decrypts through" .-> agent
    store -- "encamp secrets push" --> mirror[("Bitwarden<br/>folder: pass")]
    mirror -- "encamp secrets restore" --> store
```

| Piece | What it is | Where it lives |
|---|---|---|
| GnuPG key | Your personal key. Every entry is encrypted to it. | `~/.gnupg` |
| gpg-agent | Caches the key's passphrase, so apps and services can decrypt without asking. | started on demand by `gpg-agent.socket` |
| `pass` store | One encrypted file per secret. | `~/.password-store` |
| Bitwarden mirror | One secure note per entry. | the `pass` folder in your vault |

## Set up a host

```sh
encamp base all          # installs pass, jq, and bw; stows ~/.gnupg/gpg-agent.conf
encamp secrets init
```

`encamp secrets init` is safe to run again. It:

1. Picks your GnuPG key: the one the store is encrypted to, or your only secret key (choose with `--key <fingerprint>` if you have several). If you have none, it creates one and gpg asks for its passphrase.
2. Creates the store with `pass init <key>` if there is none, or checks that the existing store is encrypted to that key.
3. Warns if gpg-agent would forget the passphrase within a day (the stowed `gpg-agent.conf` is missing).
4. Unlocks the store (see [After a reboot](#after-a-reboot)).
5. Runs `bw login` if the Bitwarden CLI is logged out (skip with `--no-bw`).

```sh
encamp secrets status
```

```text
===> GnuPG key: 74249E7EE2F75B0A5E0217A824CF68B8E2732D1E
===> Unlocked: yes (gpg-agent keeps it up to 400 days)
===> pass store: /home/nick/.password-store (11 entries)
===> Bitwarden CLI: locked
```

## After a reboot

gpg-agent keeps the passphrase in memory only, so after a reboot (or anything else that restarts gpg-agent) the store is locked until you unlock it once:

```sh
encamp secrets unlock
```

It points pinentry at your terminal (this works over SSH), decrypts a test message so gpg-agent asks for your passphrase, and confirms that gpg-agent cached it. Until you do, services that read the store fail at once with `No pinentry` (see [Use secrets from systemd services](#use-secrets-from-systemd-services)).

## Add and change secrets

Name entries `<service>/<name>`, and keep what one app needs in one folder.

```sh
pass insert plaid/secret                       # one line; asks twice
pass insert -m gcp/home-key.json < key.json    # multi-line, from a file
pass edit plaid/secret
pass rm plaid/old
pass ls
```

Most apps use only the first line of an entry; later lines are notes (the `pass` convention). Store whole files (JSON keys, token files) as multi-line entries named after the file.

Then update the mirror: `encamp secrets push`.

## Use secrets from CLI apps

Give an app a command that prints the secret, not the secret itself. goldman, for example, reads `PLAID_SECRET`, else runs `PLAID_SECRET_COMMAND`, else the command in its config:

```toml
# ~/.config/goldman/config.toml
[secrets]
plaid_client_id_command = "pass show plaid/client_id"
plaid_secret_command = "pass show plaid/secret_sandbox"
```

For an app that only reads environment variables:

```sh
PLAID_SECRET="$(pass show plaid/secret)" some-app
```

If a tool insists on a file path, give it a process substitution, which never touches the disk: `gcloud auth activate-service-account --key-file=<(pass show gcp/home-key.json)`.

## Use secrets from systemd services

User services share your gpg-agent, so they read the store with plain `pass show` once it is unlocked. Set `PASSWORD_STORE_GPG_OPTS=--pinentry-mode=error` in every unit that reads secrets. Then a locked store makes the read fail at once with `No pinentry`, instead of opening a pinentry on the terminal you last unlocked from and waiting there forever (`pinentry-timeout 0`).

```ini
# ~/.config/systemd/user/goldman-sync.service
[Service]
Type=oneshot
Environment="PASSWORD_STORE_GPG_OPTS=--pinentry-mode=error"
ExecStart=%h/.local/bin/goldman sync
```

- Quote an `Environment=` value that contains spaces: `Environment="PLAID_SECRET_COMMAND=pass show plaid/secret"`.
- To run services at boot without logging in, enable lingering once: `loginctl enable-linger`. They still need `encamp secrets unlock` after each boot; a timer's runs fail until then, and a long-running service should use `Restart=on-failure` with a `RestartSec=`.
- Don't use `LoadCredential=` or `LoadCredentialEncrypted=` for secrets: the store is the one place they live.

## gpg-agent

encamp stows `~/.gnupg/gpg-agent.conf` (the `gnupg` package in `encamp base config-user`):

```text
default-cache-ttl 34560000   # 400 days
max-cache-ttl 34560000       # 400 days
pinentry-timeout 0
pinentry-program /usr/bin/pinentry-curses
```

- `max-cache-ttl` is the longest gpg-agent keeps a passphrase after you enter it, and `default-cache-ttl` how long it keeps it unused. Both are 400 days, so in practice the passphrase stays until gpg-agent restarts (a reboot, a logout without lingering, or `gpgconf --kill gpg-agent`).
- Lock the store now: `gpgconf --reload gpg-agent` (forgets every cached passphrase).
- Check the values gpg-agent is using: `gpgconf --list-options gpg-agent | grep cache-ttl`.
- Debian starts gpg-agent from `gpg-agent.socket` on first use; no unit of your own is needed.

## Mirror to Bitwarden

The mirror is a Bitwarden folder (`pass` by default) with one secure note per entry. The note's name and its hidden `pass_path` field are the entry path, and its notes are the entry's text.

```sh
encamp secrets push --dry-run      # what push would change
encamp secrets push                # make the folder match the store
encamp secrets restore --dry-run   # what restore would change
encamp secrets restore             # create entries missing from the store
encamp secrets restore --force     # also overwrite entries that differ
```

- `push` creates, updates, and deletes notes so the folder matches the store exactly. Deleted notes go to the Bitwarden trash for 30 days. Items you add to the folder by hand (no `pass_path` field) are left alone, but keep the folder for the mirror only.
- `restore` never deletes anything from the store.
- It asks for your master password when the vault is locked. For several runs in a row: `export BW_SESSION="$(bw unlock --raw)"`, then `bw lock` when done.
- Run `push` after changing secrets, including after an app writes to the store. It is interactive on purpose: no service holds your Bitwarden master password.
- Entry text travels only through pipes, never through command-line arguments or temporary files.
- Limits: text entries only, at most about 7,000 characters each (Bitwarden caps encrypted notes at 10,000). Longer entries are reported and skipped; the rest are mirrored.
- `--folder <name>` (or `PASS_BW_FOLDER`) uses a different folder.

## Move existing secret files into pass

For each plain-text secret file (API key files, cloud key JSON, token files):

```sh
pass insert -m gcp/home-key.json < ~/path/to/key.json
pass show gcp/home-key.json | cmp - ~/path/to/key.json && shred -u ~/path/to/key.json
encamp secrets push
```

Then point the app at `pass show gcp/home-key.json` instead of the file.

## More hosts, a new machine, or a lost key

Back up your GnuPG key once, somewhere offline (a USB stick in a safe, or paper with `paperkey`):

```sh
gpg --export-secret-keys --armor <fingerprint> > personal-key.asc
```

On another host, import the key, then get the store from git or from Bitwarden:

```sh
gpg --import personal-key.asc
echo "<fingerprint>:6:" | gpg --import-ownertrust
git clone <remote> ~/.password-store     # see pass-git.md; or skip this and restore below
encamp secrets init
encamp secrets restore                    # only if you didn't clone
```

Keep several hosts in step with git ([pass with git](pass-git.md)): `pass git push` on the host where you changed a secret, `pass git pull` on the others.

If the key is lost, the Bitwarden mirror still has every secret: move the old store aside, run `encamp secrets init` (it creates a new key and store), then `encamp secrets restore`.

## Who can read what

| Who | Can read |
|---|---|
| You at a terminal | Everything, after `encamp secrets unlock`. |
| Any process running as your user, while unlocked | Everything in the store. |
| Any process running as your user, while locked | Nothing. |
| Other users on the host | Nothing: the store and `~/.gnupg` are yours only, and the cached passphrase is in your gpg-agent. |
| Root on the host, while unlocked | Everything (root can use your gpg-agent). |
| Someone with a copy of your disk or backups | Nothing without your passphrase. |
| Your Bitwarden account | Everything in the mirror, behind your master password. |

## Troubleshooting

| Message | Cause and fix |
|---|---|
| `gpg: decryption failed: No pinentry` from a service | The store is locked. Run `encamp secrets unlock`. |
| `Unlocked: no` in `encamp secrets status` | gpg-agent restarted or forgot the passphrase. Run `encamp secrets unlock`. |
| `gpg-agent did not cache the passphrase` | `~/.gnupg/gpg-agent.conf` is missing or sets a short TTL. Run `encamp base config-user`, then `gpgconf --reload gpg-agent` and unlock again. |
| No passphrase prompt over SSH | pinentry has no terminal. `encamp secrets unlock` sets one up; for plain `pass` use `export GPG_TTY=$(tty)` and `gpg-connect-agent updatestartuptty /bye`. |
| `no secret key for <id> (from .../.gpg-id)` | The store is encrypted to a key that isn't in this keyring. Import it (see [More hosts](#more-hosts-a-new-machine-or-a-lost-key)). |
| `several secret keys` | Choose one: `encamp secrets init --key <fingerprint>`. |
| `Bitwarden is not logged in` | Run `bw login`. |
| `<entry> is N characters; Bitwarden notes hold about 7000` | Too large for the mirror. It stays in the store (and in git); keep another copy offline if you need one. |

## Reference

| Command | Does |
|---|---|
| `encamp secrets init [--key FPR] [--no-bw]` | Set up the key, the store, and Bitwarden login; unlock. Safe to repeat. |
| `encamp secrets unlock` | Cache the passphrase in gpg-agent (after each reboot). |
| `encamp secrets status` | Key, lock state, store size, Bitwarden CLI state. |
| `encamp secrets push [--dry-run] [--folder NAME]` | Make the Bitwarden folder match the store (`--dry-run`: only show what would change). |
| `encamp secrets restore [--dry-run] [--force] [--folder NAME]` | Write the mirror into the store. |

| Variable | Used by | Default |
|---|---|---|
| `PASSWORD_STORE_DIR` | `pass`, `encamp secrets` | `~/.password-store` |
| `PASSWORD_STORE_GPG_OPTS` | `pass` | unset; set `--pinentry-mode=error` in services |
| `PASS_BW_FOLDER` | `encamp secrets push`, `restore` | `pass` |
| `BW_SESSION` | `encamp secrets push`, `restore` | unset: asks for your master password |
