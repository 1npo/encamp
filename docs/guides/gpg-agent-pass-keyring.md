# Python keyring with pass

Python programs that use `keyring` can store their passwords in your `pass` store. Set up the store first with the [secrets guide](secrets.md), which also covers gpg-agent.

1. Install the backend in the environment of the program that needs it:

   ```sh
   uv pip install --python ~/.venv/bin/python keyring keyring-pass
   ```

2. Stow the config that selects the backend (part of `base`):

   ```sh
   encamp apply base config-user
   ```

   It writes `~/.config/python_keyring/keyringrc.cfg`:

   ```ini
   [backend]
   default-keyring = keyring_pass.PasswordStoreBackend
   ```

3. Check which backend is active:

   ```sh
   ~/.venv/bin/keyring diagnose
   ```
