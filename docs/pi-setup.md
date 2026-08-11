# Raspberry Pi setup: Medicover appointment watcher

Reproduces the standing appointment-availability watcher originally built on a
Raspberry Pi 4 (Debian "trixie", aarch64). The Pi is the live runtime; this
repo is the backed-up source. Docker packaging was deliberately skipped -
`watch.sh` already recreates a watcher in seconds, and systemd timers are
Pi-specific anyway.

## 1. Base access

- SSH key auth to the Pi (`ssh-copy-id` or manually appending your public key
  to `~/.ssh/authorized_keys` on the Pi).
- [Tailscale](https://tailscale.com/) joined on both the Pi and any device
  that needs to reach it (phone, laptop) - gives a stable IP that survives
  DHCP lease changes on the LAN, and works from anywhere without port
  forwarding.

## 2. Gotify (push notifications)

Self-hosted push server, run via Docker:

```yaml
# docker-compose.yml
services:
  gotify:
    image: gotify/server
    restart: unless-stopped
    ports:
      - "8080:80"
    volumes:
      - ./data:/app/data
```

- Install the Gotify Android/iOS app, point it at `http://<tailscale-ip>:8080`.
- Create an application token in the Gotify web UI (`http://<pi>:8080`) - this
  becomes `GOTIFY_TOKEN` in `watcher/.env`.
- **Gotify apps/tokens and the phone's login are scoped per Gotify user.** If
  you rename the default `admin` account or add a second user, the phone app
  and the token-owning account must match, or notifications silently vanish
  with no error - this looks like a network bug but isn't one.

## 3. medichaser

Clone **your fork** (see the root [README](../README.md) for why this needs
to be a fork, not a copy) into `~/medichaser` on the Pi:

```bash
git clone git@github.com:<you>/medichaser.git ~/medichaser
cd ~/medichaser
uv sync
```

- `uv` will fetch a matching Python automatically - no need to fight the
  system Python version.
- Copy `watcher/.env.example` from this repo to `~/medichaser/.env` and fill
  in real credentials/tokens. Never commit the filled-in `.env`.
- First login requires interactive SMS MFA - this has to happen live in your
  own terminal (`uv run medichaser.py find-appointment ...` once, by hand).
  The resulting token in `~/medichaser/data/medicover_token.json` then
  auto-refreshes, so this is a one-time step per device.

## 4. The `medi` CLI

Symlink `watch.sh` so it runs from anywhere:

```bash
sudo ln -s ~/medichaser/watch.sh /usr/local/bin/medi
```

Then self-service watchers without touching systemd directly:

```bash
medi specialties laryngolog     # fuzzy-search a specialty name -> numeric ID
medi regions warszawa           # fuzzy-search a region/city name -> numeric ID
medi add my_watcher 192 200 7 5 # name, specialty, region, days ahead, interval (min)
medi list
medi logs my_watcher
medi remove my_watcher
```

`add`/`remove` write systemd units and need `sudo` - passwordless sudo isn't
reliable across reboots/sessions on a Pi, so run these interactively rather
than expecting them to work unattended.

Each `medi add` creates three systemd units (`medichaser-<name>.service` plus
a daily `-restart.service`/`.timer` pair at 08:00, deliberately not midnight,
that restarts the watcher to roll medichaser's fixed date window forward -
see the heredocs inside `watch.sh` for the exact unit contents).

## 5. Known Medicover region/specialty IDs

Discoverable via `medi specialties`/`medi regions` at any time; a few
frequently-used ones as of this writing:

| Name | ID |
|---|---|
| Trójmiasto (Gdańsk+Gdynia+Sopot, one region) | 200 |
| Warszawa | 204 |
| Laryngolog dorośli | 192 |
| Internista | 9 |
| Kwalifikacja i szczepienie - pielęgniarka (near-always available, good for testing) | 87430 |

## 6. Notification semantics

Each watcher notifies only on appointments new *since the immediately
previous poll*, not all-time history - so a slot that appears, gets booked,
then reappears later correctly re-notifies. The daily 08:00 restart means any
still-open slot gets at most one repeat notification per day, not continuous
spam.
