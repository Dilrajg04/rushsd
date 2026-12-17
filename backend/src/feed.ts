// Protobuf decoding, isolated so every other module works on plain objects.

import GtfsRealtimeBindings from "gtfs-realtime-bindings";
import type { RtFeed } from "./types";

const { FeedMessage } = GtfsRealtimeBindings.transit_realtime;

/** Decode GTFS-RT bytes. Throws on malformed input; callers fall back to schedule. */
export function decodeFeed(bytes: Uint8Array): RtFeed {
  const msg = FeedMessage.decode(bytes);
  // longs: Number turns uint64 timestamps into numbers. Unset optional fields stay
  // absent, which preserves proto2 "has field" semantics the merge rules rely on.
  const obj = FeedMessage.toObject(msg, { longs: Number }) as RtFeed;
  if (!obj.header) throw new Error("GTFS-RT feed has no header");
  return obj;
}
