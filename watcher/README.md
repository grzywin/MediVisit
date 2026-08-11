# watcher

Self-hosted Medicover appointment watcher: polls for open appointment slots
and pushes a notification the moment one appears. Built on top of
[medichaser](https://github.com/rafsaf/medichaser) (GPL-3.0), a maintained
fork of the original medihunter that handles Medicover's current
`online24.medicover.pl` OAuth + SMS-MFA login flow.

## Layout

- `medichaser/` - git submodule pointing at **your own fork** of
  `rafsaf/medichaser`, not upstream directly. A small local patch (Polish
  output formatting in `format_appointments`) lives as a regular commit on
  that fork, so it survives pulling upstream changes instead of being
  clobbered by a re-clone. See the root [README](../README.md#licensing) for
  why this is a fork and not a copy of the files.
- `watch.sh` - the `medi` CLI: a thin wrapper around medichaser that manages
  systemd-based watchers (add/remove/list/logs) without needing to write
  systemd units by hand. Calls medichaser as a subprocess; does not modify
  or embed its source, so it's licensed independently (MIT, see root
  [LICENSE](../LICENSE)).
- `.env.example` - placeholder credentials/tokens. Copy to `.env` on the
  actual host and fill in real values - **never commit a filled-in `.env`**.

## Setup

Full walkthrough (Docker/Gotify, Tailscale, first MFA login, systemd unit
shape, known specialty/region IDs) is in
[`docs/pi-setup.md`](../docs/pi-setup.md).

## Licensing note

Everything in this `watcher/` directory is MIT-licensed **except**
`medichaser/`, which is a submodule and keeps its own GPL-3.0 license from
the upstream project. Cloning this repo with `git submodule update --init`
(or `git clone --recurse-submodules`) pulls that in automatically.
