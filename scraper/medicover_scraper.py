"""Scrapes doctor profiles from medicover.pl using the public Sitemap.Doctors.xml.

Personal-use tool: pulls name, specializations, locations, rating count and
star rating for every doctor listed in Medicover's own sitemap, and writes
the result to a JSON file. Runs politely (capped concurrency + delay,
retries with backoff) and is resumable - already-scraped doctor IDs found
in the output file are skipped on the next run.
"""

import json
import re
import time
from concurrent.futures import ThreadPoolExecutor, as_completed
from pathlib import Path
from threading import Lock

import requests
from bs4 import BeautifulSoup

SITEMAP_URL = "https://www.medicover.pl/Sitemap.Doctors.xml"
OUTPUT_PATH = Path(__file__).parent / "medicover_doctors.json"
MAX_WORKERS = 4
REQUEST_DELAY_SECONDS = 0.3
REQUEST_TIMEOUT_SECONDS = 15
MAX_RETRIES = 3

HEADERS = {
    "User-Agent": (
        "Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 "
        "(KHTML, like Gecko) Chrome/124.0 Safari/537.36"
    )
}

DOCTOR_URL_RE = re.compile(r"/lekarze/([a-z0-9\-]+),(\d+),d,(\d+)")

_write_lock = Lock()


def fetch_doctor_list(session: requests.Session) -> list[dict]:
    resp = session.get(SITEMAP_URL, headers=HEADERS, timeout=REQUEST_TIMEOUT_SECONDS)
    resp.raise_for_status()
    doctors = []
    seen_ids = set()
    for match in DOCTOR_URL_RE.finditer(resp.text):
        slug, doctor_id, suffix = match.groups()
        if doctor_id in seen_ids:
            continue
        seen_ids.add(doctor_id)
        doctors.append(
            {
                "id": doctor_id,
                "url": f"https://www.medicover.pl/lekarze/{slug},{doctor_id},d,{suffix}",
            }
        )
    return doctors


def parse_profile(doctor_id: str, url: str, html: str) -> dict:
    soup = BeautifulSoup(html, "lxml")

    h1 = soup.select_one("h1")
    title = ""
    full_name = ""
    if h1:
        title_span = h1.select_one(".scientific-level")
        if title_span:
            title = title_span.get_text(strip=True)
            title_span.extract()
        full_name = h1.get_text(strip=True)

    specializations = []
    spec_container = soup.select_one(".property-value.specializations")
    if spec_container:
        for a in spec_container.select("a"):
            text = a.get_text(strip=True).rstrip(",").strip()
            if text and text not in specializations:
                specializations.append(text)

    locations = []
    cities = []
    postal_city_re = re.compile(r"^\d{2}-\d{3}\s+(.+)$")
    for facility in soup.select("div.med-facility"):
        name_tag = facility.select_one(".med-facility-name")
        name = name_tag.get_text(strip=True) if name_tag else None
        if name and name not in locations:
            locations.append(name)

        address_lines = facility.select(".address-line")
        if len(address_lines) >= 2:
            match = postal_city_re.match(address_lines[1].get_text(strip=True))
            if match:
                city = match.group(1).strip()
                if city and city not in cities:
                    cities.append(city)

    rating_count = None
    rating_span = soup.select_one(".rating-count")
    if rating_span:
        digits = re.search(r"\d+", rating_span.get_text())
        if digits:
            rating_count = int(digits.group())

    # Star rating isn't in the DOM as plain text, only as a JS call in an
    # inline <script> tag, so this is parsed out of the raw HTML instead
    # of via BeautifulSoup like everything else above.
    rating_stars = None
    star_match = re.search(
        rf'js-star-dd?{doctor_id}[^"]*".*?parseFloat\(([\d.]+)\*STARS_MAX_COUNT\)',
        html,
        re.DOTALL,
    )
    if star_match:
        rating_stars = round(float(star_match.group(1)) * 5, 2)

    return {
        "id": doctor_id,
        "title": title,
        "full_name": full_name,
        "specializations": specializations,
        "locations": locations,
        "cities": cities,
        "rating_count": rating_count,
        "rating_stars": rating_stars,
        "url": url,
    }


def fetch_one(session: requests.Session, doctor_id: str, url: str) -> dict | None:
    last_error = "max retries exceeded"
    for attempt in range(1, MAX_RETRIES + 1):
        try:
            resp = session.get(url, headers=HEADERS, timeout=REQUEST_TIMEOUT_SECONDS)
            if resp.status_code == 429:
                last_error = "rate limited (429)"
                wait = 2**attempt
                time.sleep(wait)
                continue
            resp.raise_for_status()
            resp.encoding = "utf-8"
            time.sleep(REQUEST_DELAY_SECONDS)
            profile = parse_profile(doctor_id, url, resp.text)
            if not profile["full_name"]:
                # Page loaded but our selectors found nothing - most likely
                # Medicover changed its markup. Treat as a failure instead
                # of silently saving a blank record.
                raise ValueError("parsed profile has no name, selectors may be stale")
            return profile
        except (requests.RequestException, ValueError) as exc:
            last_error = str(exc)
            time.sleep(1 * attempt)
    print(f"  [!] failed {doctor_id} ({url}): {last_error}", flush=True)
    return None


def load_existing() -> dict[str, dict]:
    if not OUTPUT_PATH.exists():
        return {}
    with OUTPUT_PATH.open(encoding="utf-8") as f:
        data = json.load(f)
    return {d["id"]: d for d in data}


def save_all(results_by_id: dict[str, dict]) -> None:
    ordered = sorted(results_by_id.values(), key=lambda d: int(d["id"]))
    with _write_lock:
        with OUTPUT_PATH.open("w", encoding="utf-8") as f:
            json.dump(ordered, f, ensure_ascii=False, indent=2)


def main() -> None:
    session = requests.Session()
    print("Fetching Sitemap.Doctors.xml...", flush=True)
    all_doctors = fetch_doctor_list(session)
    print(f"Found {len(all_doctors)} doctors in the sitemap.", flush=True)

    results_by_id = load_existing()
    print(f"Already saved from a previous run: {len(results_by_id)}", flush=True)

    todo = [d for d in all_doctors if d["id"] not in results_by_id]
    print(f"To fetch: {len(todo)}", flush=True)

    done_count = 0
    progress_every = 20
    checkpoint_every = 50

    with ThreadPoolExecutor(max_workers=MAX_WORKERS) as executor:
        futures = {
            executor.submit(fetch_one, session, d["id"], d["url"]): d for d in todo
        }
        for future in as_completed(futures):
            result = future.result()
            done_count += 1
            if result:
                results_by_id[result["id"]] = result
            if done_count % progress_every == 0 or done_count == len(todo):
                print(
                    f"Scraping in progress, scraped {done_count}/{len(todo)} doctors",
                    flush=True,
                )
            if done_count % checkpoint_every == 0:
                save_all(results_by_id)
                print("  (checkpoint saved)", flush=True)

    save_all(results_by_id)
    print(f"Done. Saved {len(results_by_id)} doctors to {OUTPUT_PATH}", flush=True)


if __name__ == "__main__":
    main()
