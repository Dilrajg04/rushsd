from google.transit import gtfs_realtime_pb2 as rt

from rushsd.realtime import blue_line_alerts, merged_arrivals, parse_feed

from conftest import CENTRAL, GILMAN, UTC_STOP, local, make_feed

NOW = local(2026, 12, 16, 7, 50)   # Wednesday
SVC = "20261216"


def by_trip(arrivals):
    return {a.trip_id: a for a in arrivals}


def test_no_feed_returns_pure_schedule(static):
    got = merged_arrivals(static, CENTRAL, NOW, feed=None)
    assert [a.trip_id for a in got] == ["T_WK1", "T_WK3", "T_WK2"]
    assert {a.source for a in got} == {"schedule"}


def test_absolute_time_at_our_stop_is_live_and_derives_delay(static):
    t = local(2026, 12, 16, 8, 7)
    feed = make_feed({"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "time": t}]})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK1"]
    assert (a.source, a.arrival_time, a.delay_seconds) == ("live", t, 120)


def test_delay_only_update_applies_to_schedule(static):
    feed = make_feed({"trip_id": "T_WK3", "updates": [{"stop_id": CENTRAL, "seq": 3, "delay": 180}]})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK3"]
    assert (a.source, a.arrival_time, a.delay_seconds) == ("live", local(2026, 12, 16, 8, 13), 180)


def test_delay_propagates_from_earlier_stop(static):
    # Update only at UTC (seq 1); Central is seq 2, so the delay carries forward
    feed = make_feed({"trip_id": "T_WK2", "updates": [{"stop_id": UTC_STOP, "seq": 1, "delay": 120}]})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK2"]
    assert (a.source, a.arrival_time) == ("live", local(2026, 12, 16, 8, 27))


def test_later_stop_delay_does_not_propagate_backwards(static):
    # Update at Nobel (seq 3) must not change Central (seq 2) for T_WK1
    feed = make_feed({"trip_id": "T_WK1", "updates": [{"stop_id": "75072", "seq": 3, "delay": 600}]})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK1"]
    assert (a.source, a.arrival_time) == ("schedule", local(2026, 12, 16, 8, 5))


def test_trip_level_delay(static):
    feed = make_feed({"trip_id": "T_WK1", "delay": 60})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK1"]
    assert (a.source, a.arrival_time) == ("live", local(2026, 12, 16, 8, 6))


def test_canceled_trip_and_skipped_stop_are_dropped(static):
    feed = make_feed(
        {"trip_id": "T_WK1", "canceled": True},
        {"trip_id": "T_WK3", "updates": [{"stop_id": CENTRAL, "seq": 3, "skipped": True}]},
    )
    assert [a.trip_id for a in merged_arrivals(static, CENTRAL, NOW, feed)] == ["T_WK2"]


def test_trips_missing_from_feed_stay_on_schedule(static):
    feed = make_feed({"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 0}]})
    got = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))
    assert got["T_WK1"].source == "live"
    assert got["T_WK2"].source == "schedule" and got["T_WK3"].source == "schedule"


def test_start_date_mismatch_is_not_applied(static):
    feed = make_feed({"trip_id": "T_WK1", "start_date": "20261215",
                      "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 600}]})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK1"]
    assert (a.source, a.arrival_time) == ("schedule", local(2026, 12, 16, 8, 5))


def test_matching_start_date_is_applied(static):
    feed = make_feed({"trip_id": "T_WK1", "start_date": SVC,
                      "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 60}]})
    assert by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK1"].source == "live"


def test_late_trip_scheduled_in_past_still_shows(static):
    now = local(2026, 12, 16, 8, 7)  # T_WK1 was due 08:05 but is 5 min late
    feed = make_feed({"trip_id": "T_WK1", "updates": [{"stop_id": CENTRAL, "seq": 2, "delay": 300}]})
    a = by_trip(merged_arrivals(static, CENTRAL, now, feed))["T_WK1"]
    assert a.arrival_time == local(2026, 12, 16, 8, 10)


def test_non_blue_line_trips_ignored(static):
    feed = make_feed({"trip_id": "T_BUS", "route_id": "201",
                      "updates": [{"stop_id": CENTRAL, "time": local(2026, 12, 16, 7, 55)}]})
    assert "T_BUS" not in by_trip(merged_arrivals(static, CENTRAL, NOW, feed))


def test_added_trip_with_explicit_time_is_included(static):
    t = local(2026, 12, 16, 8, 0)
    feed = make_feed({"trip_id": "EXTRA1", "updates": [{"stop_id": CENTRAL, "time": t}]})
    a = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["EXTRA1"]
    assert (a.source, a.arrival_time, a.headsign) == ("live", t, "Blue Line")
    assert merged_arrivals(static, CENTRAL, NOW, feed)[0].trip_id == "EXTRA1"  # sorted by time


def test_results_sorted_and_within_horizon(static):
    got = merged_arrivals(static, CENTRAL, NOW, make_feed(), horizon_s=20 * 60)
    assert [a.trip_id for a in got] == ["T_WK1", "T_WK3"]  # T_WK2 at 08:25 is past 20 min


def test_feed_roundtrip_through_bytes(static):
    feed = make_feed({"trip_id": "T_WK1", "delay": 60}, timestamp=NOW)
    parsed = parse_feed(feed.SerializeToString())
    assert parsed.header.timestamp == NOW
    assert by_trip(merged_arrivals(static, CENTRAL, NOW, parsed))["T_WK1"].source == "live"


def test_api_shape(static):
    feed = make_feed({"trip_id": "T_WK1", "delay": 60})
    live = by_trip(merged_arrivals(static, CENTRAL, NOW, feed))["T_WK1"].to_api()
    assert set(live) == {"tripId", "arrivalTime", "headsign", "direction", "source", "delaySeconds"}
    sched = by_trip(merged_arrivals(static, CENTRAL, NOW, None))["T_WK1"].to_api()
    assert "delaySeconds" not in sched


# ---------- alerts ----------

def _alert(feed, ent_id, header, route=None, stop=None, start=0, end=0):
    ent = feed.entity.add()
    ent.id = ent_id
    ie = ent.alert.informed_entity.add()
    if route:
        ie.route_id = route
    if stop:
        ie.stop_id = stop
    ent.alert.header_text.translation.add(text=header, language="en")
    ent.alert.description_text.translation.add(text=header + " details", language="en")
    if start or end:
        p = ent.alert.active_period.add()
        if start:
            p.start = start
        if end:
            p.end = end


def test_alerts_filtered_to_blue_line_and_active(static):
    feed = rt.FeedMessage()
    feed.header.gtfs_realtime_version = "2.0"
    _alert(feed, "a1", "Blue Line delays", route="510")
    _alert(feed, "a2", "Bus detour", route="201")
    _alert(feed, "a3", "Old Blue Line work", route="510", start=NOW - 7200, end=NOW - 3600)
    _alert(feed, "a4", "Central elevator out", stop=CENTRAL, start=NOW - 60)
    _alert(feed, "a5", "Gilman stop moved", stop=GILMAN)
    got = blue_line_alerts(feed, static, now=NOW)
    assert [a["id"] for a in got] == ["a1", "a4"]
    assert got[0]["header"] == "Blue Line delays" and got[1]["start"] == NOW - 60
