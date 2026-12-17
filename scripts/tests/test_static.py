import pytest

from rushsd.gtfs_static import GtfsError, build_static, find_blue_line, find_stops, matches_keywords
from rushsd.timeutil import parse_gtfs_time

from conftest import CENTRAL, GILMAN, HUTCHISON, NOBEL, OLD_TOWN, TABLES, UTC_STOP, write_gtfs_zip


def test_blue_line_is_510_and_excludes_other_trolley_lines():
    assert find_blue_line(TABLES["routes.txt"]) == {"510"}


def test_blue_line_matches_real_mts_routes_format():
    # Rows copied from the real MTS routes.txt (Dec 2026)
    real = [
        {"route_id": "4", "route_short_name": "4", "route_long_name": "12th & Imperial Trolley - Lomita Village", "route_type": "3"},
        {"route_id": "961", "route_short_name": "961", "route_long_name": "24th St Transit Center - Encanto Trolley", "route_type": "3"},
        {"route_id": "510", "route_short_name": "Blue", "route_long_name": "San Ysidro - UTC", "route_type": "0"},
        {"route_id": "AIR", "route_short_name": "", "route_long_name": "Old Town to Airport Shuttle", "route_type": "3"},
    ]
    assert find_blue_line(real) == {"510"}


def test_blue_line_missing_raises():
    with pytest.raises(GtfsError):
        find_blue_line([{"route_id": "1", "route_short_name": "1", "route_long_name": "Bus", "route_type": "3"}])


@pytest.mark.parametrize("name,expected", [
    ("UTC Transit Center", True),
    ("Hutchison St Station", False),  # 'utc' inside a word must not match
    ("UC San Diego Central Campus Station", True),
    ("Nobel Dr Station", True),
    ("Old Town Transit Center", False),
])
def test_keyword_matching(name, expected):
    assert matches_keywords(name) is expected


def test_static_includes_only_blue_line_ucsd_stops(static):
    ids = {s["id"] for s in static["stops"]}
    assert ids == {CENTRAL, NOBEL, UTC_STOP}
    assert GILMAN not in ids     # bus-only stop with a UCSD name
    assert OLD_TOWN not in ids   # Blue Line, but not UCSD
    assert HUTCHISON not in ids


def test_static_schedule_sorted_with_sequences(static):
    rows = static["schedule"][CENTRAL]
    times = [r[1] for r in rows]
    assert times == sorted(times)
    assert ["T_WK1", parse_gtfs_time("08:05:00"), 2] in rows
    assert ["T_LATE", parse_gtfs_time("24:15:00"), 2] in rows


def test_static_trips_calendar_and_headsigns(static):
    assert static["routeIds"] == ["510"]
    assert static["trips"]["T_WK3"] == {"headsign": "UTC", "direction": 1, "service": "WKDY"}
    assert "T_BUS" not in static["trips"] and "T_ORG" not in static["trips"]
    assert static["calendar"]["WKDY"]["days"] == [1, 1, 1, 1, 1, 0, 0]
    assert static["calendarDates"]["WKDY"]["removed"] == ["20261225"]
    central = next(s for s in static["stops"] if s["id"] == CENTRAL)
    assert central["headsigns"] == ["San Ysidro", "UTC"]
    assert central["lat"] == pytest.approx(32.8795)


def test_terminating_trips_excluded_at_final_stop(static):
    # T_WK3 ends at UTC (its last stop): not boardable there, so not listed
    utc_trips = {row[0] for row in static["schedule"][UTC_STOP]}
    assert "T_WK3" not in utc_trips
    assert {"T_WK1", "T_WK2", "T_LATE"} <= utc_trips
    utc = next(s for s in static["stops"] if s["id"] == UTC_STOP)
    assert utc["headsigns"] == ["San Ysidro"]
    # ...but T_WK3 still appears at Central, where it is mid-route
    assert "T_WK3" in {row[0] for row in static["schedule"][CENTRAL]}


def test_find_stops_by_id_and_keyword(static):
    assert [s["id"] for s in find_stops(static, CENTRAL)] == [CENTRAL]
    assert [s["id"] for s in find_stops(static, "central")] == [CENTRAL]
    assert find_stops(static, "nowhere") == []


def test_build_fails_clearly_without_ucsd_stops(tmp_path):
    tables = dict(TABLES)
    tables["stops.txt"] = [dict(s, stop_name="Somewhere Else") for s in TABLES["stops.txt"]]
    with pytest.raises(GtfsError, match="UCSD"):
        build_static(write_gtfs_zip(tmp_path / "g.zip", tables))


def test_parse_gtfs_time_past_midnight():
    assert parse_gtfs_time("25:10:00") == 25 * 3600 + 600
