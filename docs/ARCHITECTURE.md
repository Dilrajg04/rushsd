# RushSD: Architecture

```
 MTS static GTFS (zip, weekly)          MTS GTFS-Realtime (protobuf, ~30s)
            |                                        |
            v                                        |
  scripts/  build-static  ---> ucsd_blue_line.json   |
            (Python, M1)              |              |
                                      v              v
                       backend/  Cloudflare Worker (TypeScript, M2)
                                 - holds the MTS API key (secret)
                                 - parses GTFS-RT, filters to UCSD Blue Line stops
                                 - 30 s cache, schedule fallback when feed is down
                                      |
                               JSON (docs/API.md)
                                      |
                 +--------------------+--------------------+
                 v                                         v
   ios/ RushSDKit (Swift package, M3)          APNs push (M6, Live Activity)
        models, API client, timeline logic
                 |
     +-----------+-----------+
     v                       v
  App (SwiftUI, M4)    Widget (WidgetKit, M5)
     \_____ App Group (shared stop selection) ____/
```

## Key decisions

| Decision | Why |
|---|---|
| Precompute a small static JSON instead of shipping the GTFS zip | The full schedule is tens of MB; the UCSD Blue Line slice is a few hundred KB, small enough to bundle in the Worker. |
| Backend proxy instead of calling MTS from the phone | Keeps the API key secret, caches for all users (protects MTS rate limits), and converts protobuf to simple JSON. |
| Pure functions for parsing (Python and TS) | Testable against saved fixtures without network access. |
| Schedule fallback | The widget always has something truthful to show, marked `"source": "schedule"`. |
| `Text(date, style: .timer)` in the widget | Ticks every second without spending the widget refresh budget. |

## Time handling
- GTFS times are seconds after the **service day start**, defined by GTFS as "noon minus 12 hours" local time (America/Los_Angeles). This handles DST correctly.
- Times can exceed 24:00:00 (after-midnight trips belong to the previous service day). The schedule lookup checks yesterday's and today's service days.
- GTFS-RT gives either an absolute `time` or a `delay`. With only a delay, arrival = scheduled time + delay.

## Repo layout
```
rushsd/
  docs/          spec, architecture, API contract
  scripts/       Python data layer, CLI, tests (M1)
  backend/       Cloudflare Worker (M2)
  ios/           Xcode project, RushSDKit (M3-M6)
  .github/       CI
```
