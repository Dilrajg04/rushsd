// Shared types. StaticData mirrors the JSON written by scripts/rushsd/gtfs_static.py.

export type Source = "live" | "schedule";

export interface StaticStop {
  id: string;
  name: string;
  lat: number | null;
  lon: number | null;
  headsigns: string[];
}

export interface StaticTrip {
  headsign: string;
  direction: number;
  service: string;
}

/** [tripId, secondsAfterServiceDayStart, stopSequence] */
export type ScheduleRow = [string, number, number];

export interface StaticData {
  version: number;
  generatedAt: string;
  routeIds: string[];
  stops: StaticStop[];
  trips: Record<string, StaticTrip>;
  schedule: Record<string, ScheduleRow[]>;
  calendar: Record<string, { days: number[]; start: string; end: string }>;
  calendarDates: Record<string, { added: string[]; removed: string[] }>;
}

/** One arrival, already in the docs/API.md shape. */
export interface Arrival {
  tripId: string;
  arrivalTime: number;
  headsign: string;
  direction: number;
  source: Source;
  delaySeconds?: number;
}

export interface Alert {
  id: string;
  header: string;
  description: string;
  start: number | null;
  end: number | null;
}

// ---- Decoded GTFS-Realtime, as produced by FeedMessage.toObject({ longs: Number }).
// Optional fields are absent when unset, which gives us proto2 HasField semantics.

export interface RtStopTimeEvent { delay?: number; time?: number }
export interface RtStopTimeUpdate {
  stopSequence?: number;
  stopId?: string;
  arrival?: RtStopTimeEvent;
  departure?: RtStopTimeEvent;
  scheduleRelationship?: number;
}
export interface RtTripDescriptor {
  tripId?: string;
  routeId?: string;
  startDate?: string;
  scheduleRelationship?: number;
}
export interface RtTripUpdate {
  trip: RtTripDescriptor;
  stopTimeUpdate?: RtStopTimeUpdate[];
  delay?: number;
}
export interface RtTranslatedString { translation?: { text: string; language?: string }[] }
export interface RtAlert {
  activePeriod?: { start?: number; end?: number }[];
  informedEntity?: { routeId?: string; stopId?: string }[];
  headerText?: RtTranslatedString;
  descriptionText?: RtTranslatedString;
}
export interface RtFeed {
  header: { gtfsRealtimeVersion?: string; timestamp?: number };
  entity?: { id: string; tripUpdate?: RtTripUpdate; alert?: RtAlert }[];
}
