import "dotenv/config";
import fs from "node:fs";
import path from "node:path";
import { fileURLToPath } from "node:url";
import { query, pool } from "./db.js";
import { createMediaStore } from "./storage.js";
import { refreshUnopenedTodayCrates } from "./crate.js";

const root = path.resolve(path.dirname(fileURLToPath(import.meta.url)), "../..");
const catalog = JSON.parse(fs.readFileSync(path.join(root, "undug/Resources/catalog.json"), "utf8")) as {
  artists: Array<{
    id: string;
    name: string;
    city: string;
    bio: string;
    genres: string[];
    weeklyListeners: number;
    verified: boolean;
    artwork: string;
  }>;
  tracks: Array<{
    id: string;
    artistId: string;
    title: string;
    primaryGenre: string;
    secondaryGenre?: string | null;
    descriptors: string[];
    explicit: boolean;
    unreleased: boolean;
    plannedReleaseDate?: string | null;
    releaseURL?: string | null;
    clip: string;
    durationSeconds: number;
    status: string;
    territories: string[];
    coverArt?: string | null;
    excerptStartSeconds?: number;
  }>;
};

const media = createMediaStore();

async function putFile(key: string, file: string, type: string) {
  if (!fs.existsSync(file)) throw new Error(`Missing demo media file: ${file}`);
  await media.put(key, fs.readFileSync(file), type, true);
}

export async function seedDemoCatalog() {
  for (const artist of catalog.artists) {
    const artworkKey = artist.artwork ? `artwork/${artist.artwork}` : null;
    if (artist.artwork) {
      await putFile(artworkKey!, path.join(root, "undug/Resources/Artwork", artist.artwork), "image/jpeg");
    }
    await query(
      `INSERT INTO artists (id, name, city, bio, genres, weekly_listeners, verified, artwork_key, demo)
       VALUES ($1,$2,$3,$4,$5,$6,$7,$8,true)
       ON CONFLICT (id) DO UPDATE SET
         name = EXCLUDED.name, city = EXCLUDED.city, bio = EXCLUDED.bio, genres = EXCLUDED.genres,
         weekly_listeners = EXCLUDED.weekly_listeners, verified = EXCLUDED.verified,
         artwork_key = EXCLUDED.artwork_key, demo = true`,
      [artist.id, artist.name, artist.city, artist.bio, artist.genres, artist.weeklyListeners, artist.verified, artworkKey],
    );
  }
  for (const track of catalog.tracks) {
    const clipKey = `clips/${track.clip}`;
    await putFile(clipKey, path.join(root, "undug/Resources/Clips", track.clip), "audio/mp4");
    let coverKey: string | null = null;
    if (track.coverArt) {
      coverKey = `artwork/${track.coverArt}`;
      await putFile(coverKey, path.join(root, "undug/Resources/Artwork", track.coverArt), "image/jpeg");
    }
    await query(
      `INSERT INTO tracks (
        id, artist_id, title, primary_genre, secondary_genre, descriptors, explicit, unreleased,
        planned_release_date, release_url, clip_key, duration_seconds, status, territories, cover_key,
        excerpt_start_seconds, demo
      ) VALUES ($1,$2,$3,$4,$5,$6,$7,$8,$9,$10,$11,$12,$13,$14,$15,$16,true)
      ON CONFLICT (id) DO UPDATE SET
        artist_id = EXCLUDED.artist_id, title = EXCLUDED.title,
        primary_genre = EXCLUDED.primary_genre, secondary_genre = EXCLUDED.secondary_genre,
        descriptors = EXCLUDED.descriptors, explicit = EXCLUDED.explicit,
        unreleased = EXCLUDED.unreleased, planned_release_date = EXCLUDED.planned_release_date,
        release_url = EXCLUDED.release_url, clip_key = EXCLUDED.clip_key,
        duration_seconds = EXCLUDED.duration_seconds, status = EXCLUDED.status,
        territories = EXCLUDED.territories, cover_key = EXCLUDED.cover_key,
        excerpt_start_seconds = EXCLUDED.excerpt_start_seconds, demo = true`,
      [
        track.id,
        track.artistId,
        track.title,
        track.primaryGenre,
        track.secondaryGenre ?? null,
        track.descriptors,
        track.explicit,
        track.unreleased,
        track.plannedReleaseDate ?? null,
        track.releaseURL ?? null,
        clipKey,
        track.durationSeconds,
        track.status,
        track.territories,
        coverKey,
        track.excerptStartSeconds ?? 0,
      ],
    );
  }
  const refreshedCrates = await refreshUnopenedTodayCrates();
  console.log(
    `seeded ${catalog.artists.length} demo artists and ${catalog.tracks.length} demo tracks; refreshed ${refreshedCrates} unopened crates`,
  );
  return refreshedCrates;
}

if (path.resolve(process.argv[1] ?? "") === fileURLToPath(import.meta.url)) {
  seedDemoCatalog()
    .then(() => pool.end())
    .catch(async (error) => {
      console.error(error);
      process.exitCode = 1;
      await pool.end();
    });
}
