# undug

Native SwiftUI iOS app for discovering emerging independent musicians.

This repository holds the listener app, the Node/Postgres API in `/server`, and the admin site in `/admin`. A local mock catalog remains available as offline/demo mode behind `CatalogServing`.

## Open the project

1. Open `undug.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator running iOS 17 or later.
3. Start the API, then run the `undug` scheme.

The first launch asks you to create an account. Listeners must be 18 or older and confirm the Terms and Privacy Policy.

## Beta setup

See [beta handoff](BETA-STATUS.md) before running the signup or moderation flow. The server needs a verified Resend sender and an API key to deliver codes. Artists need an invitation. Manual taste selection works without any streaming account.

## Local API

```bash
cd server
cp .env.example .env
# Set DATABASE_URL to your local Postgres database.
npm install
npm run migrate
npm run seed
npm run dev
```

The Simulator talks to `http://localhost:8787` by default. Change the API URL in Settings on a debug build.

## Admin

```bash
cd admin
cp .env.example .env
npm install
npm run dev
```

Create the first admin with `npm run admin:create` in `/server`. Role checks happen on the server.

## Sample catalog

`undug/Resources` contains a generated catalog of fictional artists, original placeholder sleeves, and original 30-second clips. Nothing in the sample set is taken from Spotify, Apple Music, or any other streaming catalog. Seeded server rows are marked as demo data. In `/server`, preview removal with `npm run seed:remove-demo`. After verifying a backup, use `npm run seed:remove-demo -- --apply` to remove them.

## Architecture

- SwiftUI, iOS 17+
- `CatalogServing` plus `MockCatalogService` for offline/demo mode
- Daily ranking uses genres, tags, dug records, follows, and revisits. No paid model.
- About 20% of each crate is reserved for lower-exposure artists who match the listener
- Auth tokens stay in the Keychain
- Legal drafts live in `/legal` and are marked for lawyer review
