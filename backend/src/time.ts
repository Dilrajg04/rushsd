// GTFS time helpers. Port of scripts/rushsd/timeutil.py.
//
// GTFS stop times count from the service day start, defined as "noon minus 12 h"
// local time (America/Los_Angeles). On DST change days that is not midnight.
// Dates are handled as "YYYYMMDD" strings, matching GTFS and GTFS-RT start_date.

export const AGENCY_TZ = "America/Los_Angeles";

const fmt = new Intl.DateTimeFormat("en-US", {
  timeZone: AGENCY_TZ,
  hourCycle: "h23",
  year: "numeric",
  month: "2-digit",
  day: "2-digit",
  hour: "2-digit",
  minute: "2-digit",
  second: "2-digit",
});

function localParts(epoch: number): Record<string, number> {
  const out: Record<string, number> = {};
  for (const p of fmt.formatToParts(new Date(epoch * 1000))) {
    if (p.type !== "literal") out[p.type] = Number(p.value);
  }
  return out;
}

/** Seconds to add to UTC to get local wall-clock time at `epoch` (e.g. -28800 for PST). */
function tzOffset(epoch: number): number {
  const p = localParts(epoch);
  const asUtc = Date.UTC(p.year, p.month - 1, p.day, p.hour, p.minute, p.second) / 1000;
  return asUtc - epoch;
}

function ymdParts(ymd: string): [number, number, number] {
  return [Number(ymd.slice(0, 4)), Number(ymd.slice(4, 6)), Number(ymd.slice(6, 8))];
}

/** Epoch seconds of "noon minus 12 h" on the given service date. */
export function serviceDayStart(ymd: string): number {
  const [y, m, d] = ymdParts(ymd);
  const noonAsUtc = Date.UTC(y, m - 1, d, 12) / 1000;
  // Two passes: noon is never near a DST transition (they happen at 2 am).
  let noon = noonAsUtc - tzOffset(noonAsUtc);
  noon = noonAsUtc - tzOffset(noon);
  return noon - 12 * 3600; // absolute seconds, not wall-clock math
}

/** Local calendar date of an epoch, as YYYYMMDD. */
export function localDate(epoch: number): string {
  const p = localParts(epoch);
  return `${p.year}${String(p.month).padStart(2, "0")}${String(p.day).padStart(2, "0")}`;
}

export function addDays(ymd: string, days: number): string {
  const [y, m, d] = ymdParts(ymd);
  const t = new Date(Date.UTC(y, m - 1, d + days));
  return `${t.getUTCFullYear()}${String(t.getUTCMonth() + 1).padStart(2, "0")}${String(t.getUTCDate()).padStart(2, "0")}`;
}

/** Monday = 0 ... Sunday = 6, matching the calendar "days" array. */
export function weekday(ymd: string): number {
  const [y, m, d] = ymdParts(ymd);
  return (new Date(Date.UTC(y, m - 1, d)).getUTCDay() + 6) % 7;
}
