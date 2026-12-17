# RushSD

**Never miss the trolley.** A Home Screen and Lock Screen widget showing live UCSD Blue Line trolley arrivals.

> 🚧 In development. Current milestone: **M1, data layer**.

## How it works
MTS publishes its schedule (GTFS) and live trip updates (GTFS-Realtime). RushSD extracts the UCSD slice of the Blue Line, merges live predictions onto the schedule, and serves it to an iOS widget through a small backend. See [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md).

## Tech stack
| Layer | Tech |
|---|---|
| Data layer & CLI | Python, GTFS / GTFS-Realtime (protobuf) |
| Backend | Cloudflare Workers, TypeScript *(M2)* |
| iOS | SwiftUI, WidgetKit, ActivityKit *(M3-M6)* |
| CI | GitHub Actions |

## Roadmap
- [x] M0 Spec, architecture, API contract
- [x] M1 Data layer: schedule extraction, realtime merge, CLI, tests
- [ ] M2 Backend (Cloudflare Worker)
- [ ] M3 RushSDKit Swift package
- [ ] M4 iOS app
- [ ] M5 Widgets
- [ ] M6 Live Activity
- [ ] M7 Field test and TestFlight

## Quick start (data layer)
```bash
cd scripts
python3 -m venv .venv && source .venv/bin/activate
pip install -r requirements-dev.txt

pytest                                  # run the test suite (offline)
python -m rushsd build-static           # download MTS schedule, build UCSD slice
python -m rushsd stops                  # list UCSD Blue Line stops
python -m rushsd arrivals --stop Central
```

Live predictions need an MTS API key ([request one](https://www.sdmts.com/business-center/app-developers/real-time-data)). Put it in `scripts/.env` (gitignored):
```
MTS_API_KEY=your_key_here
MTS_ALERTS_KEY=key_shown_on_the_mts_real_time_data_page
```
Without a key, RushSD falls back to scheduled times and marks them `(sched)`.

## Engineering notes
- **Live merged onto schedule.** Realtime feeds only list trips already running; UCSD is near the north end of the line, so many trips are not in the feed yet. Those keep their scheduled time and are labeled as such.
- **GTFS-RT delay rules.** An explicit update for the stop wins, otherwise the latest earlier stop's delay carries forward, otherwise the trip-level delay.
- **Correct service-day math.** GTFS times count from "noon minus 12 h", which matters on DST days, and can exceed 24:00 for after-midnight trips.
- **Drop-off-only stops hidden.** Trips that end at a stop (e.g. arriving at UTC) are not listed there.
- **Offline tests.** 47 tests run against synthetic GTFS and GTFS-RT fixtures, with no network.

## Data
Transit data provided by San Diego MTS under its Developer License Agreement. RushSD is an independent student project, not affiliated with MTS.
