"""GTFS-Realtime: parse MTS trip updates and merge them onto the schedule.

Why merge? Realtime feeds usually contain only trips that are already running.
UCSD is near the north end of the Blue Line, so many southbound trips have not
started yet when a rider checks. The correct answer is:

  * trip in the feed      -> live estimate (or dropped if canceled / stop skipped)
  * trip not in the feed  -> scheduled time, marked source="schedule"

Delay rules follow the GTFS-RT spec: an explicit update for our stop wins;
otherwise the delay of the latest earlier stop propagates forward; otherwise
the trip-level delay applies; otherwise we keep the scheduled time.
"""

from __future__ import annotations

from dataclasses import dataclass, field
from typing import Optional

from google.transit import gtfs_realtime_pb2 as rt

from .models import Arrival
from .schedule import DEFAULT_HORIZON_S, scheduled_stops

TRIP_UPDATES_URL = "https://realtime.sdmts.com/api/api/gtfs_realtime/trip-updates-for-agency/MTS.pb"
# Published by MTS on its Real Time Data page (http, as listed there).
ALERTS_URL = "http://app.mecatran.com/utw/ws/gtfsfeed/alerts/sdmts"

# How far back to look for late trips that were scheduled before "now".
LATE_LOOKBACK_S = 45 * 60

_SKIPPED = rt.TripUpdate.StopTimeUpdate.SKIPPED
_CANCELED = rt.TripDescriptor.CANCELED


@dataclass
class StopUpdate:
    stop_id: str
    stop_sequence: Optional[int]
    time: Optional[int]
    delay: Optional[int]
    skipped: bool


@dataclass
class TripState:
    trip_id: str
    start_date: str
    canceled: bool
    trip_delay: Optional[int]
    updates: list[StopUpdate] = field(default_factory=list)


# ---------- I/O ----------

def fetch(url: str, params: Optional[dict] = None, timeout: int = 15) -> bytes:
    import requests

    resp = requests.get(url, params=params, timeout=timeout)
    resp.raise_for_status()
    return resp.content


def fetch_trip_updates(api_key: str) -> bytes:
    return fetch(TRIP_UPDATES_URL, {"key": api_key})


def fetch_alerts(api_key: str) -> bytes:
    return fetch(ALERTS_URL, {"apiKey": api_key})


# ---------- parsing ----------

def parse_feed(data: bytes) -> rt.FeedMessage:
    feed = rt.FeedMessage()
    feed.ParseFromString(data)
    return feed


def _event(stu: rt.TripUpdate.StopTimeUpdate) -> tuple[Optional[int], Optional[int]]:
    """(absolute time, delay) from arrival, falling back to departure."""
    for name in ("arrival", "departure"):
        if stu.HasField(name):
            ev = getattr(stu, name)
            t = ev.time if ev.HasField("time") and ev.time > 0 else None
            d = ev.delay if ev.HasField("delay") else None
            if t is not None or d is not None:
                return t, d
    return None, None


def trip_states(feed: rt.FeedMessage, static: dict) -> dict[str, TripState]:
    """Blue Line trip states keyed by trip_id."""
    route_ids = set(static.get("routeIds", []))
    known_trips = static.get("trips", {})
    states: dict[str, TripState] = {}

    for entity in feed.entity:
        if not entity.HasField("trip_update"):
            continue
        tu = entity.trip_update
        td = tu.trip
        is_blue = td.route_id in route_ids if td.route_id else td.trip_id in known_trips
        if not is_blue or not td.trip_id:
            continue

        updates = []
        for stu in tu.stop_time_update:
            t, d = _event(stu)
            updates.append(StopUpdate(
                stop_id=stu.stop_id,
                stop_sequence=stu.stop_sequence if stu.HasField("stop_sequence") else None,
                time=t,
                delay=d,
                skipped=stu.schedule_relationship == _SKIPPED,
            ))
        states[td.trip_id] = TripState(
            trip_id=td.trip_id,
            start_date=td.start_date,
            canceled=td.schedule_relationship == _CANCELED,
            trip_delay=tu.delay if tu.HasField("delay") else None,
            updates=updates,
        )
    return states


# ---------- estimation ----------

def estimate(state: TripState, stop_id: str, stop_sequence: int, scheduled: int):
    """Returns ("live", time, delay), ("schedule", time, None) or None (drop)."""
    if state.canceled:
        return None

    direct = next(
        (u for u in state.updates
         if u.stop_id == stop_id or (u.stop_sequence is not None and u.stop_sequence == stop_sequence)),
        None,
    )
    if direct is not None:
        if direct.skipped:
            return None
        if direct.time is not None:
            delay = direct.delay if direct.delay is not None else direct.time - scheduled
            return ("live", direct.time, delay)
        if direct.delay is not None:
            return ("live", scheduled + direct.delay, direct.delay)

    earlier = [
        u for u in state.updates
        if u.stop_sequence is not None and u.stop_sequence < stop_sequence
        and u.delay is not None and not u.skipped
    ]
    if earlier:
        delay = max(earlier, key=lambda u: u.stop_sequence).delay
        return ("live", scheduled + delay, delay)

    if state.trip_delay is not None:
        return ("live", scheduled + state.trip_delay, state.trip_delay)

    return ("schedule", scheduled, None)


def merged_arrivals(
    static: dict,
    stop_id: str,
    now: int,
    feed: Optional[rt.FeedMessage] = None,
    horizon_s: int = DEFAULT_HORIZON_S,
) -> list[Arrival]:
    """Upcoming arrivals at `stop_id`: schedule as the base, live data on top."""
    trips = static.get("trips", {})
    states = trip_states(feed, static) if feed is not None else {}
    window = scheduled_stops(static, stop_id, now - LATE_LOOKBACK_S, now + horizon_s)

    by_trip: dict[str, Arrival] = {}
    covered: set[str] = set()

    def keep(a: Arrival) -> None:
        if now <= a.arrival_time <= now + horizon_s:
            prev = by_trip.get(a.trip_id)
            if prev is None or a.arrival_time < prev.arrival_time:
                by_trip[a.trip_id] = a

    for s in window:
        trip = trips[s.trip_id]
        state = states.get(s.trip_id)
        if state and state.start_date and state.start_date != s.service_date:
            state = None  # same trip_id, different day
        if state is None:
            result = ("schedule", s.scheduled_time, None)
        else:
            covered.add(s.trip_id)
            result = estimate(state, stop_id, s.stop_sequence, s.scheduled_time)
        if result is None:
            continue
        source, ts, delay = result
        keep(Arrival(ts, s.trip_id, stop_id, trip["headsign"], trip["direction"], source, delay))

    # Trips in the feed with an explicit time at our stop but no schedule match
    # (added trips, or a different service date). Rare, but don't lose them.
    for tid, state in states.items():
        if tid in covered or state.canceled:
            continue
        for u in state.updates:
            if u.stop_id == stop_id and u.time is not None and not u.skipped:
                trip = trips.get(tid, {"headsign": "Blue Line", "direction": 0})
                keep(Arrival(u.time, tid, stop_id, trip["headsign"], trip["direction"], "live", u.delay))

    return sorted(by_trip.values())


# ---------- alerts ----------

def _active(alert: rt.Alert, now: Optional[int]) -> bool:
    if now is None or not alert.active_period:
        return True
    for p in alert.active_period:
        starts_ok = not p.start or p.start <= now
        ends_ok = not p.end or now <= p.end
        if starts_ok and ends_ok:
            return True
    return False


def blue_line_alerts(feed: rt.FeedMessage, static: dict, now: Optional[int] = None) -> list[dict]:
    """Active alerts that affect the Blue Line or one of our UCSD stops (API shape)."""
    route_ids = set(static.get("routeIds", []))
    stop_ids = {s["id"] for s in static.get("stops", [])}

    def text(ts: rt.TranslatedString) -> str:
        for tr in ts.translation:
            if tr.language in ("", "en", "en-US"):
                return tr.text
        return ts.translation[0].text if ts.translation else ""

    out = []
    for entity in feed.entity:
        if not entity.HasField("alert"):
            continue
        alert = entity.alert
        relevant = any(
            ie.route_id in route_ids or ie.stop_id in stop_ids
            for ie in alert.informed_entity
        )
        if not relevant or not _active(alert, now):
            continue
        period = alert.active_period[0] if alert.active_period else None
        out.append({
            "id": entity.id,
            "header": text(alert.header_text),
            "description": text(alert.description_text),
            "start": period.start if period and period.start else None,
            "end": period.end if period and period.end else None,
        })
    return out
