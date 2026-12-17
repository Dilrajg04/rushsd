"""Schedule-based arrivals: the base layer that live data is merged onto."""

from __future__ import annotations

from dataclasses import dataclass
from datetime import date, timedelta

from .models import Arrival
from .timeutil import local_date, service_day_start

DEFAULT_HORIZON_S = 3 * 3600


@dataclass(frozen=True)
class ScheduledStop:
    trip_id: str
    service_date: str  # YYYYMMDD, matches GTFS-RT TripDescriptor.start_date
    stop_sequence: int
    scheduled_time: int  # epoch seconds


def active_services(static: dict, day: date) -> set[str]:
    """Service IDs running on `day`, applying calendar_dates exceptions."""
    ymd = day.strftime("%Y%m%d")
    weekday = day.weekday()  # Monday = 0, matches DAYS order
    active = {
        sid for sid, c in static.get("calendar", {}).items()
        if c["start"] <= ymd <= c["end"] and c["days"][weekday] == 1
    }
    for sid, ex in static.get("calendarDates", {}).items():
        if ymd in ex.get("added", []):
            active.add(sid)
        if ymd in ex.get("removed", []):
            active.discard(sid)
    return active


def scheduled_stops(static: dict, stop_id: str, start: int, end: int) -> list[ScheduledStop]:
    """Scheduled visits to `stop_id` with times in [start, end].

    Checks yesterday's service day too, because GTFS times past 24:00:00
    belong to the previous service date.
    """
    rows = static.get("schedule", {}).get(stop_id, [])
    trips = static.get("trips", {})
    first, last = local_date(start), local_date(end)
    days = []
    d = first - timedelta(days=1)
    while d <= last:
        days.append(d)
        d += timedelta(days=1)

    out: list[ScheduledStop] = []
    for day in days:
        services = active_services(static, day)
        if not services:
            continue
        base = service_day_start(day)
        ymd = day.strftime("%Y%m%d")
        for trip_id, secs, seq in rows:
            trip = trips.get(trip_id)
            if not trip or trip["service"] not in services:
                continue
            ts = base + secs
            if start <= ts <= end:
                out.append(ScheduledStop(trip_id, ymd, seq, ts))
    out.sort(key=lambda s: s.scheduled_time)
    return out


def scheduled_arrivals(
    static: dict,
    stop_id: str,
    now: int,
    horizon_s: int = DEFAULT_HORIZON_S,
) -> list[Arrival]:
    trips = static.get("trips", {})
    return [
        Arrival(
            arrival_time=s.scheduled_time,
            trip_id=s.trip_id,
            stop_id=stop_id,
            headsign=trips[s.trip_id]["headsign"],
            direction=trips[s.trip_id]["direction"],
            source="schedule",
        )
        for s in scheduled_stops(static, stop_id, now, now + horizon_s)
    ]
