// Contract fixtures for the iOS app (RushSDKit). These are real responses produced by
// this Worker's handlers, so the Swift models are tested against what the API actually
// returns. Regenerate after any intentional response change (docs/API.md first):
//   UPDATE_CONTRACT=1 npm test
import { existsSync, mkdirSync, readFileSync, writeFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { handleRequest, type AppDeps } from "../src/api";
import { DEFAULT_STATION_ID, UCSD_STATIONS, resolveStations } from "../src/stations";
import type { StaticData } from "../src/types";
import { CENTRAL, UTC_STOP, fixedSource, loadCases, loadFeed, loadStatic } from "./helpers";

const OUT = resolve(__dirname, "../../ios/RushSDKit/Tests/RushSDKitTests/Fixtures");
const REAL = resolve(__dirname, "../data/ucsd_blue_line.json");
const WED_0750 = Date.UTC(2026, 11, 16, 15, 50) / 1000; // Wed 2026-12-16 07:50 PST
const update = !!process.env.UPDATE_CONTRACT;

async function body(path: string, deps: AppDeps): Promise<unknown> {
  const res = await handleRequest(new Request(`https://api.test${path}`), deps);
  return res.json();
}

function check(name: string, value: unknown) {
  const file = resolve(OUT, name);
  const text = JSON.stringify(value, null, 2) + "\n";
  if (update) {
    mkdirSync(OUT, { recursive: true });
    writeFileSync(file, text);
    return;
  }
  expect(existsSync(file), `${name} missing: run UPDATE_CONTRACT=1 npm test`).toBe(true);
  expect(readFileSync(file, "utf8"), `${name} is stale: run UPDATE_CONTRACT=1 npm test`).toBe(text);
}

describe.skipIf(!existsSync(REAL))("contract fixtures from the real schedule", () => {
  const data: StaticData = existsSync(REAL) ? JSON.parse(readFileSync(REAL, "utf8")) : ({} as StaticData);
  const deps: AppDeps = {
    data,
    stations: resolveStations(UCSD_STATIONS, data),
    defaultStationId: DEFAULT_STATION_ID,
    clock: () => WED_0750,
    tripUpdates: null,
    alerts: null,
  };

  it("stations.json", async () => check("stations.json", await body("/v1/stations", deps)));
  it("stops.json", async () => check("stops.json", await body("/v1/stops", deps)));
  it("station-arrivals-schedule.json", async () =>
    check("station-arrivals-schedule.json", await body("/v1/station-arrivals?station=central-campus&limit=4", deps)));
  it("station-arrivals-utc.json", async () =>
    check("station-arrivals-utc.json", await body("/v1/station-arrivals?station=utc", deps)));
  it("health-schedule.json", async () => check("health-schedule.json", await body("/health", deps)));
  it("error-unknown-station.json", async () =>
    check("error-unknown-station.json", await body("/v1/station-arrivals?station=nope", deps)));
});

describe("contract fixtures with live data (synthetic network)", () => {
  const data = loadStatic();
  const cases = loadCases();
  const live = cases.arrivals.find((c) => c.name === "live_delay_propagates")!;
  const deps: AppDeps = {
    data,
    stations: resolveStations([{ id: "central", name: "Central", north: CENTRAL, south: CENTRAL }, { id: "utc", name: "UTC", north: null, south: UTC_STOP }], data),
    defaultStationId: "central",
    clock: () => live.now,
    tripUpdates: fixedSource(loadFeed(live.feed!)),
    alerts: fixedSource(loadFeed(cases.alerts.feed)),
  };

  it("station-arrivals-live.json", async () =>
    check("station-arrivals-live.json", await body("/v1/station-arrivals?station=central&limit=3", deps)));
  it("arrivals-live.json", async () => check("arrivals-live.json", await body(`/v1/arrivals?stop=${CENTRAL}&limit=3`, deps)));
  it("alerts.json", async () => {
    const d = { ...deps, clock: () => cases.alerts.now };
    check("alerts.json", await body("/v1/alerts", d));
  });
  it("health-live.json", async () => check("health-live.json", await body("/health", deps)));
});
