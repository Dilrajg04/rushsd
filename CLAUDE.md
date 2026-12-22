# RushSD

iOS app + Home/Lock Screen widget showing live UCSD Blue Line trolley arrivals.

## Read first
- `docs/SPEC.md` (scope), `docs/ARCHITECTURE.md` (data flow, time rules), `docs/API.md` (contract between backend and app)

## Stack
- `scripts/`: Python 3.11+, data layer + CLI. Run from `scripts/`: `python -m rushsd ...`
- `relay/`: tiny Vercel function that fetches MTS feeds for the Worker (MTS blocks Cloudflare's network). Token-protected; tests in `backend/test/relay.test.ts`
- `backend/`: Cloudflare Worker, TypeScript (M2). Pure logic in `src/` (time, schedule, realtime, alerts, stations, api); I/O only in `src/index.ts` and `src/feedSource.ts`
- `ios/`: SwiftUI, WidgetKit, ActivityKit (M4+). Core logic in the `ios/RushSDKit` Swift package (M3): models, API client, settings, go-now rule, widget timeline, walk estimate. No UIKit/SwiftUI/CoreLocation in RushSDKit.

## Rules
- Never call the live MTS feed in tests. Use fixtures in `scripts/tests/fixtures/` or build them in `conftest.py`.
- Python is the reference for arrival logic. After changing it, run `python tests/parity.py` to regenerate `backend/test/fixtures/parity/`; the TS port must match exactly.
- Never commit API keys. `MTS_API_KEY` lives in `scripts/.env` (gitignored), `backend/.dev.vars` (gitignored) and as a Vercel env var on the relay. The Worker holds `RELAY_URL` + `RELAY_TOKEN` as secrets.
- Parsing and filtering stay in pure functions; I/O stays at the edges.
- GTFS service day = noon minus 12h local (America/Los_Angeles); times can exceed 24:00:00.
- Any change to response shapes updates `docs/API.md` first, then `UPDATE_CONTRACT=1 npm test` in `backend/` to refresh the Swift contract fixtures.
- Go-now thresholds live only in `GoNowRule` (RushSDKit); widgets and the app never re-implement them.
- App logic goes in `RushStore` (RushSDKit) with tests; the app target holds only views and platform adapters (location, haptics). Widget logic goes in `WidgetPlan`/`WidgetLoader` (RushSDKit); `RushSDWidgets` holds only views, provider and configuration.

## Commands
- Tests: `cd scripts && pytest -q`
- Build static data: `cd scripts && python -m rushsd build-static`
- Arrivals: `cd scripts && python -m rushsd arrivals --stop "Central"`
- Worker checks: `cd backend && npm run check` (typecheck + vitest)
- Refresh bundled schedule: `cd scripts && python -m rushsd build-static && cd ../backend && npm run sync-static`, then commit `backend/data/ucsd_blue_line.json`
- Local Worker: `cd backend && npx wrangler dev` (secrets in `backend/.dev.vars`)
- Deploy: `cd backend && npm run deploy`; relay: merge to `main` (see `relay/README.md`)
- Diagnose schedule fallback: `curl .../health` and read `feedError`
- iOS core tests: `cd ios/RushSDKit && swift test`
- iOS app: `cd ios/RushSD && xcodegen && open RushSD.xcodeproj` (edit `project.yml`, never the generated project). Device signing: `Config/Local.xcconfig` with `DEVELOPMENT_TEAM`
