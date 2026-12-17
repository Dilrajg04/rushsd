"""Static GTFS: download the MTS schedule and extract the UCSD Blue Line slice.

The output of `build_static()` is the single source of schedule truth for the
CLI, the backend (M2) and any tests. Its shape:

{
  "version": 1,
  "generatedAt": "2026-12-17T07:00:00Z",
  "routeIds": ["510"],
  "stops":   [{"id", "name", "lat", "lon", "headsigns": [...]}],
  "trips":   {tripId: {"headsign", "direction", "service"}},
  "schedule": {stopId: [[tripId, secondsAfterServiceDayStart, stopSequence], ...]},  # sorted by time
  "calendar": {serviceId: {"days": [mon..sun as 0/1], "start": "YYYYMMDD", "end": "YYYYMMDD"}},
  "calendarDates": {serviceId: {"added": ["YYYYMMDD"], "removed": ["YYYYMMDD"]}}
}
"""

from __future__ import annotations

import csv
import io
import re
import time
import zipfile
from collections import defaultdict
from datetime import datetime, timezone
from pathlib import Path
from typing import Iterable, Iterator

from .timeutil import parse_gtfs_time

STATIC_URL = "https://www.sdmts.com/google_transit_files/google_transit.zip"

# MTS publishes the Blue Line as route 510. Name matching is a fallback.
BLUE_LINE_SHORT_NAMES = frozenset({"510", "Blue"})
TRAM_ROUTE_TYPE = "0"

# Blue Line stations that serve UCSD and the UTC area. Matched case-insensitively
# against stop_name, and only for stops the Blue Line actually serves, so a
# bus stop named "UC San Diego ..." is never picked up.
UCSD_KEYWORDS = (
    "uc san diego",
    "ucsd",
    "va medical",
    "executive dr",
    "nobel dr",
    "utc",
)

DAYS = ("monday", "tuesday", "wednesday", "thursday", "friday", "saturday", "sunday")


class GtfsError(RuntimeError):
    pass


# ---------- I/O ----------

def download(dest: Path, url: str = STATIC_URL, max_age_s: int = 7 * 86400) -> Path:
    """Download the GTFS zip unless a fresh copy already exists."""
    import requests  # local import keeps pure functions dependency-free

    if dest.exists() and time.time() - dest.stat().st_mtime < max_age_s:
        return dest
    resp = requests.get(url, timeout=120)
    resp.raise_for_status()
    if not resp.content.startswith(b"PK"):
        raise GtfsError("Downloaded GTFS is not a zip file")
    dest.parent.mkdir(parents=True, exist_ok=True)
    tmp = dest.with_suffix(".tmp")
    tmp.write_bytes(resp.content)
    tmp.replace(dest)  # atomic, so a failed download never leaves a broken cache
    return dest


def iter_table(zf: zipfile.ZipFile, name: str) -> Iterator[dict]:
    """Stream rows of a GTFS table. Missing optional tables yield nothing."""
    if name not in zf.namelist():
        return
    with zf.open(name) as raw:
        reader = csv.DictReader(io.TextIOWrapper(raw, encoding="utf-8-sig"))
        for row in reader:
            yield {k.strip(): (v or "").strip() for k, v in row.items() if k}


# ---------- pure logic ----------

def find_blue_line(routes: Iterable[dict]) -> set[str]:
    """MTS (Dec 2026): route_id=510, route_short_name=Blue, long name 'San Ysidro - UTC'."""
    routes = list(routes)
    ids = {n.lower() for n in BLUE_LINE_SHORT_NAMES}
    candidates = [
        r for r in routes
        if r.get("route_id", "").lower() in ids
        or r.get("route_short_name", "").lower() in ids
        or "blue line" in r.get("route_long_name", "").lower()
    ]
    trams = [r for r in candidates if r.get("route_type") == TRAM_ROUTE_TYPE]
    chosen = trams or candidates
    if not chosen:
        raise GtfsError("Blue Line not found in routes.txt")
    return {r["route_id"] for r in chosen}


def matches_keywords(name: str, keywords: Iterable[str] = UCSD_KEYWORDS) -> bool:
    """Whole-word match, so 'utc' does not match 'Hutchison'."""
    lowered = name.lower()
    return any(re.search(rf"\b{re.escape(k)}", lowered) for k in keywords)


def build_static(zip_path: Path, keywords: Iterable[str] = UCSD_KEYWORDS) -> dict:
    keywords = tuple(k.lower() for k in keywords)
    with zipfile.ZipFile(zip_path) as zf:
        route_ids = find_blue_line(iter_table(zf, "routes.txt"))

        blue_trips = {
            t["trip_id"]: t for t in iter_table(zf, "trips.txt") if t.get("route_id") in route_ids
        }
        if not blue_trips:
            raise GtfsError("No Blue Line trips found in trips.txt")

        stops_by_id = {s["stop_id"]: s for s in iter_table(zf, "stops.txt")}
        target_stop_ids = {
            sid for sid, s in stops_by_id.items() if matches_keywords(s.get("stop_name", ""), keywords)
        }

        schedule: dict[str, list[list]] = defaultdict(list)
        last_seq: dict[str, int] = {}
        for st in iter_table(zf, "stop_times.txt"):  # largest file, streamed
            tid = st.get("trip_id")
            if tid not in blue_trips:
                continue
            seq_all = int(st.get("stop_sequence") or 0)
            if seq_all > last_seq.get(tid, -1):
                last_seq[tid] = seq_all
            sid = st.get("stop_id")
            if sid not in target_stop_ids:
                continue
            t = st.get("arrival_time") or st.get("departure_time")
            if not t:
                continue  # untimed stop; GTFS allows interpolation, we skip it
            seq = int(st.get("stop_sequence") or 0)
            schedule[sid].append([tid, parse_gtfs_time(t), seq])

        # A trip's final stop is drop-off only: riders can't board it there.
        for sid in list(schedule):
            schedule[sid] = [row for row in schedule[sid] if row[2] != last_seq[row[0]]]
            if not schedule[sid]:
                del schedule[sid]

        if not schedule:
            raise GtfsError("No Blue Line stop times at UCSD stops (check UCSD_KEYWORDS)")

        used_trips = {row[0] for rows in schedule.values() for row in rows}
        trips = {
            tid: {
                "headsign": blue_trips[tid].get("trip_headsign") or "Blue Line",
                "direction": int(blue_trips[tid].get("direction_id") or 0),
                "service": blue_trips[tid]["service_id"],
            }
            for tid in sorted(used_trips)
        }
        services = {t["service"] for t in trips.values()}

        calendar = {
            c["service_id"]: {
                "days": [int(c.get(d) or 0) for d in DAYS],
                "start": c["start_date"],
                "end": c["end_date"],
            }
            for c in iter_table(zf, "calendar.txt")
            if c.get("service_id") in services
        }

        calendar_dates: dict[str, dict[str, list[str]]] = {}
        for cd in iter_table(zf, "calendar_dates.txt"):
            sid = cd.get("service_id")
            if sid not in services:
                continue
            entry = calendar_dates.setdefault(sid, {"added": [], "removed": []})
            key = "added" if cd.get("exception_type") == "1" else "removed"
            entry[key].append(cd["date"])

    stops = []
    for sid in sorted(schedule, key=lambda s: stops_by_id[s].get("stop_name", "")):
        schedule[sid].sort(key=lambda row: row[1])
        s = stops_by_id[sid]
        headsigns = sorted({trips[row[0]]["headsign"] for row in schedule[sid]})
        stops.append({
            "id": sid,
            "name": s.get("stop_name", sid),
            "lat": float(s["stop_lat"]) if s.get("stop_lat") else None,
            "lon": float(s["stop_lon"]) if s.get("stop_lon") else None,
            "headsigns": headsigns,
        })

    return {
        "version": 1,
        "generatedAt": datetime.now(timezone.utc).strftime("%Y-%m-%dT%H:%M:%SZ"),
        "routeIds": sorted(route_ids),
        "stops": stops,
        "trips": trips,
        "schedule": dict(schedule),
        "calendar": calendar,
        "calendarDates": calendar_dates,
    }


def find_stops(static: dict, query: str) -> list[dict]:
    """Match by exact stop ID first, otherwise by case-insensitive name keyword."""
    exact = [s for s in static["stops"] if s["id"] == query]
    if exact:
        return exact
    q = query.lower()
    return [s for s in static["stops"] if q in s["name"].lower()]
