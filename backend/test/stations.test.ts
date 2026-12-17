import { describe, expect, it } from "vitest";
import { DEFAULT_STATION_ID, UCSD_STATIONS } from "../src/stations";

describe("UCSD station table", () => {
  const ids = UCSD_STATIONS.flatMap((s) => [s.north, s.south]).filter(Boolean);

  it("has 11 unique platforms (5 stations x 2 + UTC terminal)", () => {
    expect(ids).toHaveLength(11);
    expect(new Set(ids).size).toBe(11);
  });

  it("lists stations north to south, UTC first with no northbound platform", () => {
    expect(UCSD_STATIONS[0]).toMatchObject({ id: "utc", north: null });
    expect(UCSD_STATIONS.at(-1)?.id).toBe("nobel-drive");
  });

  it("defaults to Central Campus", () => {
    expect(UCSD_STATIONS.find((s) => s.id === DEFAULT_STATION_ID)).toMatchObject({ north: "77782", south: "77781" });
  });
});
