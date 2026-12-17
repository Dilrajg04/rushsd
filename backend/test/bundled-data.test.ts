// Validates the real schedule bundled into the Worker against the station table.
// Required in CI; skipped locally until `npm run sync-static` has been run.
import { existsSync, readFileSync } from "node:fs";
import { resolve } from "node:path";
import { describe, expect, it } from "vitest";
import { UCSD_STATIONS } from "../src/stations";
import type { StaticData } from "../src/types";

const PATH = resolve(__dirname, "../data/ucsd_blue_line.json");
const present = existsSync(PATH);

describe("bundled data file", () => {
  it("exists in CI", () => {
    if (process.env.CI) expect(present, "commit backend/data/ucsd_blue_line.json (npm run sync-static)").toBe(true);
  });
});

describe.skipIf(!present)("bundled MTS schedule", () => {
  const data: StaticData = present ? JSON.parse(readFileSync(PATH, "utf8")) : ({} as StaticData);
  const byId = new Map((data.stops ?? []).map((s) => [s.id, s]));

  it("is the Blue Line (route 510)", () => {
    expect(data.routeIds).toContain("510");
  });

  it("contains every platform in the station table", () => {
    for (const s of UCSD_STATIONS) {
      for (const id of [s.north, s.south]) if (id) expect(byId.has(id), `${s.name} platform ${id}`).toBe(true);
    }
  });

  it("maps directions correctly: northbound platforms go to UTC, southbound never do", () => {
    for (const s of UCSD_STATIONS) {
      if (s.north) expect(byId.get(s.north)!.headsigns.every((h) => /utc/i.test(h)), `${s.name} north`).toBe(true);
      if (s.south) expect(byId.get(s.south)!.headsigns.some((h) => /utc/i.test(h)), `${s.name} south`).toBe(false);
    }
  });

  it("has schedule rows for every platform", () => {
    for (const id of byId.keys()) expect(data.schedule[id]?.length ?? 0).toBeGreaterThan(0);
  });
});
