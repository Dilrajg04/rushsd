import { readdirSync } from "node:fs";
import { fileURLToPath } from "node:url";
import GtfsRealtimeBindings from "gtfs-realtime-bindings";
import { describe, expect, it } from "vitest";
import staticJson from "../data/ucsd_blue_line.json";
import { decodeFeed } from "../src/feed";
import { blueLineFilter, tripStates } from "../src/realtime";
import { packFeed, readTripUpdates, unpackFeed } from "../src/tripFeed";
import type { StaticData } from "../src/types";
import { feedBytes } from "./helpers";

const { FeedMessage } = GtfsRealtimeBindings.transit_realtime;
const data = staticJson as unknown as StaticData;
const keepBlue = blueLineFilter(data);
const knownTrip = Object.keys(data.trips)[0];
const T = 1_797_436_200;

const feedsDir = fileURLToPath(new URL("./fixtures/parity/feeds", import.meta.url).href);
const FIXTURES = readdirSync(feedsDir).filter((f) => f.startsWith("live_"));

function encode(trips: { tripId?: string; routeId?: string }[]): Uint8Array {
  return FeedMessage.encode(FeedMessage.fromObject({
    header: { gtfsRealtimeVersion: "2.0", timestamp: T },
    entity: trips.map((trip, i) => ({
      id: `é${i}`,
      vehicle: { trip },
      tripUpdate: {
        trip: { ...trip, startDate: "20261222", scheduleRelationship: 3 },
        timestamp: T,
        delay: -30,
        stopTimeUpdate: [
          { stopSequence: 1, stopId: "77782", arrival: { delay: -95, time: T + 60, uncertainty: 5 }, scheduleRelationship: 1 },
          { stopSequence: 300, departure: { delay: 0 } },
        ],
      },
    })),
  })).finish();
}

describe("readTripUpdates", () => {
  it.each(FIXTURES)("matches the protobuf library: %s", (name) => {
    const full = feedBytes(`feeds/${name}`);
    const fast = unpackFeed(packFeed(readTripUpdates(full, keepBlue)));
    expect(tripStates(fast, data)).toEqual(tripStates(decodeFeed(full), data));
    expect(fast.header.timestamp).toEqual(decodeFeed(full).header.timestamp);
  });

  it("reads every field the merge rules use, including negative delays", () => {
    const bytes = encode([{ tripId: "a", routeId: "510" }]);
    const fast = readTripUpdates(bytes, () => true).entity?.[0];
    expect(fast).toMatchObject({
      id: "é0",
      tripUpdate: {
        trip: { tripId: "a", routeId: "510", startDate: "20261222", scheduleRelationship: 3 },
        delay: -30,
        stopTimeUpdate: [
          { stopSequence: 1, stopId: "77782", arrival: { delay: -95, time: T + 60 }, scheduleRelationship: 1 },
          { stopSequence: 300, departure: { delay: 0 } },
        ],
      },
    });
    expect(decodeFeed(bytes).entity?.[0]).toMatchObject(fast as object);
  });

  it("keeps Blue Line trips by route, or by trip id when the route is missing", () => {
    const feed = encode([
      { tripId: "a", routeId: "510" }, { tripId: "b", routeId: "201" }, { tripId: knownTrip }, { tripId: "stranger" }, {},
    ]);
    expect(readTripUpdates(feed, keepBlue).entity?.map((e) => e.tripUpdate?.trip.tripId)).toEqual(["a", knownTrip]);
  });

  it("throws on malformed bytes so the caller falls back to the schedule", () => {
    const good = encode([{ tripId: "a", routeId: "510" }]);
    expect(() => readTripUpdates(new Uint8Array([0xff, 0xff, 0xff]), keepBlue)).toThrow();
    expect(() => readTripUpdates(good.subarray(0, good.length - 3), keepBlue)).toThrow();
    expect(() => readTripUpdates(new Uint8Array(), keepBlue)).toThrow("no header");
  });
});
