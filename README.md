# undug

Native SwiftUI iOS app for discovering emerging independent musicians. Dig deeper.

This repository holds the pilot MVP: a daily listener crate, a Dug crate of kept records, a local ranking engine, invited artist submission, and a reviewer queue. The app runs entirely on sample data. No backend keys are required.

## Open the project

1. Open `undug.xcodeproj` in Xcode 16 or later.
2. Choose an iPhone simulator running iOS 17 or later.
3. Run the `undug` scheme.

The first launch asks for age, optional genres, and optional favorite artists. Listeners must be 16 or older.

## Sample catalog

`undug/Resources` contains a generated catalog of fictional artists, original placeholder sleeves, and original 30-second clips. Nothing in the sample set is taken from Spotify, Apple Music, or any other streaming catalog.

Regenerate media with:

```bash
python3 Scripts/generate_sample_media.py
```

## Demo access

- Artist studio: Settings → invite code `UNDUG-ARTIST` (18+ accounts only)
- Reviewer queue: Settings → reviewer code `UNDUG-REVIEW`

## Architecture

- SwiftUI, iOS 17+
- `CatalogServing` plus `MockCatalogService` so a hosted database can replace the local sample later
- Daily ranking uses genres, tags, dug records, follows, and revisits. No paid model.
- About 20% of each crate is reserved for lower-exposure artists who match the listener
- Teen behavioral personalization is off by default
- Analytics stay on device behind `AnalyticsLogging`

## Pilot metrics logged locally

- First listen after 10 seconds of active play, or an earlier dig or follow
- Dug-track revisits within 7 days
- Follows, digs, more-picks requests, reports, and takedowns
