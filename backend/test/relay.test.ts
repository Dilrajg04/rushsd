// Tests for the Vercel relay (relay/lib/relay.ts), run with the Worker suite.
import { describe, expect, it, vi } from "vitest";
import { relay, tokensMatch } from "../../relay/lib/relay";
import { feedBytes } from "./helpers";

const TOKEN = "t".repeat(40);
const ENV = { MTS_API_KEY: "SECRET_KEY_123", RELAY_TOKEN: TOKEN };
const GOOD = feedBytes("feeds/live_trip_level_delay.pb");

const req = (token?: string, method = "GET") =>
  new Request("https://relay.test/api/trip-updates", { method, headers: token ? { "x-relay-token": token } : {} });

describe("relay", () => {
  it("passes feed bytes through for the right token", async () => {
    const f = vi.fn(async () => new Response(GOOD));
    const res = await relay(req(TOKEN), "trip-updates", ENV, f);
    expect(res.status).toBe(200);
    expect(res.headers.get("content-type")).toBe("application/x-protobuf");
    expect(res.headers.get("cache-control")).toBe("no-store");
    expect(new Uint8Array(await res.arrayBuffer())).toEqual(GOOD);
    const [url, init] = f.mock.calls[0] as unknown as [string, RequestInit];
    expect(url).toBe("https://realtime.sdmts.com/api/api/gtfs_realtime/trip-updates-for-agency/MTS.pb?key=SECRET_KEY_123");
    expect((init.headers as Record<string, string>)["User-Agent"]).toMatch(/RushSD-relay/);
  });

  it("rejects missing or wrong tokens without touching upstream", async () => {
    const f = vi.fn();
    expect((await relay(req(), "trip-updates", ENV, f)).status).toBe(401);
    expect((await relay(req("t".repeat(39) + "x"), "trip-updates", ENV, f)).status).toBe(401);
    expect(f).not.toHaveBeenCalled();
  });

  it("refuses to run with a missing or short token", async () => {
    expect((await relay(req("short"), "trip-updates", { ...ENV, RELAY_TOKEN: "short" })).status).toBe(500);
    expect((await relay(req(TOKEN), "trip-updates", { MTS_API_KEY: "k" })).status).toBe(500);
  });

  it("only allows GET", async () => {
    expect((await relay(req(TOKEN, "POST"), "trip-updates", ENV, vi.fn())).status).toBe(405);
  });

  it("reports unconfigured feeds", async () => {
    expect((await relay(req(TOKEN), "alerts", ENV, vi.fn())).status).toBe(501);
  });

  it("maps upstream failures without leaking the key", async () => {
    const bad = await relay(req(TOKEN), "trip-updates", ENV, async () => new Response("boom", { status: 500 }));
    expect(bad.status).toBe(502);
    expect(await bad.text()).toBe("upstream HTTP 500");

    const down = await relay(req(TOKEN), "trip-updates", ENV, async () => {
      throw new Error("connect failed https://realtime.sdmts.com/...?key=SECRET_KEY_123");
    });
    expect(down.status).toBe(504);
    expect(await down.text()).not.toContain("SECRET_KEY_123");
  });

  it("compares tokens exactly", () => {
    expect(tokensMatch("abc", "abc")).toBe(true);
    expect(tokensMatch("abc", "abd")).toBe(false);
    expect(tokensMatch("abc", "abcd")).toBe(false);
    expect(tokensMatch("", "")).toBe(true);
  });
});
