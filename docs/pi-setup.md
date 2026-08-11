# Raspberry Pi setup: Medicover appointment watcher

How to reproduce the standing appointment-availability watcher originally
built on a Raspberry Pi 4 (Debian "trixie", aarch64). The Pi is the live
runtime; this repo is the backed-up source. Docker packaging was skipped on
purpose: `watch.sh` already recreates a watcher in seconds, and systemd
timers only make sense on the Pi anyway.

Steps 2-4 install the tools that steps 5-6 depend on (Tailscale, Docker,
uv). If you're setting up a fresh Pi, do them in order.

## 1. Base access

SSH key auth to the Pi (`ssh-copy-id`, or manually append your public key
to `~/.ssh/authorized_keys` on the Pi). Everything below assumes you're
SSH'd in.

## 2. Tailscale

Gives the Pi a stable IP that survives DHCP lease changes on the LAN, and
lets you reach it (and Gotify) from your phone anywhere, without port
forwarding.

```bash
curl -fsSL https://tailscale.com/install.sh | sh
sudo tailscale up
```

The last command prints a login URL, open it once to authorize the Pi on
your tailnet. Check the assigned IP with `tailscale ip -4` - you'll need it
in step 5.

**On your phone:** install the Tailscale app (App Store / Play Store), sign
in with the same account you used to authorize the Pi, and toggle the VPN
on. That's it - the phone is now on the same tailnet as the Pi and can
reach it by its Tailscale IP from anywhere, home wifi or mobile data.

## 3. Docker

Needed to run Gotify. The official convenience script works fine on
Raspberry Pi OS / Debian aarch64:

```bash
curl -fsSL https://get.docker.com | sh
sudo usermod -aG docker "$USER"
```

Log out and back in (or `newgrp docker`) so the group change takes effect,
otherwise every `docker` command needs `sudo`.

## 4. uv

Installs and manages the Python version medichaser needs, no need to fight
whatever Python ships with the OS:

```bash
curl -LsSf https://astral.sh/uv/install.sh | sh
source "$HOME/.local/bin/env"
```

The `source` line is only needed for the current shell. New SSH sessions
pick up `uv` automatically since the installer adds it to your shell
profile. `watch.sh` also sources this file itself, so `medi` works even in
non-interactive contexts like systemd services.

## 5. Gotify (push notifications)

Self-hosted push server, run via Docker:

```bash
mkdir -p ~/gotify && cd ~/gotify
cat > docker-compose.yml <<'EOF'
services:
  gotify:
    image: gotify/server
    restart: unless-stopped
    ports:
      - "8080:80"
    volumes:
      - ./data:/app/data
EOF
docker compose up -d
```

- Open `http://<tailscale-ip>:8080` in a browser, log in as `admin` with
  the password printed in `docker compose logs gotify` on first start, and
  change it.
- Create an application token in the Gotify web UI (Apps -> Create
  Application). This becomes `GOTIFY_TOKEN` in `watcher/.env`.
**On your phone** (Tailscale from step 2 must be turned on for this to
reach the Pi):
- Install the Gotify app (App Store / Play Store).
- On first launch it asks for a server URL and login - enter
  `http://<tailscale-ip>:8080` and log in as `admin` (same credentials as
  the web UI above, not the application token).
- Leave the app running in the background; that's what receives the push
  notifications, no extra setup needed on the phone beyond this.

Gotify apps, tokens, and the phone's login are all scoped per Gotify user.
If you rename the default `admin` account or add a second user, the phone
app and the token-owning account need to match, or notifications silently
vanish with no error. It looks like a network bug but isn't one.

## 6. medichaser

Clone your fork (see the root [README](../README.md) for why this needs to
be a fork rather than a copy) into `~/medichaser` on the Pi:

```bash
git clone git@github.com:<you>/medichaser.git ~/medichaser
cd ~/medichaser
uv sync
```

- Copy `watcher/.env.example` from this repo to `~/medichaser/.env` and
  fill in real credentials and tokens (`MEDICOVER_USER`, `MEDICOVER_PASS`,
  `GOTIFY_TOKEN` from step 5). Never commit the filled-in `.env`.
- First login requires interactive SMS MFA, which has to happen live in
  your own terminal (`uv run medichaser.py find-appointment ...` once, by
  hand). The resulting token in `~/medichaser/data/medicover_token.json`
  then refreshes itself, so this is a one-time step per device.

## 7. The `medi` CLI

Symlink `watch.sh` so it runs from anywhere:

```bash
sudo ln -s ~/medichaser/watch.sh /usr/local/bin/medi
```

Then manage watchers yourself without touching systemd directly:

```bash
medi specialties laryngolog     # fuzzy-search a specialty name -> numeric ID
medi regions warszawa           # fuzzy-search a region/city name -> numeric ID
medi add my_watcher 192 200 7 5 # name, specialty, region, days ahead, interval (min)
medi list
medi logs my_watcher
medi remove my_watcher
```

`add` and `remove` write systemd units and need `sudo`. Passwordless sudo
isn't reliable across reboots and sessions on a Pi, so run these
interactively rather than expecting them to work unattended.

Each `medi add` creates three systemd units: `medichaser-<name>.service`,
plus a daily `-restart.service`/`.timer` pair at 08:00 (not midnight, so it
doesn't wake you up) that restarts the watcher to roll medichaser's fixed
date window forward. See the heredocs inside `watch.sh` for the exact unit
contents.

## 8. Notification semantics

Each watcher notifies only on appointments new since the immediately
previous poll, not all-time history, so a slot that appears, gets booked,
and reappears later correctly triggers a new notification. The daily 08:00
restart means any still-open slot gets at most one repeat notification per
day, not continuous spam.

## 9. Troubleshooting: notifications suddenly stop

medichaser logs in once with SMS MFA and then silently refreshes its access
token from then on - but that refresh token isn't valid forever. If
Medicover revokes or expires it (password change, months of inactivity,
etc.), medichaser needs to do a full interactive login again, which needs
an MFA code typed into a live terminal. A systemd service has no terminal,
so instead of hanging it fails fast, and `medichaser-<name>.service` starts
crash-looping.

**Symptom:** a watcher that was working stops sending notifications.

**Diagnose:** `medi logs <name>` - look for `Refresh token is invalid or
expired` or `MFA code must be 6 digits.` instead of normal appointment
output. (Since 2026-08, the service also self-limits to a handful of
restart attempts within 10 minutes instead of retrying forever - see
`StartLimitIntervalSec`/`StartLimitBurst` in `watch.sh` - so it won't hammer
Medicover's login endpoint indefinitely while you're not looking.)

**Fix:** SSH in and redo the interactive login by hand, same as the first
time:

```bash
cd ~/medichaser
uv run medichaser.py find-appointment -r 200 -s 192 -f 2026-01-01 -e 2026-01-02
```

(any valid region/specialty/date args work - this is just to trigger the
login flow) and enter the MFA code when prompted. Once the new token is
saved, existing watchers pick it up on their next restart - no need to
recreate them with `medi remove`/`medi add`.
