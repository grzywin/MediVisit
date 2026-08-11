# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Project state

Personal Medicover toolkit, two independent tools sharing one `uv` environment:

- `scraper/medicover_scraper.py` - scrapes Medicover's public doctor sitemap into `scraper/medicover_doctors.json` (gitignored - personal use only, see `scraper/README.md`). Fully original code, MIT-licensed.
- `watcher/` - appointment watcher built on `watcher/medichaser` (a **git submodule** pointing at a personal fork of the GPL-3.0 [medichaser](https://github.com/rafsaf/medichaser) project, carrying a local patch) plus `watcher/watch.sh`, an original MIT-licensed CLI wrapper that manages it via systemd. See `docs/pi-setup.md` for the full runtime setup (this repo is the backed-up source; the Raspberry Pi is the live runtime).

Root `README.md` explains the licensing split (MIT for this repo's own code, GPL-3.0 for the `watcher/medichaser` submodule) in detail - read it before touching anything under `watcher/medichaser`.

## Environment

- Python >= 3.14 (see `pyproject.toml`)
- Dependency management: [uv](https://docs.astral.sh/uv/), with `uv.lock` committed

## Commands

- Run the scraper: `cd scraper && uv run medicover_scraper.py`
- Add a dependency: `uv add <package>`
- Sync environment from lockfile: `uv sync`
- Clone with the watcher submodule included: `git clone --recurse-submodules <repo-url>`

There is no test suite, linter, or build tooling configured yet.

## Important constraints

- Never commit `scraper/medicover_doctors.json` (the scraped dataset) or any real `.env` file (Gotify tokens, Medicover credentials) - both are gitignored; this repo is public.
- Don't paste modifications to medichaser directly into this repo - they belong on the `watcher/medichaser` fork as real commits (see root README's licensing section for why).
