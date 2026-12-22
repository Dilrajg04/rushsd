# RushSD relay (Vercel)

MTS returns HTTP 500 to requests from Cloudflare's network, so the Worker fetches the
MTS feeds through this relay. Two endpoints, both require `x-relay-token`:

- `GET /api/trip-updates` (needs `MTS_API_KEY`)
- `GET /api/alerts` (needs `MTS_ALERTS_KEY`, optional)

No dependencies, no caching (the Worker caches). Tests: `backend/test/relay.test.ts`.

## Deploy
Merging to `main` deploys automatically. The Vercel project's Root Directory must be `relay`
(Settings > Build and Deployment); otherwise the endpoints return 404 and the Worker falls
back to schedule times.

- Do not run `vercel --prod` from `relay/`: with that setting it looks for `relay/relay`.
- Do not run it from the repo root either: it could upload local `.env` files.
- To redeploy without a change, use Redeploy on the latest `main` deployment in the dashboard.

Environment variables (from `relay/`, then redeploy):
```bash
printf %s "$MTS_API_KEY" | npx vercel env add MTS_API_KEY production
printf %s "$RELAY_TOKEN" | npx vercel env add RELAY_TOKEN production
```

Check: `/api/trip-updates` without a token returns 401, and the Worker's `/health` says `"source":"live"`.
