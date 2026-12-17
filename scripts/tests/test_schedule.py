from datetime import date, datetime

from rushsd.schedule import active_services, scheduled_arrivals
from rushsd.timeutil import AGENCY_TZ, service_day_start

from conftest import CENTRAL, local


def test_active_services_weekday_weekend_and_holiday(static):
    assert active_services(static, date(2026, 12, 16)) == {"WKDY"}   # Wednesday
    assert active_services(static, date(2026, 12, 19)) == {"WKND"}   # Saturday
    assert active_services(static, date(2026, 12, 25)) == {"WKND"}   # holiday swap


def test_active_services_outside_calendar_range(static):
    assert active_services(static, date(2025, 6, 1)) == set()


def test_scheduled_arrivals_order_and_horizon(static):
    now = local(2026, 12, 16, 7, 50)
    got = [(a.trip_id, a.arrival_time) for a in scheduled_arrivals(static, CENTRAL, now)]
    assert got == [
        ("T_WK1", local(2026, 12, 16, 8, 5)),
        ("T_WK3", local(2026, 12, 16, 8, 10)),
        ("T_WK2", local(2026, 12, 16, 8, 25)),
    ]  # T_LATE (00:15 next day) is beyond the 3 h horizon
    assert all(a.source == "schedule" for a in scheduled_arrivals(static, CENTRAL, now))


def test_past_arrivals_excluded(static):
    now = local(2026, 12, 16, 8, 6)
    assert [a.trip_id for a in scheduled_arrivals(static, CENTRAL, now)] == ["T_WK3", "T_WK2"]


def test_after_midnight_trip_belongs_to_previous_service_day(static):
    # Thursday 00:05: T_LATE runs on Wednesday's service at "24:15:00"
    now = local(2026, 12, 17, 0, 5)
    got = scheduled_arrivals(static, CENTRAL, now)
    assert [(a.trip_id, a.arrival_time) for a in got][0] == ("T_LATE", local(2026, 12, 17, 0, 15))


def test_after_midnight_trip_not_shown_after_holiday_eve_without_service(static):
    # Saturday 00:05: Friday was a normal weekday, so T_LATE runs (Fri service, Sat 00:15)
    assert scheduled_arrivals(static, CENTRAL, local(2026, 12, 19, 0, 5))[0].trip_id == "T_LATE"
    # Christmas night: Friday 12/25 has no weekday service, so no T_LATE at Sat 12/26 00:15
    assert all(a.trip_id != "T_LATE" for a in scheduled_arrivals(static, CENTRAL, local(2026, 12, 26, 0, 5)))


def test_service_day_start_is_midnight_on_normal_days():
    assert service_day_start(date(2026, 12, 16)) == local(2026, 12, 16, 0, 0)


def test_service_day_start_follows_gtfs_rule_on_dst_day():
    # 2026-11-01 is the fall-back day: service day starts at noon minus 12 h, not midnight
    noon = int(datetime(2026, 11, 1, 12, 0, tzinfo=AGENCY_TZ).timestamp())
    assert service_day_start(date(2026, 11, 1)) == noon - 12 * 3600
    assert service_day_start(date(2026, 11, 1)) != local(2026, 11, 1, 0, 0)
