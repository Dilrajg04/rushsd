// HTTP layer for docs/API.md. No globals: everything comes in through AppDeps,
// so the whole API is tested offline with fixtures.

import { blueLineAlerts } from "./alerts";
import type { FeedSource } from "./feedSource";
import { mergedArrivals } from "./realtime";
import type { Station } from "./stations";
import type { Arrival, RtFeed, Source, StaticData } from "./types";

export interface AppDeps {
  data: StaticData;
  stations: Station[];
  defaultStationId: string;
  clock: () => number; // epoch seconds
  tripUpdates: FeedSource | null; // null when no MTS_API_KEY
  alerts: FeedSource | null; // null when no MTS_ALERTS_KEY
}

const JSON_HEADERS = { "content-type": "application/json; charset=utf-8" };

function json(body: unknown, status = 200): Response {
  const cache = status === 200 ? "public, max-age=10" : "no-store";
  return new Response(JSON.stringify(body), { status, headers: { ...JSON_HEADERS, "cache-control": cache } });
}

const error = (code: string, status: number) => json({ error: code }, status);

/** Parse ?limit=. Returns null when invalid. */
function parseLimit(raw: string | null, fallback: number): number | null {
  if (raw === null) return fallback;
  if (!/^\d{1,2}$/.test(raw)) return null;
  const n = Number(raw);
  return n >= 1 && n <= 10 ? n : null;
}

function hasSchedule(data: StaticData): boolean {
  return (data.stops?.length ?? 0) > 0 && Object.keys(data.schedule ?? {}).length > 0;
}

async function tripFeed(deps: AppDeps): Promise<RtFeed | null> {
  return deps.tripUpdates ? deps.tripUpdates.get() : null;
}

function feedMeta(feed: RtFeed | null): { source: Source; feedTimestamp: number | null } {
  return { source: feed ? "live" : "schedule", feedTimestamp: feed?.header.timestamp || null };
}

function arrivalsFor(deps: AppDeps, stopId: string, now: number, feed: RtFeed | null, limit: number): Arrival[] {
  return mergedArrivals(deps.data, stopId, now, feed).slice(0, limit);
}

async function stops(deps: AppDeps): Promise<Response> {
  return json({ stops: deps.data.stops ?? [] });
}

async function stations(deps: AppDeps): Promise<Response> {
  return json({ defaultStationId: deps.defaultStationId, stations: deps.stations });
}

async function arrivals(url: URL, deps: AppDeps): Promise<Response> {
  const stopId = url.searchParams.get("stop");
  const limit = parseLimit(url.searchParams.get("limit"), 5);
  if (!stopId || limit === null) return error("bad_request", 400);
  if (!hasSchedule(deps.data)) return error("unavailable", 503);
  const stop = deps.data.stops.find((s) => s.id === stopId);
  if (!stop) return error("unknown_stop", 400);

  const now = deps.clock();
  const feed = await tripFeed(deps);
  return json({
    stopId: stop.id,
    stopName: stop.name,
    generatedAt: now,
    ...feedMeta(feed),
    arrivals: arrivalsFor(deps, stop.id, now, feed, limit),
  });
}

async function stationArrivals(url: URL, deps: AppDeps): Promise<Response> {
  const stationId = url.searchParams.get("station");
  const limit = parseLimit(url.searchParams.get("limit"), 3);
  if (!stationId || limit === null) return error("bad_request", 400);
  if (!hasSchedule(deps.data)) return error("unavailable", 503);
  const station = deps.stations.find((s) => s.id === stationId);
  if (!station) return error("unknown_station", 400);

  const now = deps.clock();
  const feed = await tripFeed(deps);
  const side = (p: Station["north"]) =>
    p ? { stopId: p.stopId, label: p.label, arrivals: arrivalsFor(deps, p.stopId, now, feed, limit) } : null;
  return json({
    stationId: station.id,
    stationName: station.name,
    generatedAt: now,
    ...feedMeta(feed),
    north: side(station.north),
    south: side(station.south),
  });
}

async function alerts(deps: AppDeps): Promise<Response> {
  const feed = deps.alerts ? await deps.alerts.get() : null;
  return json({ alerts: feed ? blueLineAlerts(feed, deps.data, deps.clock()) : [] });
}

async function health(deps: AppDeps): Promise<Response> {
  const feed = await tripFeed(deps);
  const ts = feed?.header.timestamp;
  return json({
    ok: hasSchedule(deps.data),
    source: feed ? "live" : "schedule",
    feedAgeSeconds: ts ? Math.max(0, deps.clock() - ts) : null,
    feedError: deps.tripUpdates ? deps.tripUpdates.lastError() : "not configured",
    staticVersion: deps.data.generatedAt ?? null,
  });
}

export async function handleRequest(request: Request, deps: AppDeps): Promise<Response> {
  if (request.method !== "GET") return error("method_not_allowed", 405);
  const url = new URL(request.url);
  switch (url.pathname.replace(/\/+$/, "") || "/") {
    case "/v1/stops":
      return stops(deps);
    case "/v1/stations":
      return stations(deps);
    case "/v1/arrivals":
      return arrivals(url, deps);
    case "/v1/station-arrivals":
      return stationArrivals(url, deps);
    case "/v1/alerts":
      return alerts(deps);
    case "/health":
      return health(deps);
    default:
      return error("not_found", 404);
  }
}
