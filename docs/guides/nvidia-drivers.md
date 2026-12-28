# NVIDIA drivers and Sway (and why not nouveau)

On a machine with an NVIDIA GPU, `encamp apply desktop` installs:

- **The driver** from NVIDIA's apt repository, with the open kernel modules (`install_nvidia_drivers`). It stays on the branch set by `NVIDIA_DRIVER_BRANCH` in `scripts/settings.sh`.
- **The latest Sway**, built from source with the latest wlroots it supports (`install_sway`). This applies to every `desktop` machine.
- **The `nvidia-drm modeset=1 fbdev=1` option**, as a system config (`configs/system/stargate/etc/modprobe.d/nvidia-drm-modeset.conf`).

## Why not Debian's packages

The NVIDIA driver needs *explicit sync* on Wayland. Without it, Sway can show frames that the GPU hasn't finished drawing, and windows flicker. VS Code and other Electron apps are the worst. Both sides have to support it:

| | Needed | Debian 13 |
|---|---|---|
| NVIDIA driver | 555 | 550 (also in backports, testing and unstable) |
| Sway | 1.11 | 1.10 |

To make one app usable without upgrading, turn its GPU acceleration off: set `"disable-hardware-acceleration": true` in `~/.vscode/argv.json`, or start an Electron app with `--disable-gpu`. Quit the app fully first.

## Upgrading

1. Run the upgrade in tmux, so it survives if the display doesn't:

   ```sh
   tmux new -A -s upgrade
   encamp updates apply                                      # on a machine that is already set up
   encamp apply desktop packages                             # or, on a new machine
   ```

   If the display goes away, press Ctrl+Alt+F3, log in and run `tmux attach -t upgrade`.

2. If it ended without errors, reboot. Until then, newly started programs may fail to use the GPU, because the old kernel module is still loaded.

Don't reboot after an error about `nouveau` or the kernel module. Both commands are safe to run again.

What the installers do to protect the running system:

- The driver step downloads everything before it changes anything, and swaps the drivers in one apt transaction.
- It checks that the module was built for the newest kernel, and that nouveau is still blocked. Debian's driver leaves a link behind that stops NVIDIA's `/etc/modprobe.d/nvidia.conf` from being installed, so encamp puts the file back.
- NVIDIA's repository can only supply the driver and its libraries. It also has CUDA and its own `dkms`, which apt ignores.
- Sway is installed as a normal package, `sway`, in place of Debian's. libdrm and pixman are built into it, because Debian's are too old. The Wayland and xkbcommon libraries are upgraded from Debian backports.

Debian's security updates don't cover this Sway or driver. Run `encamp updates` to check for new versions.

## Why not nouveau

Don't use the open-source `nouveau` driver on this machine (RTX 4070 SUPER, Debian 13, Mesa 25.0). With GSP firmware it is unstable under a long-running Wayland compositor. Sway crashed repeatedly:

```
nouveau 0000:01:00.0: gsp: mmu fault queued
nouveau 0000:01:00.0: sway[...]: channel 16 killed!
sway[...]: segfault at ... in libgallium-25.0.7-2+deb13u1.so
```

The GPU hits an MMU fault, nouveau kills Sway's GPU channel, and Sway then segfaults inside Mesa. Check for it with `sudo journalctl -b | grep -iE "nouveau|segfault"`.

## After the first reboot

Verify the driver:

```sh
nvidia-smi                                      # lists the RTX 4070 SUPER and the driver version
swaymsg -t get_version                          # 1.11 or later
lsmod | grep -E 'nvidia|nouveau'                # nvidia present, nouveau absent
cat /sys/module/nvidia_drm/parameters/modeset   # prints Y
```

## Running Sway

The proprietary driver is "unsupported" by Sway, so it refuses to start without a flag:

```sh
sway --unsupported-gpu
```

encamp already adds the flag in both places greetd starts Sway, on stargate: the greeter's own Sway (`configs/system/stargate/etc/greetd/config.toml`) and the session wlgreet launches after login (`configs/system/stargate/etc/greetd/wlgreet.toml`). Both are system configs, installed by `encamp apply desktop config-system`. Add the flag yourself if you start Sway from a TTY or a launcher, and on any other host with an NVIDIA card (portal's greeter config doesn't have it).

Suggested environment, set before Sway starts:

```sh
export WLR_NO_HARDWARE_CURSORS=1
```

This machine also has an AMD iGPU. If wlroots picks it as the primary device, pin the NVIDIA card with `WLR_DRM_DEVICES=/dev/dri/cardN`. `ls -l /dev/dri/by-path` shows which card is which.

## Login screen crashes on Sway 1.12

This affects any host that uses wlgreet, with any GPU. Sway 1.12 announces pixel formats (`BG48`, `BGRH`) that wlgreet 0.5.0's Wayland library doesn't know, and wlgreet aborts:

```
[wayland-client error] Attempted to dispatch unknown opcode 0 for wl_shm, aborting.
```

After a few crashes systemd stops restarting greetd, so there is no login screen. Sway doesn't announce those formats when it draws with the CPU, so the greeter's `command` in `configs/system/<hostname>/etc/greetd/config.toml` starts with `env WLR_RENDERER=pixman`. Don't add it to `wlgreet.toml`: that is your session, which should use the GPU.

On a machine that uses wlgreet, run `encamp sync pull` and `encamp apply desktop config-system` **before** upgrading Sway. If the login screen is already broken, log in on a TTY (Ctrl+Alt+F3), run the same two commands and reboot. `sway` (`sway --unsupported-gpu` with NVIDIA) starts the desktop from the TTY in the meantime.

## Checking the apt signing keys by hand

Apt checks every package index against Debian's archive keys. To compare the installed keys with the fingerprints Debian publishes at <https://ftp-master.debian.org/keys.html>:

```sh
dpkg -V debian-archive-keyring
gpg --show-keys --with-fingerprint /usr/share/keyrings/debian-archive-trixie-automatic.pgp
gpg --show-keys --with-fingerprint /usr/share/keyrings/debian-archive-trixie-security-automatic.pgp
gpg --show-keys --with-fingerprint /usr/share/keyrings/debian-archive-trixie-stable.pgp
```

Release signature, directly:

```sh
curl -fsSLO http://deb.debian.org/debian/dists/trixie/InRelease
gpgv --keyring /usr/share/keyrings/debian-archive-keyring.pgp InRelease
```

It should print `Good signature`. A `NO_PUBKEY`, `not signed` or `EXPKEYSIG` message from `apt update` means a signature check failed: stop.

## Going back to Debian's driver and Sway

From a TTY (Ctrl+Alt+F3) if the desktop doesn't come up. You need a network connection.

The driver:

```sh
sudo rm -f /etc/apt/sources.list.d/nvidia.list /etc/apt/preferences.d/encamp-nvidia
sudo apt purge $(dpkg-query -W -f '${binary:Package} ${Version}\n' '*nvidia*' 'libcuda*' 'libnv*' 'libxnvctrl*' | awk '$2 ~ /^595[.-]/ {print $1}')
sudo apt update
sudo apt install --allow-downgrades nvidia-driver nvidia-driver-libs:i386 \
    libnvidia-egl-gbm1/trixie libnvidia-egl-gbm1:i386/trixie
sudo reboot
```

Change `595` if `NVIDIA_DRIVER_BRANCH` is different.

Sway:

```sh
sudo apt install --allow-downgrades sway/trixie
```

The next `encamp apply desktop packages` or `encamp updates apply` upgrades them again. To stop that, remove `install_nvidia_drivers` or `install_sway` from `packages()` in `scripts/targets/desktop.sh`, and add `sway` back to `PACKAGES_APT`.

## Reverting to nouveau

Nouveau is unstable on this machine (see [Why not nouveau](#why-not-nouveau)), so only do this if the proprietary driver is worse for you. Expect the Sway crashes to come back.

### 1. Right now, from a TTY

If the desktop doesn't come up, switch to a TTY (Ctrl+Alt+F3), log in and run:

```sh
sudo apt purge 'nvidia*' 'libnvidia*'
sudo apt autoremove
sudo rm -f /etc/modprobe.d/nvidia-drm-modeset.conf /etc/apt/sources.list.d/nvidia.list /etc/apt/preferences.d/encamp-nvidia
ls /etc/modprobe.d/ /etc/modprobe.d/*nvidia* 2>/dev/null
sudo update-initramfs -u
sudo reboot
```

Purging the driver removes `/etc/modprobe.d/nvidia.conf`, which stopped nouveau from loading. The `ls` should show no `nvidia*` blacklist or options files left. If one remains, delete it before the `update-initramfs` line. Leave `firmware-misc-nonfree` and `firmware-nvidia-graphics` installed, since nouveau's GSP support needs the NVIDIA firmware.

### 2. Make it stick in encamp

The commands above are undone the next time you run `encamp apply desktop`. Edit the encamp repo as well:

1. Delete `configs/system/stargate/etc/modprobe.d/nvidia-drm-modeset.conf`, so `config-system` stops reinstalling it.
2. Remove `run_step install_nvidia_drivers ""` from `packages()` in `scripts/targets/desktop.sh`, so `packages` stops reinstalling the driver.
3. Optionally remove `--unsupported-gpu` from `configs/system/stargate/etc/greetd/config.toml` and `wlgreet.toml`. With nouveau the flag does nothing, so leaving it in is harmless.
4. Run `encamp apply desktop config-system` and `encamp sync push`.

The `non-free` and `contrib` components can stay in `/etc/apt/sources.list`. To remove them too, restore the backup: `sudo cp /etc/apt/sources.list.encamp-bak /etc/apt/sources.list && sudo apt update`.

### 3. Verify after the reboot

```sh
lsmod | grep -E 'nouveau|nvidia'   # nouveau present, no nvidia modules
ls /sys/module | grep -E '^nvidia'  # nothing
sudo journalctl -b | grep -i nouveau
```

### If nouveau still crashes Sway

Try the software renderer before launching Sway:

```sh
export WLR_RENDERER=pixman
```

It's slower, but it avoids the Mesa code path that crashes. To start Sway through greetd with it, change the `command` in `configs/system/stargate/etc/greetd/wlgreet.toml` to `env WLR_RENDERER=pixman sway` (the greeter's `config.toml` already does this), then run `encamp apply desktop config-system`.
