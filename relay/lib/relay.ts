// MTS feed relay. MTS rejects requests from Cloudflare's network (HTTP 500 to the
// Worker, 200 from anywhere else), so the Worker fetches through this function on
// Vercel instead. Pure handler: env and fetch are injected so it's tested offline.
//
// Not an open proxy: only two fixed MTS URLs, and only with the shared token.

export interface RelayEnv {
  MTS_API_KEY?: string;
  MTS_ALERTS_KEY?: string;
  RELAY_TOKEN?: string;
}

type Fetch = (url: string, init?: RequestInit) => Promise<Response>;

const FEEDS = {
  "trip-updates": {
    url: "https://realtime.sdmts.com/api/api/gtfs_realtime/trip-updates-for-agency/MTS.pb",
    param: "key",
    secret: "MTS_API_KEY",
  },
  alerts: {
    url: "http://app.mecatran.com/utw/ws/gtfsfeed/alerts/sdmts",
    param: "apiKey",
    secret: "MTS_ALERTS_KEY",
  },
} as const;

export type FeedName = keyof typeof FEEDS;

const TIMEOUT_MS = 15000;
const HEADERS = {
  "User-Agent": "RushSD-relay/1.0 (+https://github.com/Dilrajg04/rushsd)",
  Accept: "application/x-protobuf, application/octet-stream, */*",
};

function text(status: number, body: string): Response {
  // no-store: a shared cache must never hand feed bytes to an unauthenticated caller.
  return new Response(body, { status, headers: { "content-type": "text/plain", "cache-control": "no-store" } });
}

/** Constant-time comparison so the token can't be guessed byte by byte. */
export function tokensMatch(a: string, b: string): boolean {
  const x = new TextEncoder().encode(a);
  const y = new TextEncoder().encode(b);
  let diff = x.length ^ y.length;
  for (let i = 0; i < Math.max(x.length, y.length); i++) diff |= (x[i] ?? 0) ^ (y[i] ?? 0);
  return diff === 0;
}

export async function relay(request: Request, feed: FeedName, env: RelayEnv, fetchImpl: Fetch = fetch): Promise<Response> {
  if (request.method !== "GET") return text(405, "method not allowed");
  const expected = env.RELAY_TOKEN ?? "";
  if (expected.length < 32) return text(500, "relay not configured");
  if (!tokensMatch(request.headers.get("x-relay-token") ?? "", expected)) return text(401, "unauthorized");

  const spec = FEEDS[feed];
  const key = env[spec.secret];
  if (!key) return text(501, `${feed} not configured`);

  const url = new URL(spec.url);
  url.searchParams.set(spec.param, key);
  let upstream: Response;
  try {
    upstream = await fetchImpl(url.toString(), { headers: HEADERS, signal: AbortSignal.timeout(TIMEOUT_MS) });
  } catch (err) {
    const timeout = err instanceof Error && err.name === "TimeoutError";
    return text(504, timeout ? "upstream timeout" : "upstream unreachable"); // never echo the URL: it holds the key
  }
  if (!upstream.ok) return text(502, `upstream HTTP ${upstream.status}`);

  const bytes = new Uint8Array(await upstream.arrayBuffer());
  return new Response(bytes, {
    status: 200,
    headers: { "content-type": "application/x-protobuf", "cache-control": "no-store" },
  });
}
