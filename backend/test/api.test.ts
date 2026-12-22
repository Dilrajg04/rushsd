import { describe, expect, it } from "vitest";
import { handleRequest, type AppDeps } from "../src/api";
import { resolveStations } from "../src/stations";
import type { StaticData } from "../src/types";
import { CENTRAL, UTC_STOP, fixedSource, loadCases, loadFeed, loadStatic } from "./helpers";

const data = loadStatic();
const cases = loadCases();
const caseNamed = (name: string) => cases.arrivals.find((c) => c.name === name)!;
const NOW = caseNamed("schedule_only").now; // Wed 2026-12-16 07:50 PST

const STATIONS = resolveStations(
  [
    { id: "utc", name: "UTC", north: null, south: UTC_STOP },
    { id: "central", name: "Central", north: CENTRAL, south: CENTRAL },
    { id: "ghost", name: "Not in schedule", north: "99999", south: null },
  ],
  data,
);

function deps(over: Partial<AppDeps> = {}): AppDeps {
  return { data, stations: STATIONS, defaultStationId: "central", clock: () => NOW, tripUpdates: null, alerts: null, ...over };
}

async function get(path: string, d: AppDeps = deps(), method = "GET") {
  const res = await handleRequest(new Request(`https://api.test${path}`, { method }), d);
  return { status: res.status, body: (await res.json()) as any, headers: res.headers };
}

describe("GET /v1/stops", () => {
  it("lists bundled platforms", async () => {
    const { status, body } = await get("/v1/stops");
    expect(status).toBe(200);
    expect(body.stops.map((s: any) => s.id).sort()).toEqual(data.stops.map((s) => s.id).sort());
  });
});

describe("GET /v1/stations", () => {
  it("drops platforms missing from the schedule and keeps nulls for terminals", async () => {
    const { body } = await get("/v1/stations");
    expect(body.defaultStationId).toBe("central");
    expect(body.stations.map((s: any) => s.id)).toEqual(["utc", "central"]);
    expect(body.stations[0].north).toBeNull();
    expect(body.stations[0].south).toEqual({ stopId: UTC_STOP, label: "To Downtown" });
  });
});

describe("GET /v1/arrivals", () => {
  it("falls back to schedule without a feed", async () => {
    const { status, body, headers } = await get(`/v1/arrivals?stop=${CENTRAL}`);
    expect(status).toBe(200);
    expect(headers.get("cache-control")).toBe("public, max-age=10");
    expect(body).toMatchObject({ stopId: CENTRAL, generatedAt: NOW, source: "schedule", feedTimestamp: null });
    expect(body.arrivals).toEqual(caseNamed("schedule_only").expected);
  });

  it("merges live data and reports the feed timestamp", async () => {
    const c = caseNamed("live_absolute_time");
    const feed = loadFeed(c.feed!);
    const { body } = await get(`/v1/arrivals?stop=${CENTRAL}`, deps({ tripUpdates: fixedSource(feed) }));
    expect(body.source).toBe("live");
    expect(body.feedTimestamp).toBe(NOW - 10);
    expect(body.arrivals).toEqual(c.expected);
  });

  it("applies limit", async () => {
    const { body } = await get(`/v1/arrivals?stop=${CENTRAL}&limit=1`);
    expect(body.arrivals).toHaveLength(1);
  });

  it.each(["", "?limit=3", `?stop=${CENTRAL}&limit=0`, `?stop=${CENTRAL}&limit=11`, `?stop=${CENTRAL}&limit=abc`, `?stop=${CENTRAL}&limit=-1`])(
    "rejects bad params %s",
    async (q) => {
      expect(await get(`/v1/arrivals${q}`)).toMatchObject({ status: 400, body: { error: "bad_request" } });
    },
  );

  it("rejects unknown stops", async () => {
    expect(await get("/v1/arrivals?stop=12345")).toMatchObject({ status: 400, body: { error: "unknown_stop" } });
  });

  it("returns 503 when no schedule is bundled", async () => {
    const empty = { ...data, stops: [], schedule: {} } as StaticData;
    expect(await get(`/v1/arrivals?stop=${CENTRAL}`, deps({ data: empty }))).toMatchObject({ status: 503, body: { error: "unavailable" } });
  });
});

describe("GET /v1/station-arrivals", () => {
  it("returns both directions side by side, default limit 3", async () => {
    const { status, body } = await get("/v1/station-arrivals?station=central");
    expect(status).toBe(200);
    expect(body).toMatchObject({ stationId: "central", stationName: "Central", source: "schedule", feedTimestamp: null });
    expect(body.north.stopId).toBe(CENTRAL);
    expect(body.north.label).toBe("To UTC");
    expect(body.south.label).toBe("To Downtown");
    expect(body.north.arrivals).toEqual(caseNamed("schedule_only").expected.slice(0, 3));
  });

  it("uses null for a direction the station does not serve", async () => {
    const { body } = await get("/v1/station-arrivals?station=utc&limit=1");
    expect(body.north).toBeNull();
    expect(body.south.arrivals).toHaveLength(1);
  });

  it("rejects unknown and dropped stations", async () => {
    expect(await get("/v1/station-arrivals?station=ghost")).toMatchObject({ status: 400, body: { error: "unknown_station" } });
    expect(await get("/v1/station-arrivals")).toMatchObject({ status: 400, body: { error: "bad_request" } });
  });
});

describe("GET /v1/alerts", () => {
  it("is empty when the alerts feed is not configured or down", async () => {
    expect((await get("/v1/alerts")).body).toEqual({ alerts: [] });
    expect((await get("/v1/alerts", deps({ alerts: fixedSource(null) }))).body).toEqual({ alerts: [] });
  });

  it("returns filtered alerts", async () => {
    const { body } = await get("/v1/alerts", deps({ alerts: fixedSource(loadFeed(cases.alerts.feed)) }));
    expect(body.alerts).toEqual(cases.alerts.expected);
  });
});

describe("GET /health", () => {
  it("reports schedule mode without a feed", async () => {
    expect((await get("/health")).body).toEqual({
      ok: true, source: "schedule", feedAgeSeconds: null, feedError: "not configured", staticVersion: data.generatedAt,
    });
  });

  it("reports why the feed is down", async () => {
    expect((await get("/health", deps({ tripUpdates: fixedSource(null) }))).body).toMatchObject({
      source: "schedule", feedError: "upstream HTTP 500",
    });
  });

  it("reports feed age in live mode", async () => {
    const feed = loadFeed(caseNamed("live_trip_level_delay").feed!);
    expect((await get("/health", deps({ tripUpdates: fixedSource(feed) }))).body).toMatchObject({ source: "live", feedAgeSeconds: 10, feedError: null });
  });
});

describe("routing", () => {
  it("404s unknown paths and 405s non-GET", async () => {
    expect(await get("/v2/nope")).toMatchObject({ status: 404, body: { error: "not_found" } });
    expect(await get("/v1/stops", deps(), "POST")).toMatchObject({ status: 405, body: { error: "method_not_allowed" } });
  });

  it("tolerates a trailing slash", async () => {
    expect((await get("/v1/stops/")).status).toBe(200);
  });
});
