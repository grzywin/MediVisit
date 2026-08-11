# scraper

Scrapes every doctor profile listed in Medicover's public
`Sitemap.Doctors.xml` and writes the result to `medicover_doctors.json`.

```bash
uv run medicover_scraper.py
```

Resumable and polite: caps concurrency at 4 workers, adds a per-request
delay, retries with backoff on failure/429, and checkpoints every 50 doctors.
Re-running skips doctor IDs already present in the output file.

## Output schema

One JSON object per doctor:

| Field | Meaning |
|---|---|
| `id` | Medicover's internal doctor ID |
| `title` | Academic/professional title (e.g. "dr n. med.") |
| `full_name` | Doctor's name |
| `specializations` | List of specialties |
| `locations` | List of facility names the doctor practices at |
| `cities` | List of cities, derived from facility postal codes (dedupes multi-location doctors) |
| `rating_count` | Number of patient ratings |
| `rating_stars` | Average rating, 0-5 |
| `url` | Source profile URL |

## Scope: personal use only

This pulls a full national dataset (~2500+ doctors). That's only a reasonable
thing to do because it's scoped as **personal use, not for redistribution,
publishing, or commercial use** - which keeps it inside GDPR's
personal/household-activity exemption and avoids EU sui generis
database-rights concerns (which center on reuse/republication of a
database, not on the scraping itself). **`medicover_doctors.json` is
gitignored and must never be committed or published** - only the scraper
code is meant to be public. If you ever want to publish, share, or build a
product on top of the resulting dataset, that changes the legal analysis and
is worth re-checking before proceeding.
