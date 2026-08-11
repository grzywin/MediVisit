# watcher

Self-hosted Medicover appointment watcher. Polls for open appointment slots
and pushes a notification the moment one appears. Built on top of
[medichaser](https://github.com/rafsaf/medichaser) (GPL-3.0), a maintained
fork of the original medihunter that handles Medicover's current
`online24.medicover.pl` OAuth + SMS-MFA login flow.

## Layout

- `medichaser/` is a git submodule pointing at your own fork of
  `rafsaf/medichaser`, not upstream directly. A small local patch (Polish
  output formatting in `format_appointments`) lives as a regular commit on
  that fork, so it survives pulling upstream changes instead of getting
  clobbered on a re-clone. See the root [README](../README.md#licensing)
  for why this needs to be a fork rather than a copy of the files.
- `watch.sh` is the `medi` CLI, a thin wrapper around medichaser that
  manages systemd-based watchers (add/remove/list/logs) so you don't have
  to write systemd units by hand. It calls medichaser as a subprocess and
  doesn't modify or embed its source, so it's licensed independently (MIT,
  see root [LICENSE](../LICENSE)).
- `.env.example` holds placeholder credentials and tokens. Copy it to
  `.env` on the actual host and fill in real values. Never commit a
  filled-in `.env`.

## Setup

The full walkthrough (Docker/Gotify, Tailscale, first MFA login, systemd
unit shape) is in [`docs/pi-setup.md`](../docs/pi-setup.md).

## Licensing note

Everything in `watcher/` is MIT-licensed except `medichaser/`, which is a
submodule and keeps its own GPL-3.0 license from the upstream project.
Cloning this repo with `git submodule update --init` (or
`git clone --recurse-submodules`) pulls that in automatically.
