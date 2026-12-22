// GTFS-Realtime trip updates merged onto the schedule. Port of scripts/rushsd/realtime.py.
//
//   trip in the feed     -> live estimate (or dropped if canceled / stop skipped)
//   trip not in the feed -> scheduled time, source "schedule"
//
// Delay rules: explicit update for our stop wins; else the latest earlier stop's
// delay propagates; else the trip-level delay; else the scheduled time.

import { DEFAULT_HORIZON_S, scheduledStops } from "./schedule";
import type { Arrival, RtFeed, RtStopTimeUpdate, Source, StaticData } from "./types";

/** How far back to look for late trips that were scheduled before "now". */
export const LATE_LOOKBACK_S = 45 * 60;

const SKIPPED = 1; // TripUpdate.StopTimeUpdate.ScheduleRelationship.SKIPPED
const CANCELED = 3; // TripDescriptor.ScheduleRelationship.CANCELED

export interface StopUpdate {
  stopId: string;
  stopSequence: number | null;
  time: number | null;
  delay: number | null;
  skipped: boolean;
}

export interface TripState {
  tripId: string;
  startDate: string;
  canceled: boolean;
  tripDelay: number | null;
  updates: StopUpdate[];
}

type Estimate = [Source, number, number | null] | null;

/** (absolute time, delay) from arrival, falling back to departure. */
function eventOf(stu: RtStopTimeUpdate): [number | null, number | null] {
  for (const ev of [stu.arrival, stu.departure]) {
    if (!ev) continue;
    const t = ev.time !== undefined && ev.time > 0 ? ev.time : null;
    const d = ev.delay !== undefined ? ev.delay : null;
    if (t !== null || d !== null) return [t, d];
  }
  return [null, null];
}

/** Is this trip on the Blue Line? By route when the feed names one, else by known trip id. */
export function blueLineFilter(data: StaticData): (routeId: string, tripId: string) => boolean {
  const routeIds = new Set(data.routeIds ?? []);
  const knownTrips = data.trips ?? {};
  return (routeId, tripId) => (routeId ? routeIds.has(routeId) : tripId in knownTrips);
}

/** Blue Line trip states keyed by tripId. */
export function tripStates(feed: RtFeed, data: StaticData): Map<string, TripState> {
  const isBlueLine = blueLineFilter(data);
  const states = new Map<string, TripState>();

  for (const entity of feed.entity ?? []) {
    const tu = entity.tripUpdate;
    if (!tu) continue;
    const td = tu.trip ?? {};
    const tripId = td.tripId ?? "";
    if (!tripId || !isBlueLine(td.routeId ?? "", tripId)) continue;

    states.set(tripId, {
      tripId,
      startDate: td.startDate ?? "",
      canceled: td.scheduleRelationship === CANCELED,
      tripDelay: tu.delay !== undefined ? tu.delay : null,
      updates: (tu.stopTimeUpdate ?? []).map((stu) => {
        const [time, delay] = eventOf(stu);
        return {
          stopId: stu.stopId ?? "",
          stopSequence: stu.stopSequence !== undefined ? stu.stopSequence : null,
          time,
          delay,
          skipped: stu.scheduleRelationship === SKIPPED,
        };
      }),
    });
  }
  return states;
}

/** ["live", time, delay], ["schedule", time, null] or null (drop the trip here). */
export function estimate(state: TripState, stopId: string, stopSequence: number, scheduled: number): Estimate {
  if (state.canceled) return null;

  const direct = state.updates.find(
    (u) => u.stopId === stopId || (u.stopSequence !== null && u.stopSequence === stopSequence),
  );
  if (direct) {
    if (direct.skipped) return null;
    if (direct.time !== null) {
      const delay = direct.delay !== null ? direct.delay : direct.time - scheduled;
      return ["live", direct.time, delay];
    }
    if (direct.delay !== null) return ["live", scheduled + direct.delay, direct.delay];
  }

  let latest: StopUpdate | null = null;
  for (const u of state.updates) {
    if (u.stopSequence === null || u.stopSequence >= stopSequence || u.delay === null || u.skipped) continue;
    if (latest === null || u.stopSequence > (latest.stopSequence as number)) latest = u;
  }
  if (latest) return ["live", scheduled + (latest.delay as number), latest.delay];

  if (state.tripDelay !== null) return ["live", scheduled + state.tripDelay, state.tripDelay];

  return ["schedule", scheduled, null];
}

function makeArrival(tripId: string, time: number, headsign: string, direction: number, source: Source, delay: number | null): Arrival {
  const a: Arrival = { tripId, arrivalTime: time, headsign, direction, source };
  if (delay !== null) a.delaySeconds = delay;
  return a;
}

/** Upcoming arrivals at `stopId`: schedule as the base, live data on top. Sorted by time. */
export function mergedArrivals(
  data: StaticData,
  stopId: string,
  now: number,
  feed: RtFeed | null = null,
  horizonS = DEFAULT_HORIZON_S,
): Arrival[] {
  const trips = data.trips ?? {};
  const states = feed ? tripStates(feed, data) : new Map<string, TripState>();
  const window = scheduledStops(data, stopId, now - LATE_LOOKBACK_S, now + horizonS);

  const byTrip = new Map<string, Arrival>();
  const covered = new Set<string>();
  const keep = (a: Arrival) => {
    if (now <= a.arrivalTime && a.arrivalTime <= now + horizonS) {
      const prev = byTrip.get(a.tripId);
      if (!prev || a.arrivalTime < prev.arrivalTime) byTrip.set(a.tripId, a);
    }
  };

  for (const s of window) {
    const trip = trips[s.tripId];
    let state = states.get(s.tripId);
    if (state && state.startDate && state.startDate !== s.serviceDate) state = undefined; // same id, other day
    let result: Estimate;
    if (!state) {
      result = ["schedule", s.scheduledTime, null];
    } else {
      covered.add(s.tripId);
      result = estimate(state, stopId, s.stopSequence, s.scheduledTime);
    }
    if (!result) continue;
    const [source, ts, delay] = result;
    keep(makeArrival(s.tripId, ts, trip.headsign, trip.direction, source, delay));
  }

  // Trips in the feed with an explicit time at our stop but no schedule match
  // (added trips, or a different service date). Rare, but don't lose them.
  for (const [tid, state] of states) {
    if (covered.has(tid) || state.canceled) continue;
    for (const u of state.updates) {
      if (u.stopId === stopId && u.time !== null && !u.skipped) {
        const trip = trips[tid] ?? { headsign: "Blue Line", direction: 0 };
        keep(makeArrival(tid, u.time, trip.headsign, trip.direction, "live", u.delay));
      }
    }
  }

  return [...byTrip.values()].sort((a, b) => a.arrivalTime - b.arrivalTime);
}
