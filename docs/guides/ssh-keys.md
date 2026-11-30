# SSH keys: log in to a server from a new machine

Create an SSH key on a new machine and add it to a server on your network.

The commands use these placeholders:

| Placeholder | Meaning | Example |
|---|---|---|
| `<server>` | The server's hostname or IP address | `diatom` |
| `<user>` | Your username on the server | `nick` |
| `<client>` | The new machine's hostname | the output of `hostname -s` |

Each key here is named `id_<server>`. Keep the `id_` prefix: when `~/.ssh` is stowed by encamp, your keys are stored inside the repository, and Git ignores them by the `id_*` pattern. **A key with another name can be committed and pushed.**

## 1. Generate a key

On the **new machine**:

```sh
mkdir -p -m 700 ~/.ssh
ssh-keygen -t ed25519 -f ~/.ssh/id_<server> -C "<user>@<client>"
```

Enter a passphrase when asked. If `ssh-keygen` asks to overwrite an existing file, answer `n` and use that key or choose another `id_` name.

This creates two files:

| File | What it is |
|---|---|
| `~/.ssh/id_<server>` | The private key. It stays on this machine. Never copy or share it. |
| `~/.ssh/id_<server>.pub` | The public key. This is what you add to the server. |

## 2. Add the public key to the server

Pick the method that matches how you can reach the server. encamp's `sshd_config` turns password logins off, so servers that use it need method B or C.

It also allows logins only for the users listed in `AllowUsers`, so `<user>` must be one of them.

### A. The server accepts password logins

On the **new machine**:

```sh
ssh-copy-id -i ~/.ssh/id_<server>.pub <user>@<server>
```

Enter your password on the server when asked.

### B. Another machine can already log in to the server

1. Copy `~/.ssh/id_<server>.pub` (only the `.pub` file) from the new machine to the machine that has access, for example with a USB drive. It is one line of text, so you can also paste it into a file there.
2. On the **machine that has access**, from the directory that holds the file:

   ```sh
   ssh-copy-id -f -i id_<server>.pub <user>@<server>
   ```

   `-f` lets `ssh-copy-id` install a public key without its private key. It also skips the duplicate check, so run it once.

### C. You can only use the server's console

1. Copy the `.pub` file to the server, for example with a USB drive.
2. On the **server**, logged in as `<user>`, from the directory that holds the file:

   ```sh
   mkdir -p -m 700 ~/.ssh
   cat id_<server>.pub >> ~/.ssh/authorized_keys
   chmod 600 ~/.ssh/authorized_keys
   ```

   Use `>>`. A single `>` replaces the file and removes every other key.

## 3. Configure the new machine

Add this to `~/.ssh/config` on the **new machine**, so that `ssh` uses the right key:

```text
Host <server>
    HostName <server>
    User <user>
    IdentityFile ~/.ssh/id_<server>
    IdentitiesOnly yes
```

If the name `<server>` doesn't resolve, set `HostName` to the server's IP address.

## 4. Log in

```sh
ssh <server>
```

The first time, `ssh` shows the server's host key fingerprint and asks whether to continue. To check it, run this on the **server** (at its console or from a machine that already has access) and compare:

```sh
ssh-keygen -lf /etc/ssh/ssh_host_ed25519_key.pub
```

If they match, answer `yes`. Then enter your key's passphrase if asked.

## Troubleshooting

| Problem | What to check |
|---|---|
| `Permission denied (publickey)` | The `.pub` line is in `~/.ssh/authorized_keys` for `<user>` on the server, `<user>` is in the server's `AllowUsers` (if set), and `IdentityFile` points to the matching private key. |
| The key is installed but still refused | On the server, run `chmod 700 ~/.ssh && chmod 600 ~/.ssh/authorized_keys`. Your home directory must not be writable by other users. |
| `Could not resolve hostname` | Use the IP address, or add the server to `/etc/hosts`. |
| You need more detail | Run `ssh -v <server>` to see which keys are offered. On the server, run `sudo journalctl -u ssh` to see why a login was refused. |
