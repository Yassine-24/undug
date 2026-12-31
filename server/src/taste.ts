import { historySource, type HistoryAffinity } from "./historySource.js";

export const RANKING_VERSION = "picks-v2";

export type MatchCategory = "close" | "adjacent" | "wildcard";
export type ExplorationMixName = "cautious" | "starting" | "adventurous";

export type TasteTrack = {
  id: string;
  artistId: string;
  primaryGenre: string;
  secondaryGenre: string | null;
  descriptors: string[];
  durationSeconds?: number;
};

export type TasteEvent = {
  id: string;
  kind: "dig" | "skip" | "follow" | "unfollow" | "revisit";
  trackId?: string;
  artistId: string;
  genres: string[];
  tags: string[];
  listenSeconds?: number | null;
  durationSeconds?: number | null;
  at: Date;
  dayKey: string;
  category?: MatchCategory | null;
  undone?: boolean;
};

export type TasteProfile = {
  favoriteGenres: string[];
  favoriteArtistIDs: string[];
  learningEnabled: boolean;
  confidence: number;
  behaviorWeight: number;
  artistWeight: number;
  signupWeight: number;
  recentShare: number;
  longShare: number;
  shifted: boolean;
  exploration: ExplorationMixName;
  shortFeatures: Record<string, number>;
  longFeatures: Record<string, number>;
  history: HistoryAffinity[];
};

const nearby: Record<string, string[]> = {
  rap: ["alternative hip-hop", "R&B"],
  "R&B": ["rap", "alternative hip-hop"],
  "alternative hip-hop": ["rap", "R&B", "EDM"],
  EDM: ["alternative hip-hop"],
};

export function personalizedPicksEnabled(): boolean {
  return process.env.PERSONALIZED_PICKS !== "0";
}

export function featureIds(track: { primaryGenre: string; secondaryGenre?: string | null; descriptors?: string[] }) {
  const genres = [track.primaryGenre, track.secondaryGenre].filter(Boolean).map((value) => normalizeId(value!));
  const tags = (track.descriptors ?? []).map(normalizeId);
  return { genres: unique(genres), tags: unique(tags) };
}

export function normalizeId(value: string): string {
  return value.trim().toLowerCase();
}

export function skipEvidence(listenSeconds: number | null | undefined, durationSeconds: number | null | undefined): number {
  if (listenSeconds == null || !Number.isFinite(listenSeconds) || durationSeconds == null || !Number.isFinite(durationSeconds) || durationSeconds <= 0) {
    return -0.05;
  }
  if (listenSeconds < 2) return -0.05;
  const ratio = listenSeconds / durationSeconds;
  if (ratio < 0.5) return -0.35;
  if (ratio < 0.9) return -0.15;
  return -0.05;
}

export function isQualifyingSkip(points: number): boolean {
  return points === -0.35 || points === -0.15;
}

export function revisitPointsForDay(priorCount: number): number {
  if (priorCount <= 0) return 0.4;
  if (priorCount === 1) return 0.2;
  if (priorCount === 2) return 0.1;
  return 0;
}

export function decay(points: number, ageDays: number, halfLife: number): number {
  return points * 2 ** (-ageDays / halfLife);
}

export function mapFeatureSum(sum: number): number {
  return 0.5 + 0.5 * (sum / (2 + Math.abs(sum)));
}

export function tasteWeights(confidence: number, hasArtists: boolean, hasSignup: boolean) {
  const c = Math.min(1, Math.max(0, confidence));
  const behaviorWeight = 0.75 * c;
  const remainder = 1 - behaviorWeight;
  if (hasArtists && hasSignup) {
    return { behaviorWeight, artistWeight: remainder * 0.6, signupWeight: remainder * 0.4 };
  }
  if (hasArtists) return { behaviorWeight, artistWeight: remainder, signupWeight: 0 };
  if (hasSignup) return { behaviorWeight, artistWeight: 0, signupWeight: remainder };
  return { behaviorWeight, artistWeight: 0, signupWeight: 0 };
}

export function signupScore(track: TasteTrack, favoriteGenres: string[]): number {
  if (!favoriteGenres.length) return 0.5;
  const genres = featureIds(track).genres;
  const chosen = new Set(favoriteGenres.map(normalizeId));
  if (genres.some((genre) => chosen.has(genre))) return 1;
  const near = new Set(favoriteGenres.flatMap((genre) => nearby[genre] ?? nearby[titleCaseGenre(genre)] ?? []).map(normalizeId));
  if (genres.some((genre) => near.has(genre))) return 0.5;
  return 0;
}

function titleCaseGenre(genre: string): string {
  if (genre.toLowerCase() === "r&b") return "R&B";
  return genre;
}

import { references as referenceGenres } from "./references.js";

export function artistReferenceScore(
  candidate: TasteTrack,
  favoriteArtistIDs: string[],
  catalog: TasteTrack[],
): number {
  const references = favoriteArtistIDs.filter((id) => id !== candidate.artistId);
  if (!references.length) return 0.5;
  let best = 0;
  let compared = false;
  for (const artistId of references) {
    const genres = Object.hasOwn(referenceGenres,artistId) ? referenceGenres[artistId] : undefined;
    if (genres) {
      compared = true;
      best = Math.max(best, signupScore(candidate,genres));
      continue;
    }
    const tracks = catalog.filter((track) => track.artistId === artistId);
    if (!tracks.length) continue;
    compared = true;
    best = Math.max(best, similarity(candidate, tracks));
  }
  return compared ? best : 0.5;
}

function similarity(candidate: TasteTrack, referenceTracks: TasteTrack[]): number {
  const candidateFeatures = featureIds(candidate);
  const genreFreq = frequencies(referenceTracks, "genres");
  const tagFreq = frequencies(referenceTracks, "tags");
  const genreSim = cosine(binary(candidateFeatures.genres), genreFreq);
  const tagSim = cosine(binary(candidateFeatures.tags), tagFreq);
  const hasGenres = Object.keys(genreFreq).length > 0 && candidateFeatures.genres.length > 0;
  const hasTags = Object.keys(tagFreq).length > 0 && candidateFeatures.tags.length > 0;
  if (hasGenres && hasTags) return 0.4 * genreSim + 0.6 * tagSim;
  if (hasGenres) return genreSim;
  if (hasTags) return tagSim;
  return 0.5;
}

function frequencies(tracks: TasteTrack[], key: "genres" | "tags"): Record<string, number> {
  const counts: Record<string, number> = {};
  for (const track of tracks) {
    for (const id of featureIds(track)[key]) counts[id] = (counts[id] ?? 0) + 1;
  }
  const total = tracks.length || 1;
  return Object.fromEntries(Object.entries(counts).map(([id, count]) => [id, count / total]));
}

function binary(ids: string[]): Record<string, number> {
  return Object.fromEntries(ids.map((id) => [id, 1]));
}

function cosine(a: Record<string, number>, b: Record<string, number>): number {
  const keys = new Set([...Object.keys(a), ...Object.keys(b)]);
  let dot = 0;
  let na = 0;
  let nb = 0;
  for (const key of keys) {
    const av = a[key] ?? 0;
    const bv = b[key] ?? 0;
    dot += av * bv;
    na += av * av;
    nb += bv * bv;
  }
  if (!na || !nb) return 0;
  return dot / (Math.sqrt(na) * Math.sqrt(nb));
}

export function progressiveSkipPenalty(
  event: TasteEvent,
  history: TasteEvent[],
): { track: number; artist: number; features: Record<string, number> } {
  const points = skipEvidence(event.listenSeconds, event.durationSeconds);
  const result = { track: points, artist: 0, features: {} as Record<string, number> };
  if (!isQualifyingSkip(points)) return result;
  const windowStart = event.at.getTime() - 28 * 24 * 60 * 60 * 1000;
  const qualifying = history.filter((item) => {
    if (item.kind !== "skip" || item.undone) return false;
    if (item.at.getTime() < windowStart || item.at.getTime() > event.at.getTime()) return false;
    return isQualifyingSkip(skipEvidence(item.listenSeconds, item.durationSeconds));
  });
  const artistTracks = new Set(qualifying.filter((item) => item.artistId === event.artistId).map((item) => item.trackId));
  if (artistTracks.size >= 2) result.artist = points;
  const days = new Set(qualifying.map((item) => item.dayKey));
  if (days.size >= 2) {
    const featureArtists = new Map<string, Set<string>>();
    for (const item of qualifying) {
      for (const feature of [...item.genres, ...item.tags]) {
        const set = featureArtists.get(feature) ?? new Set();
        set.add(item.artistId);
        featureArtists.set(feature, set);
      }
    }
    for (const feature of [...event.genres, ...event.tags]) {
      if ((featureArtists.get(feature)?.size ?? 0) >= 3) result.features[feature] = points;
    }
  }
  return result;
}

export function confidenceUnits(events: TasteEvent[], now: Date): number {
  const byDay = new Map<string, number>();
  for (const event of events) {
    if (event.undone) continue;
    let units = 0;
    if (event.kind === "dig") units = 1;
    else if (event.kind === "skip" && isQualifyingSkip(skipEvidence(event.listenSeconds, event.durationSeconds))) units = 0.5;
    if (!units) continue;
    byDay.set(event.dayKey, (byDay.get(event.dayKey) ?? 0) + units);
  }
  let total = 0;
  for (const [day, raw] of byDay) {
    const capped = Math.min(4, raw);
    const ageDays = Math.max(0, (now.getTime() - Date.parse(`${day}T12:00:00Z`)) / 86_400_000);
    total += capped * 0.5 ** (ageDays / 60);
  }
  return total;
}

export function detectShift(events: TasteEvent[], now: Date): boolean {
  const windowStart = now.getTime() - 14 * 86_400_000;
  const recent = events
    .filter((event) => !event.undone && (event.kind === "dig" || event.kind === "skip") && event.at.getTime() >= windowStart)
    .sort((a, b) => b.at.getTime() - a.at.getTime() || a.id.localeCompare(b.id))
    .slice(0, 12);
  const offProfileDigs = recent.filter((event) => event.kind === "dig" && event.category && event.category !== "close");
  const days = new Set(offProfileDigs.map((event) => event.dayKey));
  const artists = new Set(offProfileDigs.map((event) => event.artistId));
  const shared = sharedFeature(offProfileDigs);
  return offProfileDigs.length >= 4 && days.size >= 2 && artists.size >= 2 && Boolean(shared);
}

function sharedFeature(events: TasteEvent[]): string | null {
  const counts = new Map<string, number>();
  for (const event of events) {
    for (const feature of new Set([...event.genres, ...event.tags])) {
      counts.set(feature, (counts.get(feature) ?? 0) + 1);
    }
  }
  return [...counts.entries()].find(([, count]) => count >= 4)?.[0] ?? null;
}

export function explorationMixFromEvents(events: TasteEvent[], previous: ExplorationMixName = "starting"): ExplorationMixName {
  const decided = events
    .filter((event) => !event.undone && (event.kind === "dig" || event.kind === "skip") && event.category)
    .sort((a, b) => a.at.getTime() - b.at.getTime() || a.id.localeCompare(b.id));
  const exploratory = decided.filter((event) => event.category === "adjacent" || event.category === "wildcard");
  if (exploratory.length < 12 || exploratory.length % 12 !== 0) {
    // Caller should pass the persisted mix; this helper is for pure replay in tests.
  }
  const close = decided.filter((event) => event.category === "close").slice(-24);
  const explore = exploratory.slice(-24);
  if (close.length < 12 || explore.length < 12) return previous;
  if (new Set(close.map((event) => event.dayKey)).size < 2 || new Set(explore.map((event) => event.dayKey)).size < 2) {
    return previous;
  }
  const closeRate = close.filter((event) => event.kind === "dig").length / close.length;
  const exploreRate = explore.filter((event) => event.kind === "dig").length / explore.length;
  const exploreDigs = explore.filter((event) => event.kind === "dig").length;
  if (exploreRate + 0.05 >= closeRate && exploreDigs >= 3) {
    if (previous === "cautious") return "starting";
    if (previous === "starting") return "adventurous";
    return previous;
  }
  if (closeRate - exploreRate >= 0.2) {
    if (previous === "adventurous") return "starting";
    if (previous === "starting") return "cautious";
    return previous;
  }
  return previous;
}

export function replayExploration(events: TasteEvent[]): ExplorationMixName {
  let mix: ExplorationMixName = "starting";
  const decided = events
    .filter((event) => !event.undone && (event.kind === "dig" || event.kind === "skip") && event.category)
    .sort((a, b) => a.at.getTime() - b.at.getTime() || a.id.localeCompare(b.id));
  let exploratoryCount = 0;
  for (const event of decided) {
    if (event.category === "adjacent" || event.category === "wildcard") exploratoryCount += 1;
    if (exploratoryCount > 0 && exploratoryCount % 12 === 0) {
      mix = explorationMixFromEvents(decided.filter((item) => item.at.getTime() <= event.at.getTime()), mix);
    }
  }
  return mix;
}

export async function buildTasteProfile(input: {
  userId?: string;
  favoriteGenres: string[];
  favoriteArtistIDs: string[];
  learningEnabled: boolean;
  events: TasteEvent[];
  now: Date;
  history?: HistoryAffinity[];
}): Promise<TasteProfile> {
  const history = input.history ?? (input.userId ? await historySource.load(input.userId) : []);
  const valid = input.events.filter((event) => !event.undone);
  const learning = input.learningEnabled;
  const units = learning ? confidenceUnits(valid, input.now) : 0;
  const confidence = Math.min(1, units / 24);
  const weights = tasteWeights(confidence, input.favoriteArtistIDs.length > 0, input.favoriteGenres.length > 0);
  const shifted = learning && confidence > 0 ? detectShift(valid, input.now) : false;
  const recentShare = shifted ? 0.65 : 0.3;
  const longShare = shifted ? 0.35 : 0.7;
  const shortFeatures: Record<string, number> = {};
  const longFeatures: Record<string, number> = {};
  if (learning && confidence > 0) {
    addBehavioralFeatures(valid, input.now, shortFeatures, longFeatures);
  }
  return {
    favoriteGenres: input.favoriteGenres,
    favoriteArtistIDs: input.favoriteArtistIDs,
    learningEnabled: learning,
    confidence,
    ...weights,
    recentShare,
    longShare,
    shifted,
    exploration: learning ? replayExploration(valid) : "starting",
    shortFeatures,
    longFeatures,
    history,
  };
}

function addBehavioralFeatures(
  events: TasteEvent[],
  now: Date,
  shortFeatures: Record<string, number>,
  longFeatures: Record<string, number>,
) {
  const revisitCounts = new Map<string, number>();
  for (const event of events) {
    const ageDays = Math.max(0, (now.getTime() - event.at.getTime()) / 86_400_000);
    let points = 0;
    if (event.kind === "dig") points = 1;
    else if (event.kind === "follow") points = 1.5;
    else if (event.kind === "revisit") {
      const key = `${event.trackId}|${event.dayKey}`;
      const prior = revisitCounts.get(key) ?? 0;
      points = revisitPointsForDay(prior);
      revisitCounts.set(key, prior + 1);
    } else if (event.kind === "skip") {
      const penalty = progressiveSkipPenalty(event, events);
      applyPoints(shortFeatures, longFeatures, event, penalty.track, ageDays);
      if (penalty.artist) {
        add(shortFeatures, `artist:${event.artistId}`, decay(penalty.artist, ageDays, 7));
        add(longFeatures, `artist:${event.artistId}`, decay(penalty.artist, ageDays, 60));
      }
      for (const [feature, value] of Object.entries(penalty.features)) {
        add(shortFeatures, featureKey(feature, event), decay(value, ageDays, 7));
        add(longFeatures, featureKey(feature, event), decay(value, ageDays, 60));
      }
      continue;
    }
    if (!points) continue;
    applyPoints(shortFeatures, longFeatures, event, points, ageDays);
  }
}

function applyPoints(
  shortFeatures: Record<string, number>,
  longFeatures: Record<string, number>,
  event: TasteEvent,
  points: number,
  ageDays: number,
) {
  const keys = [
    event.trackId ? `track:${event.trackId}` : null,
    `artist:${event.artistId}`,
    ...event.genres.map((genre) => `genre:${genre}`),
    ...event.tags.map((tag) => `tag:${tag}`),
  ].filter(Boolean) as string[];
  for (const key of keys) {
    add(shortFeatures, key, decay(points, ageDays, 7));
    add(longFeatures, key, decay(points, ageDays, 60));
  }
}

function featureKey(feature: string, event: TasteEvent): string {
  return event.genres.includes(feature) ? `genre:${feature}` : `tag:${feature}`;
}

function add(map: Record<string, number>, key: string, value: number) {
  map[key] = (map[key] ?? 0) + value;
}

export function behaviorScore(track: TasteTrack, profile: TasteProfile): number {
  if (!profile.learningEnabled || profile.confidence <= 0) return 0.5;
  const short = horizonScore(track, profile.shortFeatures);
  const long = horizonScore(track, profile.longFeatures);
  return profile.recentShare * short + profile.longShare * long;
}

function horizonScore(track: TasteTrack, features: Record<string, number>): number {
  const ids = featureIds(track);
  const trackScore = scoreKey(features, `track:${track.id}`);
  const artistScore = scoreKey(features, `artist:${track.artistId}`);
  const genreScore = mean(ids.genres.map((genre) => scoreKey(features, `genre:${genre}`)));
  const tagScore = mean(ids.tags.map((tag) => scoreKey(features, `tag:${tag}`)));
  const parts = [
    { weight: 0.1, value: trackScore, present: true },
    { weight: 0.15, value: artistScore, present: true },
    { weight: 0.25, value: genreScore, present: ids.genres.length > 0 },
    { weight: 0.5, value: tagScore, present: ids.tags.length > 0 },
  ];
  const present = parts.filter((part) => part.present);
  const total = present.reduce((sum, part) => sum + part.weight, 0) || 1;
  return present.reduce((sum, part) => sum + (part.weight / total) * part.value, 0);
}

function scoreKey(features: Record<string, number>, key: string): number {
  if (!(key in features)) return 0.5;
  return mapFeatureSum(features[key] ?? 0);
}

function mean(values: number[]): number {
  if (!values.length) return 0.5;
  return values.reduce((sum, value) => sum + value, 0) / values.length;
}

export function tasteScore(track: TasteTrack, profile: TasteProfile, catalog: TasteTrack[]): number {
  const B = behaviorScore(track, profile);
  const A = artistReferenceScore(track, profile.favoriteArtistIDs, catalog);
  const G = signupScore(track, profile.favoriteGenres);
  const total = profile.behaviorWeight + profile.artistWeight + profile.signupWeight;
  if (total <= 0) return 0.5;
  return profile.behaviorWeight * B + profile.artistWeight * A + profile.signupWeight * G;
}

export function categoryForScore(score: number, hasEvidence: boolean): MatchCategory | null {
  if (!hasEvidence) return null;
  if (score >= 0.65) return "close";
  if (score >= 0.4) return "adjacent";
  return "wildcard";
}

function unique(values: string[]): string[] {
  return [...new Set(values)];
}
