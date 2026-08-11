# MediVisit

Personal Medicover toolkit: a scraper for the public doctor directory, and a
self-hosted appointment watcher with push notifications. Built to make the
whole setup (originally hand-built on a Raspberry Pi) reproducible from
scratch.

## Contents

- [`scraper/`](scraper/) - pulls every doctor profile from Medicover's public
  sitemap into a local JSON dataset. Personal use only - see
  [`scraper/README.md`](scraper/README.md).
- [`watcher/`](watcher/) - polls Medicover for open appointment slots and
  pushes a notification via Gotify the moment one appears. See
  [`watcher/README.md`](watcher/README.md) and
  [`docs/pi-setup.md`](docs/pi-setup.md) for the full setup.

## Reproducing the whole setup

```bash
git clone --recurse-submodules <this-repo-url>
```

That pulls this repo plus the `watcher/medichaser` submodule (your fork of
medichaser, patch included) in one step. Then follow
[`docs/pi-setup.md`](docs/pi-setup.md).

## Licensing

This repo's own code (`scraper/`, `watcher/` excluding the submodule,
`docs/`) is MIT-licensed - see [`LICENSE`](LICENSE).

`watcher/medichaser` is a **git submodule pointing at a fork**, not a copy of
files. That's deliberate, not incidental: [medichaser](https://github.com/rafsaf/medichaser)
is GPL-3.0, and this project carries a small local patch to it (Polish output
formatting). Modifying GPL-3.0 code creates a derivative work that must stay
GPL-3.0 with copyright intact if distributed - so the patch lives as a real
commit on a real fork, not pasted into a differently-licensed monorepo. This
also solves a practical problem: a fork can pull upstream changes and rebase
the patch on top, where a pasted-in copy would just get silently overwritten
on the next re-clone.

`watcher/watch.sh` and the systemd/Gotify setup, by contrast, only *invoke*
medichaser as an external process - they don't copy or modify its source -
so they qualify as "mere aggregation" under GPLv3 §5 and can carry this
repo's own MIT license.

## Environment

- Python >= 3.14, dependency management via [uv](https://docs.astral.sh/uv/)
- Run the scraper: `cd scraper && uv run medicover_scraper.py`
