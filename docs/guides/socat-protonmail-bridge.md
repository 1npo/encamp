# Forward Proton Mail Bridge to another host

Send mail from `diatom` through Proton Mail Bridge on `globule`, using [`socat`](http://www.dest-unreach.org/socat/).

## Assumptions

- `encamp apply lan-services` has run on `globule`. It enables `protonmail-bridge`, which listens on `127.0.0.1:1025`, and `socat-protonmail-bridge`, which forwards `192.168.1.5:1025` to it
- Both machines are on the same LAN. `<globule-ip>` and `<diatom-ip>` are their addresses
- You have `sudo` access on both machines

If `globule` has another address, change `bind=` in `configs/user/systemd/.config/systemd/user/socat-protonmail-bridge.service`.

---

## On `globule`

### 1. Restrict access to the forwarded port

```bash
sudo apt install -y ufw

# Allow SSH first so you don't lock yourself out
sudo ufw allow ssh

# Allow the SMTP forwarding port only from diatom
sudo ufw allow from <diatom-ip> to any port 1025 proto tcp

sudo ufw enable
```

### 2. Verify it's listening

```bash
systemctl --user status socat-protonmail-bridge
ss -tln | grep 1025
```

---

## On `diatom`

### 3. Verify connectivity

```bash
sudo apt update && sudo apt install -y telnet

telnet <globule-ip> 1025
```

You should get an SMTP banner from `protonmail-bridge` (something like `220 127.0.0.1 ESMTP`). Type `quit` to exit.

### 4. Install a mail sending utility for the cronjob

`msmtp` is a lightweight SMTP client well-suited for this:

```bash
sudo apt install -y msmtp msmtp-mta
```

### 5. Configure msmtp

Get your ProtonMail Bridge SMTP credentials from the bridge UI on `globule` first (the bridge generates its own password). Then create the config:

```bash
sudo install -m 600 /dev/null /etc/msmtprc
sudoedit /etc/msmtprc
```

Put this in the file, typing the password in the editor so that it stays out of your shell history:

```text
defaults
auth           on
tls            off
logfile        /var/log/msmtp.log

account        protonbridge
host           <globule-ip>
port           1025
from           you@proton.me
user           you@proton.me
password       <bridge-password>

account default : protonbridge
```

> **Note on TLS:** `protonmail-bridge` uses STARTTLS on port 1025 with a self-signed certificate. If `msmtp` rejects the connection due to certificate verification, add `tls on`, `tls_starttls on`, and `tls_trust_file /etc/ssl/certs/ca-certificates.crt` to the account block — but you may also need to export and trust the bridge's certificate. The simplest starting point on a trusted LAN is `tls off`; the traffic doesn't leave your local network.

### 6. Test sending an email

```bash
echo "Subject: Test from diatom" | msmtp recipient@example.com
```

Check `/var/log/msmtp.log` if anything goes wrong.

### 7. Set up the cronjob

```bash
sudo crontab -e
```

Add a line like:

```cron
0 7 * * * /path/to/your/script.sh 2>&1 | msmtp recipient@example.com
```

Or if your script sends mail internally using `sendmail` (which `msmtp-mta` provides as a drop-in), it will automatically use the `msmtp` config you set up.

---

## Troubleshooting

| Symptom | Check |
|---|---|
| `socat` not listening | `systemctl --user status socat-protonmail-bridge` on `globule` |
| Connection refused from `diatom` | `sudo ufw status` on `globule`; verify `<diatom-ip>` is correct |
| SMTP auth failure | Double-check bridge password in bridge UI on `globule` |
| Logs | `journalctl --user -u socat-protonmail-bridge -f` on `globule`; `/var/log/msmtp.log` on `diatom` |