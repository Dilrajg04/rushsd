// Cached access to an upstream protobuf feed. All I/O is injected, so this is
// testable offline with fakes and wired to fetch + the Cache API in index.ts.
//
// Order: in-memory copy (< ttl) -> shared byte cache (< ttl) -> network.
// On any failure, reuse the last good copy up to `staleS` old, else return null.
// After a failure, wait `ttlS` before trying upstream again, so a dead feed costs
// one slow request per TTL instead of one per user request.

import { decodeFeed } from "./feed";
import type { RtFeed } from "./types";

export interface ByteCache {
  get(key: string): Promise<Uint8Array | null>;
  put(key: string, bytes: Uint8Array, ttlS: number): Promise<void>;
}

export interface FeedSourceOptions {
  cacheKey: string;
  /** Fetch raw bytes. Should throw on HTTP errors and time out on its own. */
  load: () => Promise<Uint8Array>;
  /** Turns loaded (and cached) bytes into a feed; throws when malformed. Default: GTFS-RT protobuf. */
  decode?: (bytes: Uint8Array) => RtFeed;
  cache: ByteCache | null;
  clock: () => number; // epoch seconds
  ttlS: number;
  staleS: number;
  onError?: (err: unknown) => void;
}

export interface FeedSource {
  get(): Promise<RtFeed | null>;
  /** Why the last refresh failed, or null if it succeeded (or none ran yet). */
  lastError(): string | null;
}

/** Short, secret-free reason for a failed fetch. */
export function describeError(err: unknown): string {
  const raw = err instanceof Error ? (err.name === "TimeoutError" ? "timeout" : err.message) : String(err);
  return raw.replace(/https?:\/\/\S+/g, "<url>").replace(/(key|apiKey)=[^&\s]+/gi, "$1=<redacted>").slice(0, 120);
}

export function createFeedSource(opts: FeedSourceOptions): FeedSource {
  const decode = opts.decode ?? decodeFeed;
  let memo: { feed: RtFeed; at: number } | null = null;
  let lastError: string | null = null;
  let failedAt: number | null = null;

  const fallback = (now: number) => (memo && now - memo.at <= opts.staleS ? memo.feed : null);

  async function refresh(): Promise<RtFeed | null> {
    const now = opts.clock();
    try {
      let bytes = opts.cache ? await opts.cache.get(opts.cacheKey) : null;
      const fromCache = bytes !== null;
      if (!bytes) bytes = await opts.load();
      const feed = decode(bytes); // validate before caching
      if (!fromCache && opts.cache) await opts.cache.put(opts.cacheKey, bytes, opts.ttlS);
      memo = { feed, at: now };
      lastError = null;
      failedAt = null;
      return feed;
    } catch (err) {
      lastError = describeError(err);
      failedAt = now;
      opts.onError?.(err);
      return fallback(now);
    }
  }

  return {
    lastError: () => lastError,
    async get() {
      const now = opts.clock();
      if (memo && now - memo.at < opts.ttlS) return memo.feed;
      if (failedAt !== null && now - failedAt < opts.ttlS) return fallback(now); // back off
      // Never share this promise between requests. Its I/O belongs to the request that started it:
      // if that client disconnects, the promise never settles and every waiter fails with it.
      // A few duplicate fetches when the cache expires are the cheaper problem.
      return refresh();
    },
  };
}
