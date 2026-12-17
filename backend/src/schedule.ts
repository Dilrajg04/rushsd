// Schedule-based arrivals: the base layer that live data is merged onto.
// Port of scripts/rushsd/schedule.py.

import { addDays, localDate, serviceDayStart, weekday } from "./time";
import type { Arrival, StaticData } from "./types";

export const DEFAULT_HORIZON_S = 3 * 3600;

export interface ScheduledStop {
  tripId: string;
  serviceDate: string; // YYYYMMDD, matches GTFS-RT TripDescriptor.start_date
  stopSequence: number;
  scheduledTime: number; // epoch seconds
}

/** Service IDs running on `ymd`, applying calendar_dates exceptions. */
export function activeServices(data: StaticData, ymd: string): Set<string> {
  const wd = weekday(ymd);
  const active = new Set<string>();
  for (const [sid, c] of Object.entries(data.calendar ?? {})) {
    if (c.start <= ymd && ymd <= c.end && c.days[wd] === 1) active.add(sid);
  }
  for (const [sid, ex] of Object.entries(data.calendarDates ?? {})) {
    if ((ex.added ?? []).includes(ymd)) active.add(sid);
    if ((ex.removed ?? []).includes(ymd)) active.delete(sid);
  }
  return active;
}

/**
 * Scheduled visits to `stopId` with times in [start, end]. Checks yesterday's
 * service day too, because GTFS times past 24:00:00 belong to the previous date.
 */
export function scheduledStops(data: StaticData, stopId: string, start: number, end: number): ScheduledStop[] {
  const rows = data.schedule?.[stopId] ?? [];
  const trips = data.trips ?? {};
  const last = localDate(end);
  const out: ScheduledStop[] = [];

  for (let day = addDays(localDate(start), -1); day <= last; day = addDays(day, 1)) {
    const services = activeServices(data, day);
    if (services.size === 0) continue;
    const base = serviceDayStart(day);
    for (const [tripId, secs, seq] of rows) {
      const trip = trips[tripId];
      if (!trip || !services.has(trip.service)) continue;
      const ts = base + secs;
      if (start <= ts && ts <= end) out.push({ tripId, serviceDate: day, stopSequence: seq, scheduledTime: ts });
    }
  }
  return out.sort((a, b) => a.scheduledTime - b.scheduledTime);
}

export function scheduledArrivals(data: StaticData, stopId: string, now: number, horizonS = DEFAULT_HORIZON_S): Arrival[] {
  return scheduledStops(data, stopId, now, now + horizonS).map((s) => {
    const trip = data.trips[s.tripId];
    return { tripId: s.tripId, arrivalTime: s.scheduledTime, headsign: trip.headsign, direction: trip.direction, source: "schedule" };
  });
}
