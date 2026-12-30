# undug

Native SwiftUI iOS app for discovering emerging independent musicians.

This repository holds the listener app, the Node/Postgres API in `/server`, and the admin site in `/admin`. A local mock catalog remains available as offline/demo mode behind `CatalogServing`.

## Open the project

1. Open `undug.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator running iOS 17 or later.
3. Run the `undug` scheme.

The app talks to the live API at `https://undug-api.onrender.com` by default, so you don't need to run a server. The default lives in `APIConfig` in `undug/Services/APIClient.swift`.

The first launch asks you to create an account. Listeners must be 18 or older and confirm the Terms and Privacy Policy.

## Local API

To develop against your own server, start it locally:

```bash
cd server
cp .env.example .env
# Set DATABASE_URL to your local Postgres database.
npm install
npm run migrate
npm run seed
npm run dev
```

Then, on a debug build, open the API settings and tap **Use local server** (`http://localhost:8787`), or enter another URL and tap **Save API URL**. The API settings are on the welcome screen (the **API:** link) and in Settings after you sign in. Tap **Use live API** to switch back. The override is saved across launches. Release builds always use the live API.

## Admin

```bash
cd admin
cp .env.example .env
npm install
npm run dev
```

Create the first admin with `npm run admin:create` in `/server`. Role checks happen on the server.

## Sample catalog

`undug/Resources` contains a generated catalog of fictional artists, original placeholder sleeves, and original 30-second clips. Nothing in the sample set is taken from Spotify, Apple Music, or any other streaming catalog. Seeded server rows are marked as demo data. Remove them before launch with `npm run seed:remove-demo` in `/server`.

## Architecture

- SwiftUI, iOS 17+
- `CatalogServing` plus `MockCatalogService` for offline/demo mode
- Daily ranking uses genres, tags, dug records, follows, and revisits. No paid model.
- About 20% of each crate is reserved for lower-exposure artists who match the listener
- Auth tokens stay in the Keychain
- Legal drafts live in `/legal` and are marked for lawyer review
