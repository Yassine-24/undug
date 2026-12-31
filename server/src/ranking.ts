import { SeededRng } from "./rng.js";
import { RANKING_VERSION, categoryForScore, tasteScore } from "./taste.js";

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

export type DrawPick = RankTrack & {
  score: number;
  category: "close" | "adjacent" | "wildcard" | null;
  exposure: boolean;
};

export type PersonalizedDrawInput = {
  artists: RankArtist[];
  tracks: RankTrack[];
  blocked: Set<string>;
  heard: Record<string, Date>;
  excludedTrackIDs: Set<string>;
  excludedArtistIDs: Set<string>;
  count: number;
  now: Date;
  seed: string;
  profile: import("./taste.js").TasteProfile;
  catalogForSimilarity: RankTrack[];
};

export function drawPersonalized(input: PersonalizedDrawInput): DrawPick[] {
  const eligible = eligibleForDraw(input);
  if (!eligible.length || input.count <= 0) return [];
  const scored = eligible.map((track) => {
    const score = tasteScore(track, input.profile, input.catalogForSimilarity);
    const hasEvidence = input.profile.favoriteGenres.length > 0 || input.profile.favoriteArtistIDs.length > 0 || input.profile.confidence > 0;
    return {
      ...track,
      score,
      category: categoryForScore(score, hasEvidence),
      exposure: false,
    };
  });
  const count = Math.min(input.count, new Set(scored.map((track) => track.artistId)).size);
  const quotas = allocateQuotas(count, input.profile.exploration, scored);
  const rng = new SeededRng(`${input.seed}|${RANKING_VERSION}`);
  const chosen: DrawPick[] = [];
  const usedArtists = new Set(input.excludedArtistIDs);

  const exposureTarget = exposureSlots(count, scored, input.artists);
  fillExposure(scored, chosen, usedArtists, exposureTarget, quotas, input.artists, rng);
  fillQuota(scored, chosen, usedArtists, quotas, rng);
  if (chosen.length < count) {
    fillAny(scored, chosen, usedArtists, count - chosen.length, rng);
  }
  return rng.shuffle(chosen).slice(0, count);
}

function eligibleForDraw(input: PersonalizedDrawInput): RankTrack[] {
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
  return (fresh.length ? fresh : playable).sort((a, b) => a.id.localeCompare(b.id));
}

function allocateQuotas(count: number, mix: "cautious" | "starting" | "adventurous", scored: DrawPick[]) {
  const table = {
    cautious: [6, 2, 0],
    starting: [5, 2, 1],
    adventurous: [4, 2, 2],
  }[mix];
  const raw = table.map((value) => (value / 8) * count);
  const floors = raw.map((value) => Math.floor(value));
  let leftover = count - floors.reduce((sum, value) => sum + value, 0);
  const order = raw
    .map((value, index) => ({ index, frac: value - Math.floor(value) }))
    .sort((a, b) => b.frac - a.frac || a.index - b.index);
  for (const item of order) {
    if (leftover <= 0) break;
    floors[item.index] += 1;
    leftover -= 1;
  }
  if (scored.every((track) => track.category == null)) {
    return { close: count, adjacent: 0, wildcard: 0, unclassified: true };
  }
  return { close: floors[0], adjacent: floors[1], wildcard: floors[2], unclassified: false };
}

function exposureSlots(count: number, scored: DrawPick[], artists: RankArtist[]): number {
  const known = artists.filter((artist) => Number.isFinite(artist.weeklyListeners));
  if (!known.length) return 0;
  const counts = new Set(known.map((artist) => artist.weeklyListeners));
  if (counts.size === 1) return 0;
  return Math.round(count / 4);
}

function fillExposure(
  scored: DrawPick[],
  chosen: DrawPick[],
  usedArtists: Set<string>,
  target: number,
  quotas: { close: number; adjacent: number; wildcard: number; unclassified: boolean },
  artists: RankArtist[],
  rng: SeededRng,
) {
  if (target <= 0) return;
  const low = lowExposureArtists(scored, artists);
  const pool = scored.filter((track) => low.has(track.artistId) && (track.category === "close" || track.category == null || track.score >= 0.4));
  let added = 0;
  while (added < target) {
    const pick = drawArtistTrack(pool, chosen, usedArtists, rng);
    if (!pick) break;
    pick.exposure = true;
    chosen.push(pick);
    usedArtists.add(pick.artistId);
    decrementQuota(quotas, pick.category);
    added += 1;
  }
}

function lowExposureArtists(scored: DrawPick[], artists: RankArtist[]): Set<string> {
  const byGenre = new Map<string, { id: string; listeners: number }[]>();
  for (const track of scored) {
    const artist = artists.find((item) => item.id === track.artistId);
    if (!artist || !Number.isFinite(artist.weeklyListeners)) continue;
    const list = byGenre.get(track.primaryGenre) ?? [];
    if (!list.some((item) => item.id === artist.id)) list.push({ id: artist.id, listeners: artist.weeklyListeners });
    byGenre.set(track.primaryGenre, list);
  }
  const low = new Set<string>();
  for (const list of byGenre.values()) {
    const sorted = [...list].sort((a, b) => a.listeners - b.listeners || a.id.localeCompare(b.id));
    const cut = Math.max(1, Math.ceil(sorted.length / 4));
    for (const artist of sorted.slice(0, cut)) low.add(artist.id);
  }
  return low;
}

function fillQuota(
  scored: DrawPick[],
  chosen: DrawPick[],
  usedArtists: Set<string>,
  quotas: { close: number; adjacent: number; wildcard: number; unclassified: boolean },
  rng: SeededRng,
) {
  for (const category of ["close", "adjacent", "wildcard"] as const) {
    while (quotas[category] > 0) {
      const pool = scored.filter((track) => (quotas.unclassified ? true : track.category === category));
      const pick = drawArtistTrack(pool, chosen, usedArtists, rng) ?? nearestFallback(scored, chosen, usedArtists, category, rng);
      if (!pick) break;
      chosen.push(pick);
      usedArtists.add(pick.artistId);
      quotas[category] -= 1;
    }
  }
}

function nearestFallback(
  scored: DrawPick[],
  chosen: DrawPick[],
  usedArtists: Set<string>,
  category: "close" | "adjacent" | "wildcard",
  rng: SeededRng,
) {
  const order = category === "close"
    ? ["adjacent", "wildcard"]
    : category === "adjacent"
      ? ["close", "wildcard"]
      : ["adjacent", "close"];
  for (const next of order) {
    const pick = drawArtistTrack(scored.filter((track) => track.category === next), chosen, usedArtists, rng);
    if (pick) return pick;
  }
  return drawArtistTrack(scored, chosen, usedArtists, rng);
}

function fillAny(scored: DrawPick[], chosen: DrawPick[], usedArtists: Set<string>, limit: number, rng: SeededRng) {
  for (let i = 0; i < limit; i += 1) {
    const pick = drawArtistTrack(scored, chosen, usedArtists, rng);
    if (!pick) break;
    chosen.push(pick);
    usedArtists.add(pick.artistId);
  }
}

function decrementQuota(
  quotas: { close: number; adjacent: number; wildcard: number },
  category: "close" | "adjacent" | "wildcard" | null,
) {
  if (category && quotas[category] > 0) quotas[category] -= 1;
  else if (quotas.close > 0) quotas.close -= 1;
  else if (quotas.adjacent > 0) quotas.adjacent -= 1;
  else if (quotas.wildcard > 0) quotas.wildcard -= 1;
}

function drawArtistTrack(pool: DrawPick[], chosen: DrawPick[], usedArtists: Set<string>, rng: SeededRng): DrawPick | null {
  const available = pool.filter((track) => !usedArtists.has(track.artistId) && !chosen.some((item) => item.id === track.id));
  if (!available.length) return null;
  const byArtist = new Map<string, DrawPick[]>();
  for (const track of available) {
    const list = byArtist.get(track.artistId) ?? [];
    list.push(track);
    byArtist.set(track.artistId, list);
  }
  const artists = [...byArtist.keys()].sort();
  const artistWeights = artists.map((artistId) => {
    const best = Math.max(...(byArtist.get(artistId) ?? []).map((track) => trackWeight(track.score)));
    return best;
  });
  const artistId = pickWeighted(artists, artistWeights, rng);
  const tracks = (byArtist.get(artistId) ?? []).sort((a, b) => a.id.localeCompare(b.id));
  const track = pickWeighted(tracks, tracks.map((item) => trackWeight(item.score)), rng);
  return { ...track };
}

function trackWeight(score: number): number {
  return Math.exp((score - 1) / 0.2);
}

function pickWeighted<T>(items: T[], weights: number[], rng: SeededRng): T {
  const total = weights.reduce((sum, value) => sum + value, 0);
  let cursor = rng.nextUnit() * total;
  for (let i = 0; i < items.length; i += 1) {
    cursor -= weights[i];
    if (cursor < 0) return items[i];
  }
  return items[items.length - 1];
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
