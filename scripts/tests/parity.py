"""Golden fixtures shared by the Python data layer and the TypeScript Worker.

Python (M1) is the reference implementation. This module runs the M1 logic on
the synthetic network from conftest.py and writes the inputs and expected
outputs to backend/test/fixtures/parity/. The Vitest suite replays the same
inputs (including real protobuf bytes) and must produce identical results.

    cd scripts && python tests/parity.py          # regenerate after changing M1 logic

tests/test_parity.py fails if the committed files are out of date.
"""

from __future__ import annotations

import json
import sys
import tempfile
from datetime import date
from pathlib import Path

HERE = Path(__file__).resolve().parent
sys.path[:0] = [str(HERE), str(HERE.parent)]

from google.transit import gtfs_realtime_pb2 as rt  # noqa: E402

from conftest import CENTRAL, GILMAN, NOBEL, UTC_STOP, local, make_feed, write_gtfs_zip  # noqa: E402
from rushsd.gtfs_static import build_static  # noqa: E402
from rushsd.realtime import blue_line_alerts, merged_arrivals  # noqa: E402
from rushsd.schedule import active_services  # noqa: E402
from rushsd.timeutil import local_date, service_day_start  # noqa: E402

OUT_DIR = HERE.parent.parent / "backend" / "test" / "fixtures" / "parity"
FIXED_GENERATED_AT = "2026-12-15T08:00:00Z"

WED_0750 = local(2026, 12, 16, 7, 50)

# (name, stop, now, feed spec or None, horizon or None)
ARRIVAL_CASES = [
    ("schedule_only", CENTRAL, WED_0750, None, None),
    ("schedule_past_excluded", CENTRAL, local(2026, 12, 16, 8, 6), None, None),
    ("schedule_after_midnight", CENTRAL, local(2026, 12, 17, 0, 5), None, None),
    ("schedule_saturday_after_midnight", CENTRAL, local(2026, 12, 19, 0, 5), None, None),
    ("schedule_christmas_night", CENTRAL, local(2026, 12, 26, 0, 5), None, None),
    ("schedule_weekend", CENTRAL, local(2026, 12, 19, 8, 30), None, None),
    ("schedule_holiday_uses_weekend", CENTRAL, local(2026, 12, 25, 8, 30), None, None),
    ("schedule_nobel", NOBEL, WED_0750, None, None),
    ("schedule_utc_terminal_hidden", UTC_STOP, WED_0750, None, None),
    ("schedule_dst_fall_back", CENTRAL, local(2026, 11, 2, 7, 50), None, None),
    ("schedule_dst_spring_forward", CENTRAL, local(2027, 3, 15, 7, 50), None, None),
    ("live_absolute_time", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "time": local(2026, 12, 16, 8, 7)}]}], None),
    ("live_delay_only", CENTRAL, WED_0750,
     [{"trip_id": "T_WK3", "updates": [{"stop_id": CENTRAL, "seq": 3, "delay": 180}]}], None),
    ("live_delay_propagates", CENTRAL, WED_0750,
     [{"trip_id": "T_WK2", "updates": [{"stop_id": UTC_STOP, "seq": 1, "delay": 120}]}], None),
    ("live_no_backward_propagation", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "updates": [{"stop_id": NOBEL, "seq": 3, "delay": 600}]}], None),
    ("live_trip_level_delay", CENTRAL, WED_0750, [{"trip_id": "T_WK1", "delay": 60}], None),
    ("live_early_negative_delay", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": -90}]}], None),
    ("live_canceled_and_skipped", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "canceled": True},
      {"trip_id": "T_WK3", "updates": [{"stop_id": CENTRAL, "seq": 3, "skipped": True}]}], None),
    ("live_mixed_with_schedule", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 0}]}], None),
    ("live_start_date_mismatch", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "start_date": "20261215", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 600}]}], None),
    ("live_start_date_match", CENTRAL, WED_0750,
     [{"trip_id": "T_WK1", "start_date": "20261216", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 60}]}], None),
    ("live_late_trip_from_past", CENTRAL, local(2026, 12, 16, 8, 7),
     [{"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 300}]}], None),
    ("live_non_blue_ignored", CENTRAL, WED_0750,
     [{"trip_id": "T_BUS", "route_id": "201", "updates": [{"stop_id": CENTRAL, "time": local(2026, 12, 16, 7, 55)}]}], None),
    ("live_added_trip", CENTRAL, WED_0750,
     [{"trip_id": "EXTRA1", "updates": [{"stop_id": CENTRAL, "time": local(2026, 12, 16, 8, 0)}]}], None),
    ("live_short_horizon", CENTRAL, WED_0750, [], 20 * 60),
    ("live_after_midnight_delay", CENTRAL, local(2026, 12, 17, 0, 5),
     [{"trip_id": "T_LATE", "start_date": "20261216", "updates": [{"stop_id": UTC_STOP, "seq": 1, "delay": 240}]}], None),
]

SERVICE_DAY_DATES = [date(2026, 12, 16), date(2026, 11, 1), date(2026, 11, 2), date(2027, 3, 14),
                     date(2027, 3, 15), date(2026, 6, 30), date(2026, 12, 31)]
ACTIVE_SERVICE_DATES = [date(2026, 12, 16), date(2026, 12, 19), date(2026, 12, 20), date(2026, 12, 25),
                        date(2025, 6, 1)]
LOCAL_DATE_EPOCHS = [WED_0750, local(2026, 12, 16, 23, 59), local(2026, 12, 17, 0, 0),
                     local(2026, 11, 1, 1, 30), local(2027, 3, 14, 3, 0)]


def _alerts_feed(now: int) -> rt.FeedMessage:
    feed = rt.FeedMessage()
    feed.header.gtfs_realtime_version = "2.0"
    feed.header.timestamp = now

    def add(ent_id, header, route=None, stop=None, start=0, end=0, lang="en"):
        ent = feed.entity.add()
        ent.id = ent_id
        ie = ent.alert.informed_entity.add()
        if route:
            ie.route_id = route
        if stop:
            ie.stop_id = stop
        ent.alert.header_text.translation.add(text=header, language=lang)
        ent.alert.description_text.translation.add(text=header + " details", language=lang)
        if start or end:
            p = ent.alert.active_period.add()
            if start:
                p.start = start
            if end:
                p.end = end

    add("a1", "Blue Line delays", route="510")
    add("a2", "Bus detour", route="201")
    add("a3", "Old Blue Line work", route="510", start=now - 7200, end=now - 3600)
    add("a4", "Central elevator out", stop=CENTRAL, start=now - 60)
    add("a5", "Gilman stop moved", stop=GILMAN)
    add("a6", "Retrasos", route="510", lang="es")
    add("a7", "Future work", route="510", start=now + 3600, end=now + 7200)
    return feed


def build_fixtures() -> dict[str, bytes]:
    """Filename (relative to OUT_DIR) -> exact file bytes."""
    with tempfile.TemporaryDirectory() as tmp:
        static = build_static(write_gtfs_zip(Path(tmp) / "gtfs.zip"))
    static["generatedAt"] = FIXED_GENERATED_AT

    files: dict[str, bytes] = {"static.json": (json.dumps(static, indent=1, sort_keys=True) + "\n").encode()}
    arrivals = []
    for name, stop, now, spec, horizon in ARRIVAL_CASES:
        feed = None
        feed_file = None
        if spec is not None:
            feed = make_feed(*spec, timestamp=now - 10)
            feed_file = f"feeds/{name}.pb"
            files[feed_file] = feed.SerializeToString()
        kwargs = {"horizon_s": horizon} if horizon else {}
        result = merged_arrivals(static, stop, now, feed, **kwargs)
        arrivals.append({
            "name": name, "stopId": stop, "now": now, "horizon": horizon, "feed": feed_file,
            "expected": [a.to_api() for a in result],
        })

    alerts_now = WED_0750
    files["feeds/alerts.pb"] = _alerts_feed(alerts_now).SerializeToString()

    cases = {
        "arrivals": arrivals,
        "alerts": {"now": alerts_now, "feed": "feeds/alerts.pb",
                   "expected": blue_line_alerts(_alerts_feed(alerts_now), static, now=alerts_now)},
        "serviceDayStart": [{"date": d.strftime("%Y%m%d"), "expected": service_day_start(d)}
                            for d in SERVICE_DAY_DATES],
        "activeServices": [{"date": d.strftime("%Y%m%d"), "expected": sorted(active_services(static, d))}
                           for d in ACTIVE_SERVICE_DATES],
        "localDate": [{"epoch": e, "expected": local_date(e).strftime("%Y%m%d")} for e in LOCAL_DATE_EPOCHS],
    }
    files["cases.json"] = (json.dumps(cases, indent=1, sort_keys=True) + "\n").encode()
    return files


def write(out_dir: Path = OUT_DIR) -> None:
    for rel, data in build_fixtures().items():
        path = out_dir / rel
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_bytes(data)
    print(f"Wrote parity fixtures to {out_dir}")


if __name__ == "__main__":
    write()
