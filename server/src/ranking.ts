export type Genre = "rap" | "R&B" | "alternative hip-hop" | "EDM";

export interface RankArtist {
  id: string;
  weeklyListeners: number;
}

export interface RankTrack {
  id: string;
  artistId: string;
  primaryGenre: string;
  secondaryGenre: string | null;
  descriptors: string[];
  status: string;
}

export interface RankInput {
  artists: RankArtist[];
  tracks: RankTrack[];
  favoriteGenres: string[];
  favoriteArtistIDs: string[];
  savedTrackIDs: string[];
  follows: Set<string>;
  blocked: Set<string>;
  skipCounts: Record<string, number>;
  heard: Record<string, Date>;
  personalization: boolean;
  excludedTrackIDs: Set<string>;
  excludedArtistIDs: Set<string>;
  count: number;
  now: Date;
  dayKey: string;
}

const nearby: Record<string, string[]> = {
  rap: ["alternative hip-hop", "R&B"],
  "R&B": ["rap", "alternative hip-hop"],
  "alternative hip-hop": ["rap", "R&B", "EDM"],
  EDM: ["alternative hip-hop"],
};

export function dailyCount(availableArtists: number): number {
  if (availableArtists >= 10) return 8;
  if (availableArtists >= 5) return Math.min(8, availableArtists);
  return availableArtists;
}

export function buildCrate(input: RankInput): RankTrack[] {
  const eligible = eligibleTracks(input);
  if (!eligible.length) return [];
  const count = Math.min(input.count, eligible.length);
  const reservedTarget = count >= 8 ? 2 : 1;
  const nearbyTarget = count >= 8 ? 1 : count >= 5 ? 1 : 0;
  const closeTarget = Math.max(0, count - reservedTarget - nearbyTarget);
  const chosen: RankTrack[] = [];
  const used = new Set(input.excludedArtistIDs);

  append(reservedCandidates(eligible, input), chosen, used, reservedTarget);
  append(closeCandidates(eligible, input), chosen, used, closeTarget);
  append(nearbyCandidates(eligible, input), chosen, used, nearbyTarget);
  if (chosen.length < count) {
    append(
      [...closeCandidates(eligible, input), ...nearbyCandidates(eligible, input), ...reservedCandidates(eligible, input)],
      chosen,
      used,
      count - chosen.length,
    );
  }
  return mix(chosen, input.dayKey).slice(0, count);
}

function eligibleTracks(input: RankInput): RankTrack[] {
  const cutoff = input.now.getTime() - 3 * 24 * 60 * 60 * 1000;
  const artistIDs = new Set(input.artists.map((artist) => artist.id));
  const playable = input.tracks.filter((track) => {
    if (track.status !== "approved") return false;
    if (input.blocked.has(track.artistId)) return false;
    if (input.excludedTrackIDs.has(track.id)) return false;
    if (input.excludedArtistIDs.has(track.artistId)) return false;
    return artistIDs.has(track.artistId);
  });
  const fresh = playable.filter((track) => {
    const heardAt = input.heard[track.id];
    return !heardAt || heardAt.getTime() < cutoff;
  });
  return onePerArtist(fresh.length ? fresh : playable, input);
}

function onePerArtist(tracks: RankTrack[], input: RankInput): RankTrack[] {
  const best = new Map<string, RankTrack>();
  for (const track of tracks) {
    const current = best.get(track.artistId);
    if (!current || score(track, input) > score(current, input) || (score(track, input) === score(current, input) && track.id < current.id)) {
      best.set(track.artistId, track);
    }
  }
  return [...best.values()].sort((a, b) => a.id.localeCompare(b.id));
}

function matchesTaste(track: RankTrack, input: RankInput, nearbyMatch: boolean): boolean {
  if (!input.favoriteGenres.length) return true;
  const genres = new Set([track.primaryGenre, track.secondaryGenre].filter(Boolean) as string[]);
  if (input.favoriteGenres.some((genre) => genres.has(genre))) return true;
  if (!nearbyMatch) return false;
  const near = new Set(input.favoriteGenres.flatMap((genre) => nearby[genre] ?? []));
  return [...genres].some((genre) => near.has(genre));
}

function exposure(track: RankTrack, input: RankInput): number {
  return input.artists.find((artist) => artist.id === track.artistId)?.weeklyListeners ?? 0;
}

function score(track: RankTrack, input: RankInput): number {
  let value = 1;
  if (input.favoriteGenres.includes(track.primaryGenre) || (track.secondaryGenre && input.favoriteGenres.includes(track.secondaryGenre))) value += 4;
  if (input.favoriteArtistIDs.includes(track.artistId)) value += 3;
  if (input.follows.has(track.artistId)) value += 2;
  if (input.personalization) {
    if (input.savedTrackIDs.includes(track.id)) value += 1.5;
    if ((input.skipCounts[track.primaryGenre] ?? 0) >= 3) value -= 0.7;
  }
  value += Math.max(0, 2 - exposure(track, input) / 50);
  return value;
}

function reservedCandidates(tracks: RankTrack[], input: RankInput): RankTrack[] {
  const relevant = tracks.filter((track) => matchesTaste(track, input, false) || input.favoriteGenres.length === 0);
  const grouped = new Map<string, RankTrack[]>();
  for (const track of relevant) {
    const list = grouped.get(track.primaryGenre) ?? [];
    list.push(track);
    grouped.set(track.primaryGenre, list);
  }
  const picked: RankTrack[] = [];
  for (const genre of [...grouped.keys()].sort()) {
    const sorted = (grouped.get(genre) ?? []).sort((a, b) => exposure(a, input) - exposure(b, input) || a.id.localeCompare(b.id));
    picked.push(...sorted.slice(0, Math.max(1, Math.ceil(sorted.length / 4))));
  }
  return picked.sort((a, b) => exposure(a, input) - exposure(b, input) || a.id.localeCompare(b.id));
}

function closeCandidates(tracks: RankTrack[], input: RankInput): RankTrack[] {
  return tracks
    .filter((track) => matchesTaste(track, input, false) || input.favoriteGenres.length === 0)
    .sort((a, b) => score(b, input) - score(a, input) || a.id.localeCompare(b.id));
}

function nearbyCandidates(tracks: RankTrack[], input: RankInput): RankTrack[] {
  return tracks
    .filter((track) => matchesTaste(track, input, true) && !matchesTaste(track, input, false))
    .sort((a, b) => score(b, input) - score(a, input) || a.id.localeCompare(b.id));
}

function append(candidates: RankTrack[], chosen: RankTrack[], used: Set<string>, limit: number) {
  let added = 0;
  for (const track of candidates) {
    if (added >= limit) break;
    if (used.has(track.artistId) || chosen.some((item) => item.id === track.id)) continue;
    chosen.push(track);
    used.add(track.artistId);
    added += 1;
  }
}

function mix(tracks: RankTrack[], seed: string): RankTrack[] {
  const items = [...tracks];
  let state = hash(seed);
  for (let i = items.length - 1; i > 0; i -= 1) {
    state = next(state);
    const j = Number(state % BigInt(i + 1));
    [items[i], items[j]] = [items[j], items[i]];
  }
  return items;
}

function hash(seed: string): bigint {
  let value = 5381n;
  for (const byte of Buffer.from(seed)) {
    value = ((value << 5n) + value + BigInt(byte)) & 0xffffffffffffffffn;
  }
  return value === 0n ? 0x9e3779b97f4a7c15n : value;
}

function next(state: bigint): bigint {
  state = (state + 0x9e3779b97f4a7c15n) & 0xffffffffffffffffn;
  let z = state;
  z = ((z ^ (z >> 30n)) * 0xbf58476d1ce4e5b9n) & 0xffffffffffffffffn;
  z = ((z ^ (z >> 27n)) * 0x94d049bb133111ebn) & 0xffffffffffffffffn;
  return z ^ (z >> 31n);
}
