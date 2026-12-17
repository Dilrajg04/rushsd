# RushSD API Contract (v1)

The backend (M2) and the iOS app (M3+) are built against this contract. Change it here first, then in code.

All times are Unix epoch **seconds** (UTC). All responses are JSON. IDs and coordinates below are example values, not real MTS IDs.

## `GET /v1/stops`
```json
{
  "stops": [
    {
      "id": "75071",
      "name": "UC San Diego Central Campus Station",
      "lat": 32.8795,
      "lon": -117.2343,
      "headsigns": ["San Ysidro", "UTC"]
    }
  ]
}
```

## `GET /v1/arrivals?stop={stopId}&limit={n}`
- `limit`: optional, default 5, max 10
```json
{
  "stopId": "75071",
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
- `source` at the top: `"live"` if the realtime feed was used, `"schedule"` if it fell back.
- `delaySeconds`: present only when the feed reports it.
- Clients compute "minutes away" from `arrivalTime` themselves (the widget counts down locally).

### Errors
| Status | Body | When |
|---|---|---|
| 400 | `{"error": "unknown_stop"}` | stop ID not a UCSD Blue Line stop |
| 400 | `{"error": "bad_request"}` | missing or invalid params |
| 503 | `{"error": "unavailable"}` | live feed down **and** no schedule data |

## `GET /v1/alerts`
```json
{
  "alerts": [
    { "id": "a1", "header": "Blue Line delays", "description": "...", "start": 1797480000, "end": null }
  ]
}
```

## `GET /health`
```json
{ "ok": true, "feedAgeSeconds": 12, "staticVersion": "2026-12-15T08:00:00Z" }
```
