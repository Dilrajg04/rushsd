// Service alerts filtered to the Blue Line and UCSD-area platforms.
// Port of blue_line_alerts() in scripts/rushsd/realtime.py.

import type { Alert, RtAlert, RtFeed, RtTranslatedString, StaticData } from "./types";

function text(ts: RtTranslatedString | undefined): string {
  const tr = ts?.translation ?? [];
  const en = tr.find((t) => ["", "en", "en-US"].includes(t.language ?? ""));
  if (en) return en.text;
  return tr.length ? tr[0].text : "";
}

function isActive(alert: RtAlert, now: number | null): boolean {
  const periods = alert.activePeriod ?? [];
  if (now === null || periods.length === 0) return true;
  return periods.some((p) => (!p.start || p.start <= now) && (!p.end || now <= p.end));
}

export function blueLineAlerts(feed: RtFeed, data: StaticData, now: number | null = null): Alert[] {
  const routeIds = new Set(data.routeIds ?? []);
  const stopIds = new Set((data.stops ?? []).map((s) => s.id));
  const out: Alert[] = [];

  for (const entity of feed.entity ?? []) {
    const alert = entity.alert;
    if (!alert) continue;
    const relevant = (alert.informedEntity ?? []).some(
      (ie) => routeIds.has(ie.routeId ?? "") || stopIds.has(ie.stopId ?? ""),
    );
    if (!relevant || !isActive(alert, now)) continue;
    const period = alert.activePeriod?.[0];
    out.push({
      id: entity.id,
      header: text(alert.headerText),
      description: text(alert.descriptionText),
      start: period?.start ? period.start : null,
      end: period?.end ? period.end : null,
    });
  }
  return out;
}
