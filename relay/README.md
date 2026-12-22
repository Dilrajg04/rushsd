# RushSD relay (Vercel)

MTS returns HTTP 500 to requests from Cloudflare's network, so the Worker fetches the
MTS feeds through this relay. Two endpoints, both require `x-relay-token`:

- `GET /api/trip-updates` (needs `MTS_API_KEY`)
- `GET /api/alerts` (needs `MTS_ALERTS_KEY`, optional)

No dependencies, no caching (the Worker caches). Tests: `backend/test/relay.test.ts`.

## Deploy
```bash
cd relay
npx vercel link                                  # first time only
printf %s "$MTS_API_KEY" | npx vercel env add MTS_API_KEY production
printf %s "$RELAY_TOKEN" | npx vercel env add RELAY_TOKEN production
npx vercel --prod
```
