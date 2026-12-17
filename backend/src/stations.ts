// Stations group the two platforms (one per direction) of each UCSD-area station.
// Stop IDs verified against real MTS GTFS (Dec 2026). Line order: north to south.

import type { StaticData } from "./types";

export interface StationConfig {
  id: string;
  name: string;
  north: string | null; // platform stop ID toward UTC
  south: string | null; // platform stop ID toward 12th & Imperial / San Ysidro
}

export const NORTH_LABEL = "To UTC";
export const SOUTH_LABEL = "To Downtown";
export const DEFAULT_STATION_ID = "central-campus";

export const UCSD_STATIONS: StationConfig[] = [
  { id: "utc", name: "UTC", north: null, south: "77787" }, // north terminal
  { id: "executive-drive", name: "Executive Drive", north: "77786", south: "77785" },
  { id: "ucsd-health", name: "UCSD Health La Jolla", north: "77784", south: "77783" },
  { id: "central-campus", name: "UCSD Central Campus", north: "77782", south: "77781" },
  { id: "va-medical-center", name: "VA Medical Center", north: "77780", south: "77779" },
  { id: "nobel-drive", name: "Nobel Drive", north: "77778", south: "77776" },
];

export interface Platform {
  stopId: string;
  label: string;
}

export interface Station {
  id: string;
  name: string;
  north: Platform | null;
  south: Platform | null;
}

/**
 * Resolve configured stations against the bundled schedule. A platform whose stop
 * is missing from the schedule becomes null, so the API never advertises a stop
 * that /v1/arrivals would reject. Stations with no platforms left are dropped.
 */
export function resolveStations(config: StationConfig[], data: StaticData): Station[] {
  const known = new Set((data.stops ?? []).map((s) => s.id));
  const platform = (stopId: string | null, label: string): Platform | null =>
    stopId && known.has(stopId) ? { stopId, label } : null;
  return config
    .map((c) => ({ id: c.id, name: c.name, north: platform(c.north, NORTH_LABEL), south: platform(c.south, SOUTH_LABEL) }))
    .filter((s) => s.north || s.south);
}
