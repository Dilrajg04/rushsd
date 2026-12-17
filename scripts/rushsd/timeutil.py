"""GTFS time helpers.

GTFS stop times are measured from the *service day start*, which the spec
defines as "noon minus 12 hours" local time. On normal days that is midnight;
on DST change days it is shifted by an hour, which is exactly what the
published schedule assumes.
"""

from __future__ import annotations

from datetime import date, datetime
from zoneinfo import ZoneInfo

AGENCY_TZ = ZoneInfo("America/Los_Angeles")


def parse_gtfs_time(value: str) -> int:
    """'25:10:00' -> 90600. Hours may exceed 23 for after-midnight trips."""
    h, m, s = (int(p) for p in value.strip().split(":"))
    return h * 3600 + m * 60 + s


def service_day_start(day: date, tz: ZoneInfo = AGENCY_TZ) -> int:
    """Epoch seconds of 'noon minus 12h' on the given service date."""
    noon = datetime(day.year, day.month, day.day, 12, 0, tzinfo=tz)
    # Subtract in absolute seconds. `noon - timedelta(hours=12)` on an aware
    # datetime is wall-clock math and would silently give midnight on DST days.
    return int(noon.timestamp()) - 12 * 3600


def parse_service_date(yyyymmdd: str) -> date:
    return date(int(yyyymmdd[0:4]), int(yyyymmdd[4:6]), int(yyyymmdd[6:8]))


def local_date(epoch: int, tz: ZoneInfo = AGENCY_TZ) -> date:
    return datetime.fromtimestamp(epoch, tz).date()
