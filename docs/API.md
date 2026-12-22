# RushSD API Contract (v1)

The backend (M2) and the iOS app (M3+) are built against this contract. Change it here first, then in code.

All times are Unix epoch **seconds** (UTC). All responses are JSON (`content-type: application/json`). Only `GET` is supported.

Stop IDs are MTS platform IDs (one per direction). A **station** groups a station's two platforms so a client can show both directions side by side.

## `GET /v1/stops`
Every UCSD-area Blue Line platform in the bundled schedule.
```json
{
  "stops": [
    {
      "id": "77782",
      "name": "UC San Diego Central Campus Station",
      "lat": 32.8795,
      "lon": -117.2343,
      "headsigns": ["UTC"]
    }
  ]
}
```

## `GET /v1/stations`
Stations in line order, **north to south** (UTC first). Use this to build the stop picker, organized by direction.
```json
{
  "defaultStationId": "central-campus",
  "stations": [
    {
      "id": "central-campus",
      "name": "UCSD Central Campus",
      "north": { "stopId": "77782", "label": "To UTC" },
      "south": { "stopId": "77781", "label": "To Downtown" }
    },
    {
      "id": "utc",
      "name": "UTC",
      "north": null,
      "south": { "stopId": "77787", "label": "To Downtown" }
    }
  ]
}
```
- `north` / `south` is `null` where the station has no boardable platform in that direction (UTC is the north terminal).
- `label` is a short direction label. Southbound trips end at **12th & Imperial** or **San Ysidro**, so always show each arrival's `headsign` too.

## `GET /v1/arrivals?stop={stopId}&limit={n}`
- `limit`: optional, default 5, range 1 to 10
```json
{
  "stopId": "77781",
  "stopName": "UC San Diego Central Campus Station",
  "generatedAt": 1797480000,
  "source": "live",
  "feedTimestamp": 1797479990,
  "arrivals": [
    {
      "tripId": "15583241",
      "arrivalTime": 1797480240,
      "headsign": "San Ysidro",
      "direction": 0,
      "source": "live",
      "delaySeconds": 60
    }
  ]
}
```
- `source` at the top: `"live"` if the realtime feed was used, `"schedule"` if it fell back (no key, feed down, or feed unparseable).
- `source` on each arrival: `"live"` if the feed has an estimate for that trip, `"schedule"` if the trip is not in the feed yet (common near the north terminal). A `"live"` response can contain `"schedule"` arrivals.
- `feedTimestamp`: feed header time, or `null` when `source` is `"schedule"`.
- `delaySeconds`: present only when the feed reports it (negative = early).
- Canceled trips and skipped stops are omitted. Trips that end at this stop are omitted (not boardable).
- Arrivals are sorted by `arrivalTime` and cover the next 3 hours.
- Clients compute "minutes away" from `arrivalTime` themselves (the widget counts down locally).

## `GET /v1/station-arrivals?station={stationId}&limit={n}`
Both directions for one station in a single call (the side-by-side widget).
- `limit`: per direction, optional, default 3, range 1 to 10
```json
{
  "stationId": "central-campus",
  "stationName": "UCSD Central Campus",
  "generatedAt": 1797480000,
  "source": "live",
  "feedTimestamp": 1797479990,
  "north": {
    "stopId": "77782",
    "label": "To UTC",
    "arrivals": [ { "tripId": "...", "arrivalTime": 1797480240, "headsign": "UTC", "direction": 1, "source": "live" } ]
  },
  "south": {
    "stopId": "77781",
    "label": "To Downtown",
    "arrivals": [ { "tripId": "...", "arrivalTime": 1797480420, "headsign": "12th & Imperial", "direction": 0, "source": "schedule" } ]
  }
}
```
- `north` / `south` are `null` where `/v1/stations` has `null`. Arrival objects are identical to `/v1/arrivals`.

## `GET /v1/alerts`
Active alerts that affect the Blue Line or a UCSD-area platform.
```json
{
  "alerts": [
    { "id": "a1", "header": "Blue Line delays", "description": "...", "start": 1797480000, "end": null }
  ]
}
```
- Empty list when there are no alerts **or** the alerts feed is unavailable (alerts are best effort and never block arrivals).

## `GET /health`
```json
{ "ok": true, "source": "live", "feedAgeSeconds": 12, "feedError": null, "staticVersion": "2026-12-15T08:00:00Z" }
```
- `source`: what `/v1/arrivals` would use right now.
- `feedAgeSeconds`: seconds since the feed header timestamp, `null` when the feed is not in use.
- `feedError`: why the last trip-updates fetch failed (e.g. `"upstream HTTP 500"`, `"timeout"`, `"not configured"`), `null` after a successful fetch. Short, never contains keys or URLs. For diagnosing `source: "schedule"`.
- `staticVersion`: `generatedAt` of the bundled schedule.

## Errors
| Status | Body | When |
|---|---|---|
| 400 | `{"error": "unknown_stop"}` | stop ID not a UCSD Blue Line platform |
| 400 | `{"error": "unknown_station"}` | station ID not in `/v1/stations` |
| 400 | `{"error": "bad_request"}` | missing or invalid params |
| 404 | `{"error": "not_found"}` | unknown path |
| 405 | `{"error": "method_not_allowed"}` | anything other than `GET` |
| 503 | `{"error": "unavailable"}` | no schedule data bundled (should never happen in production) |

## Caching
- The Worker fetches the MTS trip-updates feed at most once per 30 s per location (Cache API), alerts at most once per 60 s.
- If a fetch fails, the last good feed up to 2 minutes old is reused; older than that, arrivals fall back to schedule.
- Responses carry `cache-control: public, max-age=10`.
