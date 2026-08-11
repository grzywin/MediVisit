# MediVisit

Medicover appointment slots open up and get booked within minutes, often
before you'd ever notice them in the app. This repo has two tools built
around that problem:

- **[`watcher/`](watcher/)** watches Medicover in the background for open
  slots matching a specialty, city, and date range you choose, and pushes a
  phone notification the moment one appears. Self-hosted end to end: your
  Medicover credentials and the notification server both stay on hardware
  you control.
- **[`scraper/`](scraper/)** pulls Medicover's full public doctor directory
  (name, specialties, locations, ratings) into a local JSON file, useful if
  you want to look at coverage or ratings across the whole network rather
  than one search at a time. Personal use only, see
  [`scraper/README.md`](scraper/README.md).

Both were originally hand-built on a Raspberry Pi. This repo is what makes
that setup reproducible somewhere else.

## Getting started

```bash
git clone --recurse-submodules <this-repo-url>
```

This pulls the repo plus the `watcher/medichaser` submodule (the fork with
the local patch already applied).

- Setting up your own appointment watcher: start with
  [`watcher/README.md`](watcher/README.md), then
  [`docs/pi-setup.md`](docs/pi-setup.md) for the full walkthrough (Gotify,
  Tailscale, systemd).
- Just want the doctor dataset: see [`scraper/README.md`](scraper/README.md).

## Environment

- Python >= 3.14, dependency management via [uv](https://docs.astral.sh/uv/)
- Run the scraper: `cd scraper && uv run medicover_scraper.py`

## Licensing

This repo's own code (`scraper/`, `watcher/` minus the submodule, `docs/`)
is MIT-licensed, see [`LICENSE`](LICENSE).

`watcher/medichaser` is a git submodule pointing at a fork, not a copy of
the files. [medichaser](https://github.com/rafsaf/medichaser) is
GPL-3.0, and this project carries a small local patch (Polish output
formatting). A GPL-3.0 project that's been modified has to stay GPL-3.0 if
you distribute it, so the patch lives as a real commit on a real fork
instead of being pasted into a differently-licensed monorepo. It's also
just more practical: a fork can pull upstream changes and rebase the patch
on top, where a pasted-in copy would get overwritten on the next re-clone.

`watcher/watch.sh` and the systemd/Gotify setup only call medichaser as an
external process, they don't touch its source, so they count as "mere
aggregation" under GPLv3 §5 and keep this repo's MIT license.
