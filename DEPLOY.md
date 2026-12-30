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
   - `PUBLIC_BASE_URL` — the public Render URL, for signed media links
   - `CORS_ORIGIN` — comma-separated browser origins, trimmed. Example: `https://undugadmin.netlify.app,https://undug-admin.onrender.com,http://localhost:5173`
7. After the first deploy, run migrations if the build step did not, then seed demo artists and tracks only if you still want sample data:
   - `npm run seed`
8. Create the first admin from a trusted machine with `DATABASE_URL` set:
   - `ADMIN_EMAIL=admin@undug.app ADMIN_PASSWORD=... npm run admin:create`
9. Before a public launch, remove demo rows:
   - `npm run seed:remove-demo`

`render.yaml` is included as a starting point. Point `DATABASE_URL` at the database you intend to use.

## Netlify admin

1. Create a Netlify site from the repository root.
2. Root `netlify.toml` sets `base = "admin"`, build command `npm ci && npm run build`, and publish directory `dist`.
3. `[build.environment]` sets `VITE_API_URL` to the Render API URL and `NODE_VERSION` to `22`.
4. The same file rewrites client routes to `index.html`.

The admin site is not reachable from the iOS app. Only admin accounts can sign in, and the server checks the role.

## Point the iOS app at the deployed API

Debug and release builds, including TestFlight and App Store builds, use `https://undug-api.onrender.com` by default. To move the API, change `APIConfig.defaultBaseURL` in `undug/Services/APIClient.swift` and set `PUBLIC_BASE_URL` on the server to the same URL.

On a debug build, the API settings on the welcome screen and in Settings can override that URL. The override is stored in UserDefaults under `undug.apiBaseURL`. Release builds ignore it.

The first time a build with the live default runs, it removes any local or non-HTTPS URL saved by an earlier build. Overrides saved after that are kept. If the server rejects a saved session at launch, the app signs out so the user can log in again.

The live API uses HTTPS and needs no App Transport Security exception. `Info.plist` allows plain HTTP only for local networking, `localhost`, and `127.0.0.1`, for local development.

## Local verification

```bash
# API
cd server && npm run migrate && npm run seed && npm run dev

# Admin
cd admin && npm run dev
```

Then switch a debug build to **Use local server**, sign up in the Simulator, dig a crate, submit a cropped artist clip, and approve it on the admin site.
