# Deploy undug

Do not commit connection strings, `.env` files, or admin passwords.

## Render API and Postgres

1. Create a Render Postgres database, or use the existing undug database.
2. Create a Render web service from this repository.
3. Set the root directory to `server`.
4. Build command: `npm ci && npm run build && npm run migrate`
5. Start command: `npm start`
6. Set environment variables:
   - `DATABASE_URL` — the Render Postgres connection string. Render requires SSL for external connections.
   - `JWT_SECRET` — a long random string
   - `MEDIA_SIGNING_SECRET` — a long random string
   - `MEDIA_STORE=postgres`
   - Set `RESEND_API_KEY` and a verified `MAIL_FROM` sender. Never expose them to the client. Test delivery on staging before requiring verification.
   - Set `PILOT_MARKET` to the single cleared two-letter market. Restrict tester eligibility separately.
   - `PUBLIC_BASE_URL` — the public Render URL, for signed media links
   - `CORS_ORIGIN` — comma-separated browser origins, trimmed. Example: `https://undugadmin.netlify.app,https://undug-admin.onrender.com,http://localhost:5173`
   - `PERSONALIZED_PICKS` — `1` enables the picks-v2 ranker. Set `0` to keep the previous ranker for new draws. Issued crates stay unchanged either way.
   - `PERSONALIZED_EXTRAS` — `1` allows new extras batches. Set `0` to pause new extras while still serving already issued batches.
7. After the first deploy, run migrations if the build step did not, then seed demo artists and tracks only if you still want sample data. Run `npm run seed` again whenever you change `undug/Resources/catalog.json`; it uploads the bundled media, updates the matching demo rows, and refreshes only today's crates that have not been opened or acted on. For a one-time live seed, set `UNDUG_SEED_DEMO_ON_START=1` on the API service, deploy, then remove the variable or set it to `0` immediately after the seed completes:
   - `npm run seed`
   - Crates that already started stay intact; new samples can enter the next crate.
8. Create the first admin from a trusted machine with `DATABASE_URL` set:
   - `ADMIN_EMAIL=admin@undug.app ADMIN_PASSWORD=... npm run admin:create`
9. Before a public launch, remove demo rows:
   - Run `npm run seed:remove-demo` to preview, verify a restorable backup, then use `npm run seed:remove-demo -- --apply`.

`render.yaml` is included as a starting point. Point `DATABASE_URL` at the database you intend to use.

## Netlify admin

1. Create a Netlify site from the repository root.
2. Root `netlify.toml` sets `base = "admin"`, build command `npm ci && npm run build`, and publish directory `dist`.
3. `[build.environment]` sets `VITE_API_URL` to the Render API URL and `NODE_VERSION` to `22`.
4. The same file rewrites client routes to `index.html`.

The admin site is not reachable from the iOS app. Only admin accounts can sign in, and the server checks the role.

## Point the iOS app at the deployed API

On a debug build, open Settings and set the API base URL to the Render URL.

For a TestFlight or App Store build, set the default in `APIConfig` or ship a configuration value, and keep App Transport Security limited to the hosts you actually use. Localhost HTTP is allowed for Simulator development only.

## Local verification

```bash
# API
cd server && npm run migrate && npm run seed && npm run dev

# Admin
cd admin && npm run dev
```

Then sign up in the Simulator, dig a crate, submit a cropped artist clip, and approve it on the admin site.
