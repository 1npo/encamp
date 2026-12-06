# NVIDIA drivers (and why not nouveau)

`encamp apply desktop` installs Debian's proprietary NVIDIA driver through `install_nvidia_drivers`. It adds `contrib` and `non-free` to the apt sources, checks the Debian archive keys against their published fingerprints, installs `nvidia-driver` with the kernel headers. The `nvidia-drm modeset=1 fbdev=1` option is a system config (`configs/system/stargate/etc/modprobe.d/nvidia-drm-modeset.conf`), so run `encamp apply desktop packages` and `encamp apply desktop config-system`. Reboot afterwards.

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
nvidia-smi                                      # lists the RTX 4070 SUPER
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

## Reverting to nouveau

Nouveau is unstable on this machine (see [Why not nouveau](#why-not-nouveau)), so only do this if the proprietary driver is worse for you. Expect the Sway crashes to come back.

### 1. Right now, from a TTY

If the desktop doesn't come up, switch to a TTY (Ctrl+Alt+F3), log in and run:

```sh
sudo apt purge 'nvidia*' 'libnvidia*'
sudo apt autoremove
sudo rm -f /etc/modprobe.d/nvidia-drm-modeset.conf
ls /etc/modprobe.d/ /etc/modprobe.d/*nvidia* 2>/dev/null
sudo update-initramfs -u
sudo reboot
```

Purging the driver removes the `nvidia-blacklist-nouveau.conf` file that stopped nouveau from loading. The `ls` should show no `nvidia*` blacklist or options files left. If one remains, delete it before the `update-initramfs` line. Leave `firmware-misc-nonfree` and `firmware-nvidia-graphics` installed, since nouveau's GSP support needs the NVIDIA firmware.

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

It's slower, but it avoids the Mesa code path that crashes. To start Sway through greetd with it, change the `command` in `configs/system/stargate/etc/greetd/wlgreet.toml` to `env WLR_RENDERER=pixman sway` (and the greeter's in `config.toml` the same way), then run `encamp apply desktop config-system`.
