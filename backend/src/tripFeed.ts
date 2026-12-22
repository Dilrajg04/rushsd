// Fast reader for the MTS trip-updates feed.
//
// MTS sends every bus and trolley in the county. Decoding all of it with the protobuf
// library exceeds the 10 ms of CPU a free Worker gets per request, and Cloudflare
// answers with a 503. This reads the wire format directly: trips `keep` rejects are
// skipped by their length prefix, and only the fields the merge rules use are read.
// Unset fields stay absent, matching decodeFeed; tests compare the two on every fixture.

import type { RtFeed, RtStopTimeEvent, RtStopTimeUpdate, RtTripDescriptor, RtTripUpdate } from "./types";

class Reader {
  field = 0;
  private wire = 0;
  private low = 0;

  constructor(private readonly b: Uint8Array, private pos: number, private readonly end: number) {}

  /** Move to the next field. False at the end of the message. */
  next(): boolean {
    if (this.pos >= this.end) return false;
    const tag = this.varint();
    this.field = Math.floor(tag / 8);
    this.wire = tag % 8;
    return true;
  }

  private varint(): number {
    let value = 0;
    let scale = 1;
    this.low = 0;
    for (let shift = 0; shift < 70; shift += 7) {
      if (this.pos >= this.end) throw new Error("GTFS-RT feed is truncated");
      const byte = this.b[this.pos++];
      const bits = byte & 0x7f;
      if (shift < 32) this.low |= bits << shift;
      value += bits * scale;
      scale *= 128;
      if (byte < 0x80) return value;
    }
    throw new Error("GTFS-RT feed has a bad varint");
  }

  private advance(length: number): number {
    const from = this.pos;
    this.pos += length;
    if (this.pos > this.end) throw new Error("GTFS-RT feed is truncated");
    return from;
  }

  private expect(wire: number): void {
    if (this.wire !== wire) throw new Error(`GTFS-RT field ${this.field} has wire type ${this.wire}`);
  }

  skip(): void {
    if (this.wire === 0) this.varint();
    else if (this.wire === 1) this.advance(8);
    else if (this.wire === 2) this.advance(this.varint());
    else if (this.wire === 5) this.advance(4);
    else throw new Error(`GTFS-RT feed has unknown wire type ${this.wire}`);
  }

  /** uint32/uint64, enums, and int64 times (never negative in practice). */
  uint(): number {
    this.expect(0);
    return this.varint();
  }

  /** int32: negatives arrive as 64-bit two's complement, so keep the low 32 bits. */
  int32(): number {
    this.expect(0);
    this.varint();
    return this.low;
  }

  message(): Reader {
    this.expect(2);
    const length = this.varint();
    const from = this.advance(length);
    return new Reader(this.b, from, from + length);
  }

  string(): string {
    this.expect(2);
    const length = this.varint();
    const from = this.advance(length);
    let s = "";
    for (let i = from; i < this.pos; i++) {
      if (this.b[i] >= 0x80) return new TextDecoder().decode(this.b.subarray(from, this.pos));
      s += String.fromCharCode(this.b[i]);
    }
    return s;
  }
}

function readTrip(r: Reader): RtTripDescriptor {
  const trip: RtTripDescriptor = {};
  while (r.next()) {
    if (r.field === 1) trip.tripId = r.string();
    else if (r.field === 3) trip.startDate = r.string();
    else if (r.field === 4) trip.scheduleRelationship = r.uint();
    else if (r.field === 5) trip.routeId = r.string();
    else r.skip();
  }
  return trip;
}

function readEvent(r: Reader): RtStopTimeEvent {
  const event: RtStopTimeEvent = {};
  while (r.next()) {
    if (r.field === 1) event.delay = r.int32();
    else if (r.field === 2) event.time = r.uint();
    else r.skip();
  }
  return event;
}

function readStop(r: Reader): RtStopTimeUpdate {
  const stop: RtStopTimeUpdate = {};
  while (r.next()) {
    if (r.field === 1) stop.stopSequence = r.uint();
    else if (r.field === 2) stop.arrival = readEvent(r.message());
    else if (r.field === 3) stop.departure = readEvent(r.message());
    else if (r.field === 4) stop.stopId = r.string();
    else if (r.field === 5) stop.scheduleRelationship = r.uint();
    else r.skip();
  }
  return stop;
}

type Keep = (routeId: string, tripId: string) => boolean;

/** null when `keep` rejects the trip. Its stops are only read once the trip is known to be wanted. */
function readUpdate(r: Reader, keep: Keep): RtTripUpdate | null {
  let trip: RtTripDescriptor | null = null;
  const stops: Reader[] = [];
  let delay: number | undefined;
  while (r.next()) {
    if (r.field === 1) {
      trip = readTrip(r.message());
      if (!keep(trip.routeId ?? "", trip.tripId ?? "")) return null;
    } else if (r.field === 2) stops.push(r.message());
    else if (r.field === 5) delay = r.int32();
    else r.skip();
  }
  if (!trip) return null;
  const update: RtTripUpdate = { trip };
  if (stops.length) update.stopTimeUpdate = stops.map(readStop);
  if (delay !== undefined) update.delay = delay;
  return update;
}

/** Read the trips `keep` accepts (missing ids are passed as ""). Throws on malformed input. */
export function readTripUpdates(bytes: Uint8Array, keep: Keep): RtFeed {
  let header: RtFeed["header"] | null = null;
  const entity: NonNullable<RtFeed["entity"]> = [];
  const feed = new Reader(bytes, 0, bytes.length);
  while (feed.next()) {
    if (feed.field === 1) {
      header = {};
      const r = feed.message();
      while (r.next()) {
        if (r.field === 1) header.gtfsRealtimeVersion = r.string();
        else if (r.field === 3) header.timestamp = r.uint();
        else r.skip();
      }
    } else if (feed.field === 2) {
      const r = feed.message();
      let id = "";
      let tripUpdate: RtTripUpdate | null = null;
      while (r.next()) {
        if (r.field === 1) id = r.string();
        else if (r.field === 3) tripUpdate = readUpdate(r.message(), keep);
        else r.skip();
      }
      if (tripUpdate) entity.push({ id, tripUpdate });
    } else feed.skip();
  }
  if (!header) throw new Error("GTFS-RT feed has no header");
  return { header, entity };
}

// The filtered feed is cached as JSON: tiny, and parsing it is nearly free.
export const packFeed = (feed: RtFeed): Uint8Array => new TextEncoder().encode(JSON.stringify(feed));
export const unpackFeed = (bytes: Uint8Array): RtFeed => JSON.parse(new TextDecoder().decode(bytes)) as RtFeed;
