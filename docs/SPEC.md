# RushSD: Product Spec

**Tagline:** Never miss the trolley.
**Owner:** Dilraj Singh
**Status:** M1 (data layer)

## Problem
UCSD students checking when the next Blue Line trolley arrives have to open a transit app, search for their stop and wait for it to load. At a run to the platform, every few seconds count.

## Goal
Show the next Blue Line arrival at the user's UCSD stop on the Home Screen and Lock Screen, glanceable in under one second, without opening an app.

## Users
- **Primary:** UCSD students commuting on the Blue Line (UC San Diego Central, Health La Jolla, Executive Dr, Nobel Dr, VA Medical Center, UTC)
- **Secondary:** UCSD staff and UTC-area riders

## User stories (MVP)
1. As a rider, I pick my stop and direction once, and the widget remembers it.
2. As a rider, I glance at my Home Screen and see a live countdown to the next trolley.
3. As a rider, I can see the next 2 to 3 arrivals, not only the first.
4. As a rider, I can tell whether a time is **live** or **scheduled**.
5. As a rider, I see a clear banner when the Blue Line has a service alert.

## Later (post-MVP)
- Live Activity / Dynamic Island "Track this trolley"
- "Leave now" notification based on walking time to the stop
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
