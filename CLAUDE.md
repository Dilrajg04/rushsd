# RushSD

iOS app + Home/Lock Screen widget showing live UCSD Blue Line trolley arrivals.

## Read first
- `docs/SPEC.md` (scope), `docs/ARCHITECTURE.md` (data flow, time rules), `docs/API.md` (contract between backend and app)

## Stack
- `scripts/`: Python 3.11+, data layer + CLI. Run from `scripts/`: `python -m rushsd ...`
- `backend/`: Cloudflare Worker, TypeScript (M2)
- `ios/`: SwiftUI, WidgetKit, ActivityKit; core logic in the `RushSDKit` Swift package (M3+)

## Rules
- Never call the live MTS feed in tests. Use fixtures in `scripts/tests/fixtures/` or build them in `conftest.py`.
- Never commit API keys. `MTS_API_KEY` lives in `scripts/.env` (gitignored) or as a Worker secret.
- Parsing and filtering stay in pure functions; I/O stays at the edges.
- GTFS service day = noon minus 12h local (America/Los_Angeles); times can exceed 24:00:00.
- Any change to response shapes updates `docs/API.md` first.

## Commands
- Tests: `cd scripts && pytest -q`
- Build static data: `cd scripts && python -m rushsd build-static`
- Arrivals: `cd scripts && python -m rushsd arrivals --stop "Central"`
