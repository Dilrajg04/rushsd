import { describe, expect, it, vi } from "vitest";
import { createFeedSource, describeError, type ByteCache } from "../src/feedSource";
import { feedBytes } from "./helpers";

const GOOD = feedBytes("feeds/live_trip_level_delay.pb");

function setup(opts: { load?: () => Promise<Uint8Array>; cache?: ByteCache | null } = {}) {
  let now = 1_000_000;
  const load = vi.fn(opts.load ?? (async () => GOOD));
  const errors: unknown[] = [];
  const src = createFeedSource({
    cacheKey: "k",
    load,
    cache: opts.cache === undefined ? null : opts.cache,
    clock: () => now,
    ttlS: 30,
    staleS: 120,
    onError: (e) => errors.push(e),
  });
  return { src, load, errors, tick: (s: number) => (now += s) };
}

function memoryCache(): ByteCache & { store: Map<string, Uint8Array> } {
  const store = new Map<string, Uint8Array>();
  return { store, get: async (k) => store.get(k) ?? null, put: async (k, b) => void store.set(k, b) };
}

describe("feed source caching", () => {
  it("fetches once per TTL", async () => {
    const { src, load, tick } = setup();
    expect(await src.get()).not.toBeNull();
    tick(29);
    await src.get();
    expect(load).toHaveBeenCalledTimes(1);
    tick(1);
    await src.get();
    expect(load).toHaveBeenCalledTimes(2);
  });

  it("still answers when an earlier request was cancelled mid-fetch", async () => {
    let calls = 0;
    // The first client disconnects, so the runtime never settles its fetch.
    const { src } = setup({ load: () => (calls++ === 0 ? new Promise<Uint8Array>(() => {}) : Promise.resolve(GOOD)) });
    void src.get();
    const second = await Promise.race([src.get(), new Promise((done) => setTimeout(() => done("hung"), 500))]);
    expect(second).not.toBe("hung");
    expect(second).not.toBeNull();
  });

  it("serves the shared cache before the network, and fills it after a fetch", async () => {
    const cache = memoryCache();
    const a = setup({ cache });
    await a.src.get();
    expect(cache.store.get("k")).toEqual(GOOD);
    const b = setup({ cache }); // a second isolate
    expect(await b.src.get()).not.toBeNull();
    expect(b.load).not.toHaveBeenCalled();
  });

  it("reuses the last good feed for up to 2 minutes when upstream fails", async () => {
    let fail = false;
    const { src, tick, errors } = setup({ load: async () => { if (fail) throw new Error("503"); return GOOD; } });
    const first = await src.get();
    fail = true;
    tick(60);
    expect(await src.get()).toBe(first);
    tick(61); // 121 s after the good fetch
    expect(await src.get()).toBeNull();
    expect(errors.length).toBe(2);
    expect(src.lastError()).toBe("503");
    fail = false;
    tick(30); // past the backoff
    await src.get();
    expect(src.lastError()).toBeNull();
  });

  it("returns null (schedule fallback) when the first fetch fails", async () => {
    const { src } = setup({ load: async () => { throw new Error("timeout"); } });
    expect(await src.get()).toBeNull();
  });

  it("backs off for one TTL after a failure instead of retrying every request", async () => {
    let fail = true;
    const { src, load, tick } = setup({ load: async () => { if (fail) throw new Error("timeout"); return GOOD; } });
    expect(await src.get()).toBeNull();
    tick(10);
    expect(await src.get()).toBeNull();
    tick(10);
    await src.get();
    expect(load).toHaveBeenCalledTimes(1);
    fail = false;
    tick(10); // 30 s after the failure
    expect(await src.get()).not.toBeNull();
    expect(load).toHaveBeenCalledTimes(2);
  });

  it("rejects malformed protobuf and never caches it", async () => {
    const cache = memoryCache();
    const { src, errors } = setup({ load: async () => new Uint8Array([0xff, 0xff, 0xff]), cache });
    expect(await src.get()).toBeNull();
    expect(cache.store.size).toBe(0);
    expect(errors.length).toBe(1);
  });
});

describe("describeError", () => {
  it("never leaks keys or URLs", () => {
    const msg = describeError(new Error("fetch failed for https://realtime.sdmts.com/x.pb?key=SECRET123 (key=SECRET123)"));
    expect(msg).not.toContain("SECRET123");
    expect(msg).not.toContain("sdmts.com");
  });

  it("names timeouts plainly", () => {
    const e = new Error("The operation was aborted due to timeout");
    e.name = "TimeoutError";
    expect(describeError(e)).toBe("timeout");
  });
});
