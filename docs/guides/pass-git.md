# Keep a pass store in Git

Sync your `pass` store between hosts through a bare Git repository on a server. Set up the store and key first with the [secrets guide](secrets.md).

Adapted from [this gist](https://gist.github.com/abtrout/d64fb11ad6f9f49fa325).

## Publish the store

1. On the server, create a bare repository:

   ```sh
   git init --bare ~/password-store.git
   ```

2. On the host that has the store:

   ```sh
   pass git init
   pass git remote add origin <user>@<server>:password-store.git
   pass git push -u origin HEAD
   ```

## Use it on another host

1. Import your GnuPG key (see [More hosts](secrets.md#more-hosts-a-new-machine-or-a-lost-key)).
2. Clone the store:

   ```sh
   git clone <user>@<server>:password-store.git ~/.password-store
   ```

3. Run `encamp secrets init`.

Then run `pass git push` after you change a secret, and `pass git pull` on the other hosts.
