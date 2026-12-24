# SSH agent

`ssh-agent` holds your unlocked SSH keys, so you enter each passphrase once.

The `base` target enables `ssh-agent.service`, a systemd user service with its socket at `$XDG_RUNTIME_DIR/ssh-agent.sock`. The zsh config points `SSH_AUTH_SOCK` at `/run/user/1000/ssh-agent.sock`, so change it in `configs/user/zsh/.zsh/config/env.zsh` if your user ID isn't 1000.

The stowed `~/.ssh/config` sets `AddKeysToAgent yes`, so a key is added the first time you use it.

```sh
systemctl --user status ssh-agent   # is it running?
ssh-add -l                          # which keys are loaded?
ssh-add ~/.ssh/id_<server>          # add one now
load-ssh-keys                       # add the usual keys (or: local, github)
```

To create a key, see [SSH keys](ssh-keys.md).
