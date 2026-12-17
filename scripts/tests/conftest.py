"""Synthetic GTFS + GTFS-RT fixtures that mimic MTS data.

Network: none. Every test runs offline and deterministically.

Mini network (stop_sequence in brackets):
  T_WK1  510 weekday  -> San Ysidro : UTC 08:00 [1], Central 08:05 [2], Nobel 08:10 [3], Hutchison 08:20 [4], Old Town 08:30 [5]
  T_WK2  510 weekday  -> San Ysidro : UTC 08:20 [1], Central 08:25 [2], Nobel 08:30 [3]
  T_WK3  510 weekday  -> UTC        : Old Town 07:30 [1], Nobel 08:05 [2], Central 08:10 [3], UTC 08:15 [4]
  T_LATE 510 weekday  -> San Ysidro : UTC 24:10 [1], Central 24:15 [2], Nobel 24:20 [3]  (after midnight)
  T_WE1  510 weekend  -> San Ysidro : Central 09:00 [1], Nobel 09:05 [2]
  T_ORG  520 weekday  Orange Line   : Old Town 08:00 [1]
  T_BUS  201 weekday  bus           : Gilman 08:00 [1]
Holiday: 2026-12-25 (Fri) weekday service removed, weekend service added.
"""

from __future__ import annotations

import csv
import io
import zipfile
from datetime import datetime
from pathlib import Path

import pytest
from google.transit import gtfs_realtime_pb2 as rt

from rushsd.gtfs_static import build_static
from rushsd.timeutil import AGENCY_TZ

CENTRAL = "75071"
NOBEL = "75072"
UTC_STOP = "75070"
OLD_TOWN = "75010"
HUTCHISON = "75020"
GILMAN = "11111"


def local(y, mo, d, h=0, mi=0) -> int:
    return int(datetime(y, mo, d, h, mi, tzinfo=AGENCY_TZ).timestamp())


def _csv(rows: list[dict]) -> str:
    buf = io.StringIO()
    w = csv.DictWriter(buf, fieldnames=list(rows[0].keys()))
    w.writeheader()
    w.writerows(rows)
    return buf.getvalue()


def _st(trip, stop, t, seq):
    return {"trip_id": trip, "arrival_time": t, "departure_time": t, "stop_id": stop, "stop_sequence": seq}


TABLES = {
    "routes.txt": [
        {"route_id": "510", "route_short_name": "510", "route_long_name": "Blue Line", "route_type": "0"},
        {"route_id": "520", "route_short_name": "520", "route_long_name": "Orange Line", "route_type": "0"},
        {"route_id": "201", "route_short_name": "201", "route_long_name": "SuperLoop", "route_type": "3"},
    ],
    "stops.txt": [
        {"stop_id": CENTRAL, "stop_name": "UC San Diego Central Campus Station", "stop_lat": "32.8795", "stop_lon": "-117.2343"},
        {"stop_id": NOBEL, "stop_name": "Nobel Dr Station", "stop_lat": "32.8670", "stop_lon": "-117.2240"},
        {"stop_id": UTC_STOP, "stop_name": "UTC Transit Center", "stop_lat": "32.8710", "stop_lon": "-117.2110"},
        {"stop_id": OLD_TOWN, "stop_name": "Old Town Transit Center", "stop_lat": "32.7550", "stop_lon": "-117.1990"},
        {"stop_id": HUTCHISON, "stop_name": "Hutchison St Station", "stop_lat": "32.8000", "stop_lon": "-117.2000"},
        {"stop_id": GILMAN, "stop_name": "UC San Diego Gilman Dr & Myers Dr", "stop_lat": "32.8770", "stop_lon": "-117.2370"},
    ],
    "trips.txt": [
        {"route_id": "510", "service_id": "WKDY", "trip_id": "T_WK1", "trip_headsign": "San Ysidro", "direction_id": "0"},
        {"route_id": "510", "service_id": "WKDY", "trip_id": "T_WK2", "trip_headsign": "San Ysidro", "direction_id": "0"},
        {"route_id": "510", "service_id": "WKDY", "trip_id": "T_WK3", "trip_headsign": "UTC", "direction_id": "1"},
        {"route_id": "510", "service_id": "WKDY", "trip_id": "T_LATE", "trip_headsign": "San Ysidro", "direction_id": "0"},
        {"route_id": "510", "service_id": "WKND", "trip_id": "T_WE1", "trip_headsign": "San Ysidro", "direction_id": "0"},
        {"route_id": "520", "service_id": "WKDY", "trip_id": "T_ORG", "trip_headsign": "El Cajon", "direction_id": "0"},
        {"route_id": "201", "service_id": "WKDY", "trip_id": "T_BUS", "trip_headsign": "Loop", "direction_id": "0"},
    ],
    "stop_times.txt": [
        _st("T_WK1", UTC_STOP, "08:00:00", 1), _st("T_WK1", CENTRAL, "08:05:00", 2),
        _st("T_WK1", NOBEL, "08:10:00", 3), _st("T_WK1", HUTCHISON, "08:20:00", 4),
        _st("T_WK1", OLD_TOWN, "08:30:00", 5),
        _st("T_WK2", UTC_STOP, "08:20:00", 1), _st("T_WK2", CENTRAL, "08:25:00", 2),
        _st("T_WK2", NOBEL, "08:30:00", 3),
        _st("T_WK3", OLD_TOWN, "07:30:00", 1), _st("T_WK3", NOBEL, "08:05:00", 2),
        _st("T_WK3", CENTRAL, "08:10:00", 3), _st("T_WK3", UTC_STOP, "08:15:00", 4),
        _st("T_LATE", UTC_STOP, "24:10:00", 1), _st("T_LATE", CENTRAL, "24:15:00", 2),
        _st("T_LATE", NOBEL, "24:20:00", 3),
        _st("T_WE1", CENTRAL, "09:00:00", 1), _st("T_WE1", NOBEL, "09:05:00", 2),
        _st("T_ORG", OLD_TOWN, "08:00:00", 1),
        _st("T_BUS", GILMAN, "08:00:00", 1),
    ],
    "calendar.txt": [
        {"service_id": "WKDY", "monday": "1", "tuesday": "1", "wednesday": "1", "thursday": "1",
         "friday": "1", "saturday": "0", "sunday": "0", "start_date": "20260101", "end_date": "20271231"},
        {"service_id": "WKND", "monday": "0", "tuesday": "0", "wednesday": "0", "thursday": "0",
         "friday": "0", "saturday": "1", "sunday": "1", "start_date": "20260101", "end_date": "20271231"},
    ],
    "calendar_dates.txt": [
        {"service_id": "WKDY", "date": "20261225", "exception_type": "2"},
        {"service_id": "WKND", "date": "20261225", "exception_type": "1"},
    ],
}


def write_gtfs_zip(path: Path, tables: dict = TABLES) -> Path:
    with zipfile.ZipFile(path, "w") as zf:
        for name, rows in tables.items():
            zf.writestr(name, _csv(rows))
    return path


@pytest.fixture
def gtfs_zip(tmp_path) -> Path:
    return write_gtfs_zip(tmp_path / "gtfs.zip")


@pytest.fixture
def static(gtfs_zip) -> dict:
    return build_static(gtfs_zip)


# ---------- GTFS-RT builders ----------

def make_feed(*trip_updates: dict, timestamp: int = 0) -> rt.FeedMessage:
    """Each dict: trip_id, route_id='510', start_date='', canceled=False, delay=None,
    updates=[{stop_id, seq, time, delay, skipped}]"""
    feed = rt.FeedMessage()
    feed.header.gtfs_realtime_version = "2.0"
    feed.header.timestamp = timestamp
    for i, spec in enumerate(trip_updates):
        ent = feed.entity.add()
        ent.id = f"e{i}"
        tu = ent.trip_update
        tu.trip.trip_id = spec["trip_id"]
        tu.trip.route_id = spec.get("route_id", "510")
        if spec.get("start_date"):
            tu.trip.start_date = spec["start_date"]
        if spec.get("canceled"):
            tu.trip.schedule_relationship = rt.TripDescriptor.CANCELED
        if spec.get("delay") is not None:
            tu.delay = spec["delay"]
        for u in spec.get("updates", []):
            stu = tu.stop_time_update.add()
            if u.get("stop_id"):
                stu.stop_id = u["stop_id"]
            if u.get("seq") is not None:
                stu.stop_sequence = u["seq"]
            if u.get("skipped"):
                stu.schedule_relationship = rt.TripUpdate.StopTimeUpdate.SKIPPED
            if u.get("time") is not None:
                stu.arrival.time = u["time"]
            if u.get("delay") is not None:
                stu.arrival.delay = u["delay"]
    return feed
