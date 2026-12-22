# RushSD: Product Spec

**Tagline:** Never miss the trolley.
**Owner:** Dilraj Singh
**Status:** M2 backend live (`https://rushsd-api.rushsd.workers.dev`, MTS via Vercel relay); M3 RushSDKit done; M4 iPhone app in progress

## Problem
UCSD students checking when the next Blue Line trolley arrives have to open a transit app, search for their stop and wait for it to load. At a run to the platform, every few seconds count.

## Goal
Show the next Blue Line arrival at the user's UCSD stop on the Home Screen and Lock Screen, glanceable in under one second, without opening an app.

## Users
- **Primary:** UCSD students commuting on the Blue Line (UC San Diego Central, Health La Jolla, Executive Dr, Nobel Dr, VA Medical Center, UTC)
- **Secondary:** UCSD staff and UTC-area riders

## User stories (MVP)
1. As a rider, I pick my station once (default **UCSD Central Campus**), and the widget remembers it.
2. As a rider, I glance at my Home Screen and see **two live countdowns side by side**, one per direction (northbound toward Executive Dr / UTC, southbound toward Nobel Dr), each with its label.
3. As a rider, I can tell at a glance whether I need to **leave now** for either direction.
4. As a rider, I can tell whether a time is **live** or **scheduled**.
5. As a rider, I see a clear banner when the Blue Line has a service alert (medium and large widgets, app).
6. As a rider, I can choose to see a **countdown** ("4 min") or the **arrival time** ("12:48").

## Display rules
- **The countdown is to the trolley reaching the station**, identical for every rider. It never depends on the rider's location.
- **Display mode:** countdown or clock time, the rider's choice in the app. Default: countdown.
- **Direction labels:** default "UTC" (up arrow) and "Nobel" (down arrow); editable in the app. Every southbound trolley stops at Nobel Dr, so the default is always correct. Each arrival's headsign (12th & Imperial or San Ysidro) is shown where space allows.
- **Live vs scheduled:** filled dot = live estimate, hollow dot = schedule.

## "Go now" cue (walk time)
- Each direction row has three states, based on minutes until the trolley arrives (`t`) and the rider's walk time (`w`):
  - **Plain:** `t > w + 2`
  - **Go now:** `ceil(w / 2) <= t <= w + 2` (row inverts: white on a black pill)
  - **Too late:** `t < ceil(w / 2)` (can't make it even running): the row skips to the next trolley in that direction
- The 2 min buffer and the "half the walk" cutoff are tunables, revisited after field testing.
- **Walk time source:**
  - **Location off (default):** a walk time the rider sets once in the app. Default 5 min.
  - **Location on (opt-in, "While Using" + widget location):** walk time is estimated from the rider's position to the station platform, so the cue is right anywhere on campus. Widgets get location only every few minutes, so the estimate is periodic, not live.
- Location is never sent to the backend; the estimate is computed on device.

## Widgets
Black and white only (light and dark mode), SF Pro, SF Symbols. No animation beyond what WidgetKit supports (`Text(date, style: .timer)`, `.contentTransition(.numericText())`, timeline transitions).

| Widget | Content |
|---|---|
| **Small** (Home) | Station name (tiny); two rows: arrow + label + large countdown; go-now pill; live dot. No sentence. |
| **Medium** (Home) | Two columns, one per direction: "Rush to the trolley in" + large countdown, next 2 clock times below, alert in the header. |
| **Large** (Home) | Two columns with 4 arrivals each and the headsign, alerts banner, reserved space at top for the trolley graphic. |
| **Lock Screen rectangular** | Two compact rows: arrow + label + countdown; walking figure when it's go now. |

- Settings are per widget (long-press > Edit Widget): station, walk time, countdown or arrival time, labels. They move to the app's settings once App Groups are available.
- Widgets use the set walk time, not location, for now.
- Later trolleys always show clock times, since "18 min" would go stale between updates.
- Tinted and clear Home Screens flatten colors, so go-now is a heavy outline there instead of an inverted pill.
- Live estimates older than 20 min show as scheduled. Offline, the widget keeps the last times for that station until they run out, then says it can't load.
- All widget sizes are free (no monetization for now).

## App (nice-to-haves for MVP polish)
- Station picker organized by direction; Central Campus default
- Satisfying haptics throughout (widgets cannot vibrate; haptics live in the app)
- Apple HIG look and feel, black and white, space reserved for the trolley graphic

## Later (post-MVP)
- Live Activity / Dynamic Island "Track this trolley"
- "Leave now" push notification (uses the same go-now rule)
- Vehicle position on a mini map
- Apple Watch complication

## Non-goals
- Trip planning, fares, buses, other trolley lines (for now)

## Success metrics
- Widget prediction within ±1 min of actual arrival in 90% of field-test observations
- Widget never shows a blank or crashed state (always a time, a schedule fallback or a clear message)
- Backend p95 latency < 300 ms (cached)

## Constraints
- MTS data is subject to the MTS Developer License Agreement; MTS may rate-limit or change feeds.
- No MTS logos or branding; the app must not appear official.
- iOS limits widget refreshes, so "live" feel comes from timer text, not constant reloads.
- The widget timeline must precompute go-now and too-late transitions as entries, since the widget cannot run code between refreshes.
