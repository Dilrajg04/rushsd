"""RushSD command line.

    python -m rushsd build-static            # download schedule, write data/ucsd_blue_line.json
    python -m rushsd stops                   # list UCSD Blue Line stops
    python -m rushsd arrivals --stop Central # next trolleys (live if MTS_API_KEY is set)
    python -m rushsd alerts                  # active Blue Line alerts (needs MTS_ALERTS_KEY)
"""

from __future__ import annotations

import argparse
import json
import os
import sys
import time
from datetime import datetime
from pathlib import Path
from typing import Optional

from . import gtfs_static, realtime
from .timeutil import AGENCY_TZ

ROOT = Path(__file__).resolve().parent.parent  # scripts/
DATA_DIR = ROOT / "data"
DEFAULT_STATIC = DATA_DIR / "ucsd_blue_line.json"
DEFAULT_ZIP = DATA_DIR / "mts_gtfs.zip"


def load_dotenv(path: Path = ROOT / ".env") -> None:
    """Minimal .env loader (KEY=VALUE lines). Real env vars win."""
    if not path.exists():
        return
    for line in path.read_text().splitlines():
        line = line.strip()
        if not line or line.startswith("#") or "=" not in line:
            continue
        key, value = line.split("=", 1)
        os.environ.setdefault(key.strip(), value.strip().strip('"').strip("'"))


def load_static(path: Path) -> dict:
    if not path.exists():
        print(f"{path.name} not found, building it first...", file=sys.stderr)
        build(path, DEFAULT_ZIP)
    return json.loads(path.read_text())


def build(out: Path, zip_path: Path, gtfs: Optional[Path] = None) -> dict:
    source = gtfs or gtfs_static.download(zip_path)
    static = gtfs_static.build_static(source)
    out.parent.mkdir(parents=True, exist_ok=True)
    out.write_text(json.dumps(static, separators=(",", ":")))
    return static


def fmt_time(epoch: int) -> str:
    return datetime.fromtimestamp(epoch, AGENCY_TZ).strftime("%-I:%M %p")


# ---------- commands ----------

def cmd_build_static(args) -> int:
    static = build(Path(args.out), DEFAULT_ZIP, Path(args.gtfs) if args.gtfs else None)
    n_times = sum(len(v) for v in static["schedule"].values())
    size_kb = Path(args.out).stat().st_size / 1024
    print(f"Blue Line route IDs: {', '.join(static['routeIds'])}")
    print(f"UCSD stops: {len(static['stops'])}  trips: {len(static['trips'])}  stop times: {n_times}")
    print(f"Wrote {args.out} ({size_kb:.0f} KB)")
    return 0


def cmd_stops(args) -> int:
    static = load_static(Path(args.static))
    for s in static["stops"]:
        print(f"{s['id']:>10}  {s['name']:<45} to {', '.join(s['headsigns'])}")
    return 0


def cmd_arrivals(args) -> int:
    static = load_static(Path(args.static))
    stops = gtfs_static.find_stops(static, args.stop)
    if not stops:
        print(f'No UCSD Blue Line stop matches "{args.stop}". Run `stops` to see options.', file=sys.stderr)
        return 2

    now = int(args.now) if args.now else int(time.time())
    feed, source, note = None, "schedule", None
    key = os.environ.get("MTS_API_KEY")
    if args.feed:
        feed = realtime.parse_feed(Path(args.feed).read_bytes())
        source = "live"
    elif key:
        try:
            feed = realtime.parse_feed(realtime.fetch_trip_updates(key))
            source = "live"
        except Exception as e:  # network, HTTP or decode error: fall back, never crash
            note = f"Live feed unavailable ({type(e).__name__}); showing schedule."
    else:
        note = "MTS_API_KEY not set; showing schedule."

    results = []
    for s in stops:
        arrivals = realtime.merged_arrivals(static, s["id"], now, feed)
        if args.headsign:
            arrivals = [a for a in arrivals if args.headsign.lower() in a.headsign.lower()]
        results.append({
            "stopId": s["id"],
            "stopName": s["name"],
            "generatedAt": now,
            "source": source,
            "feedTimestamp": feed.header.timestamp if feed is not None and feed.header.timestamp else None,
            "arrivals": [a.to_api() for a in arrivals[: args.limit]],
        })

    if args.json:
        print(json.dumps(results if len(results) > 1 else results[0], indent=2))
        return 0

    if note:
        print(note, file=sys.stderr)
    for r in results:
        print(f"\n{r['stopName']}  [{r['source']}]")
        if not r["arrivals"]:
            print("  No upcoming Blue Line trolleys in the next 3 hours.")
        for a in r["arrivals"]:
            mins = max(0, round((a["arrivalTime"] - now) / 60))
            eta = "Now" if mins == 0 else f"{mins} min"
            tag = "" if a["source"] == "live" else " (sched)"
            delay = a.get("delaySeconds")
            late = f" +{round(delay / 60)}m late" if delay and delay >= 60 else ""
            print(f"  {eta:>7}  {fmt_time(a['arrivalTime']):>8}  to {a['headsign']}{tag}{late}")
    print()
    return 0


def cmd_alerts(args) -> int:
    static = load_static(Path(args.static))
    key = os.environ.get("MTS_ALERTS_KEY")
    if not key:
        print("Set MTS_ALERTS_KEY (listed on the MTS Real Time Data page).", file=sys.stderr)
        return 2
    feed = realtime.parse_feed(realtime.fetch_alerts(key))
    alerts = realtime.blue_line_alerts(feed, static, now=int(time.time()))
    if args.json:
        print(json.dumps({"alerts": alerts}, indent=2))
    elif not alerts:
        print("No active Blue Line alerts.")
    else:
        for a in alerts:
            print(f"- {a['header']}\n  {a['description']}\n")
    return 0


def main(argv: Optional[list[str]] = None) -> int:
    load_dotenv()
    p = argparse.ArgumentParser(prog="rushsd", description="RushSD data tools")
    p.add_argument("--static", default=str(DEFAULT_STATIC), help="path to ucsd_blue_line.json")
    sub = p.add_subparsers(dest="cmd", required=True)

    b = sub.add_parser("build-static", help="download GTFS and build the UCSD Blue Line slice")
    b.add_argument("--out", default=str(DEFAULT_STATIC))
    b.add_argument("--gtfs", help="use a local GTFS zip instead of downloading")
    b.set_defaults(func=cmd_build_static)

    s = sub.add_parser("stops", help="list UCSD Blue Line stops")
    s.set_defaults(func=cmd_stops)

    a = sub.add_parser("arrivals", help="next arrivals")
    a.add_argument("--stop", default="UC San Diego", help="stop ID or name keyword")
    a.add_argument("--headsign", help="filter by direction, e.g. 'San Ysidro'")
    a.add_argument("--limit", type=int, default=5)
    a.add_argument("--json", action="store_true", help="print API-shaped JSON")
    a.add_argument("--feed", help=argparse.SUPPRESS)  # local .pb file, for testing/replay
    a.add_argument("--now", help=argparse.SUPPRESS)   # epoch seconds, for testing
    a.set_defaults(func=cmd_arrivals)

    al = sub.add_parser("alerts", help="active Blue Line alerts")
    al.add_argument("--json", action="store_true")
    al.set_defaults(func=cmd_alerts)

    args = p.parse_args(argv)
    return args.func(args)
