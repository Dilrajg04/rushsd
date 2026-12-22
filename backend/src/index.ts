// Cloudflare Worker entry. The only module with globals and network I/O:
// it wires env secrets, fetch and the Cache API into the pure API layer.

import staticJson from "../data/ucsd_blue_line.json";
import { handleRequest, type AppDeps } from "./api";
import { createFeedSource, type ByteCache } from "./feedSource";
import { blueLineFilter } from "./realtime";
import { DEFAULT_STATION_ID, UCSD_STATIONS, resolveStations } from "./stations";
import { packFeed, readTripUpdates, unpackFeed } from "./tripFeed";
import type { StaticData } from "./types";

export interface Env {
  // Preferred: fetch through the relay (MTS rejects requests from Cloudflare's network).
  RELAY_URL?: string; // e.g. https://rushsd-relay.vercel.app  (`npx wrangler secret put RELAY_URL`)
  RELAY_TOKEN?: string; // shared with the relay (`npx wrangler secret put RELAY_TOKEN`)
  // Direct to MTS (works from `wrangler dev`, not from Cloudflare's edge).
  MTS_API_KEY?: string;
  MTS_ALERTS_KEY?: string;
}

const TRIP_UPDATES_URL = "https://realtime.sdmts.com/api/api/gtfs_realtime/trip-updates-for-agency/MTS.pb";
// Published by MTS on its Real Time Data page (http, as listed there).
const ALERTS_URL = "http://app.mecatran.com/utw/ws/gtfsfeed/alerts/sdmts";
const FETCH_TIMEOUT_MS = 15000; // MTS sends the whole agency feed; matches the Python layer
const UPSTREAM_HEADERS = {
  "User-Agent": "RushSD/0.3 (+https://github.com/Dilrajg04/rushsd)",
  Accept: "application/x-protobuf, application/octet-stream, */*",
};

const clock = () => Math.floor(Date.now() / 1000);

const edgeCache: ByteCache = {
  async get(key) {
    const res = await caches.default.match(key);
    return res ? new Uint8Array(await res.arrayBuffer()) : null;
  },
  async put(key, bytes, ttlS) {
    await caches.default.put(key, new Response(bytes, { headers: { "cache-control": `max-age=${ttlS}` } }));
  },
};

async function loadBytes(url: string, params: Record<string, string>, extraHeaders: Record<string, string> = {}): Promise<Uint8Array> {
  const u = new URL(url);
  for (const [k, v] of Object.entries(params)) u.searchParams.set(k, v);
  const res = await fetch(u.toString(), {
    headers: { ...UPSTREAM_HEADERS, ...extraHeaders },
    signal: AbortSignal.timeout(FETCH_TIMEOUT_MS),
  });
  if (!res.ok) throw new Error(`upstream HTTP ${res.status}`); // never log the URL: it holds the key
  return new Uint8Array(await res.arrayBuffer());
}

// Built once per isolate so the in-memory feed copy survives between requests.
let deps: AppDeps | null = null;

function getDeps(env: Env): AppDeps {
  if (deps) return deps;
  const data = staticJson as unknown as StaticData;
  const stations = resolveStations(UCSD_STATIONS, data);
  const warn = (what: string) => (err: unknown) =>
    console.warn(`${what} unavailable: ${err instanceof Error ? err.message : String(err)}`);

  const relay = env.RELAY_URL && env.RELAY_TOKEN ? { url: env.RELAY_URL.replace(/\/+$/, ""), token: env.RELAY_TOKEN } : null;
  const viaRelay = (path: string) => () => loadBytes(`${relay!.url}${path}`, {}, { "x-relay-token": relay!.token });
  const loadTrips = relay
    ? viaRelay("/api/trip-updates")
    : env.MTS_API_KEY ? () => loadBytes(TRIP_UPDATES_URL, { key: env.MTS_API_KEY as string }) : null;
  // Keep only Blue Line trips, before caching: the full feed costs too much CPU to decode.
  const isBlueLine = blueLineFilter(data);
  const tripLoader = loadTrips ? async () => packFeed(readTripUpdates(await loadTrips(), isBlueLine)) : null;
  const alertsLoader = relay
    ? viaRelay("/api/alerts")
    : env.MTS_ALERTS_KEY ? () => loadBytes(ALERTS_URL, { apiKey: env.MTS_ALERTS_KEY as string }) : null;

  deps = {
    data,
    stations,
    defaultStationId: stations.some((s) => s.id === DEFAULT_STATION_ID) ? DEFAULT_STATION_ID : (stations[0]?.id ?? ""),
    clock,
    tripUpdates: tripLoader
      ? createFeedSource({
          cacheKey: "https://cache.rushsd.internal/mts/trip-updates/blue-line.json",
          load: tripLoader,
          decode: unpackFeed,
          cache: edgeCache,
          clock,
          ttlS: 30,
          staleS: 120,
          onError: warn("trip updates"),
        })
      : null,
    alerts: alertsLoader
      ? createFeedSource({
          cacheKey: "https://cache.rushsd.internal/mts/alerts",
          load: alertsLoader,
          cache: edgeCache,
          clock,
          ttlS: 60,
          staleS: 600,
          onError: warn("alerts"),
        })
      : null,
  };
  return deps;
}

export default {
  async fetch(request: Request, env: Env): Promise<Response> {
    try {
      return await handleRequest(request, getDeps(env));
    } catch (err) {
      console.error("unhandled", err);
      return new Response(JSON.stringify({ error: "unavailable" }), {
        status: 503,
        headers: { "content-type": "application/json; charset=utf-8", "cache-control": "no-store" },
      });
    }
  },
} satisfies ExportedHandler<Env>;
