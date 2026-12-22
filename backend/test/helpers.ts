import { readFileSync } from "node:fs";
import { resolve } from "node:path";
import { decodeFeed } from "../src/feed";
import type { FeedSource } from "../src/feedSource";
import type { Alert, Arrival, RtFeed, StaticData } from "../src/types";

export const PARITY_DIR = resolve(__dirname, "fixtures/parity");

export const loadStatic = (): StaticData => JSON.parse(readFileSync(resolve(PARITY_DIR, "static.json"), "utf8"));
export interface ArrivalCase { name: string; stopId: string; now: number; horizon: number | null; feed: string | null; expected: Arrival[] }
export interface ParityCases {
  arrivals: ArrivalCase[];
  alerts: { now: number; feed: string; expected: Alert[] };
  serviceDayStart: { date: string; expected: number }[];
  activeServices: { date: string; expected: string[] }[];
  localDate: { epoch: number; expected: string }[];
}
export const loadCases = (): ParityCases => JSON.parse(readFileSync(resolve(PARITY_DIR, "cases.json"), "utf8"));
export const feedBytes = (rel: string) => new Uint8Array(readFileSync(resolve(PARITY_DIR, rel)));
export const loadFeed = (rel: string): RtFeed => decodeFeed(feedBytes(rel));

/** A FeedSource that always returns the given feed (or null = feed down). */
export const fixedSource = (feed: RtFeed | null, error: string | null = feed ? null : "upstream HTTP 500"): FeedSource => ({
  get: async () => feed,
  lastError: () => error,
});

// Synthetic network stop IDs (scripts/tests/conftest.py)
export const CENTRAL = "75071";
export const NOBEL = "75072";
export const UTC_STOP = "75070";
