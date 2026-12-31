import assert from "node:assert/strict";
import { test } from "node:test";
import { EmptyHistorySource } from "../src/historySource.js";
import { drawPersonalized } from "../src/ranking.js";
import {
  artistReferenceScore,
  buildTasteProfile,
  confidenceUnits,
  detectShift,
  replayExploration,
  skipEvidence,
  tasteScore,
  tasteWeights,
  type TasteEvent,
  type TasteTrack,
} from "../src/taste.js";

const catalog: TasteTrack[] = [
  { id: "a1", artistId: "A", primaryGenre: "rap", secondaryGenre: null, descriptors: ["melodic", "night"] },
  { id: "b1", artistId: "B", primaryGenre: "rap", secondaryGenre: null, descriptors: ["melodic", "night"] },
  { id: "c1", artistId: "C", primaryGenre: "EDM", secondaryGenre: null, descriptors: ["club"] },
];

function event(partial: Partial<TasteEvent> & Pick<TasteEvent, "id" | "kind" | "artistId" | "at" | "dayKey">): TasteEvent {
  return {
    genres: ["rap"],
    tags: ["melodic"],
    ...partial,
  };
}

test("confidence weights behavior at 12.5, 37.5 and 75 percent", () => {
  const halfwayStart = tasteWeights(4 / 24, true, true);
  assert.equal(halfwayStart.behaviorWeight, 0.125);
  assert.equal(halfwayStart.artistWeight, 0.525);
  assert.ok(Math.abs(halfwayStart.signupWeight - 0.35) < 1e-12);
  assert.equal(tasteWeights(12 / 24, true, true).behaviorWeight, 0.375);
  assert.equal(tasteWeights(1, true, true).behaviorWeight, 0.75);
  assert.equal(tasteWeights(1, true, true).artistWeight, 0.15);
  assert.equal(tasteWeights(1, true, true).signupWeight, 0.1);
});

test("selected artists are references with zero self-credit", () => {
  const similar = artistReferenceScore(catalog[1], ["A"], catalog);
  const unrelated = artistReferenceScore(catalog[2], ["A"], catalog);
  const self = artistReferenceScore(catalog[0], ["A"], catalog);
  assert.ok(similar > unrelated);
  assert.equal(self, 0.5);
});

test("skip evidence follows progressive thresholds", () => {
  assert.equal(skipEvidence(1, 30), -0.05);
  assert.equal(skipEvidence(2, 30), -0.35);
  assert.equal(skipEvidence(15, 30), -0.15);
  assert.equal(skipEvidence(27, 30), -0.05);
  assert.equal(skipEvidence(null, 30), -0.05);
});

test("confidence ignores revisits and follows", () => {
  const now = new Date("2026-12-31T12:00:00Z");
  const events: TasteEvent[] = [
    event({ id: "1", kind: "dig", artistId: "A", trackId: "a1", at: now, dayKey: "2026-12-31" }),
    event({ id: "2", kind: "follow", artistId: "A", at: now, dayKey: "2026-12-31" }),
    event({ id: "3", kind: "revisit", artistId: "A", trackId: "a1", at: now, dayKey: "2026-12-31" }),
  ];
  assert.equal(confidenceUnits(events, now), 1);
});

test("sustained off-profile digs shift the recent blend", () => {
  const now = new Date("2026-12-31T12:00:00Z");
  const shift: TasteEvent[] = [
    event({ id: "1", kind: "dig", artistId: "B", at: new Date("2026-12-30T12:00:00Z"), dayKey: "2026-12-30", category: "wildcard", tags: ["club"] }),
    event({ id: "2", kind: "dig", artistId: "C", at: new Date("2026-12-30T13:00:00Z"), dayKey: "2026-12-30", category: "adjacent", tags: ["club"] }),
    event({ id: "3", kind: "dig", artistId: "B", at: new Date("2026-12-31T12:00:00Z"), dayKey: "2026-12-31", category: "wildcard", tags: ["club"] }),
    event({ id: "4", kind: "dig", artistId: "C", at: new Date("2026-12-31T13:00:00Z"), dayKey: "2026-12-31", category: "adjacent", tags: ["club"] }),
  ];
  assert.equal(detectShift(shift, now), true);
  const detour = [shift[0]];
  assert.equal(detectShift(detour, now), false);
});

test("exploration steps toward cautious after weak exploratory digs", () => {
  const events: TasteEvent[] = [];
  for (let i = 0; i < 12; i += 1) {
    events.push(event({
      id: `c${i}`,
      kind: i < 6 ? "dig" : "skip",
      artistId: `close-${i}`,
      at: new Date(`2026-12-${String(20 + (i % 3)).padStart(2, "0")}T12:00:00Z`),
      dayKey: `2026-12-${String(20 + (i % 3)).padStart(2, "0")}`,
      category: "close",
      listenSeconds: 10,
      durationSeconds: 30,
    }));
  }
  for (let i = 0; i < 12; i += 1) {
    events.push(event({
      id: `e${i}`,
      kind: i < 2 ? "dig" : "skip",
      artistId: `exp-${i}`,
      at: new Date(`2026-12-${String(23 + (i % 3)).padStart(2, "0")}T12:00:00Z`),
      dayKey: `2026-12-${String(23 + (i % 3)).padStart(2, "0")}`,
      category: "adjacent",
      listenSeconds: 10,
      durationSeconds: 30,
    }));
  }
  assert.equal(replayExploration(events), "cautious");
  assert.equal(replayExploration(events), "cautious");
});

test("empty history provider returns no evidence", async () => {
  const source = new EmptyHistorySource();
  assert.deepEqual(await source.load("anyone"), []);
});

test("same seed draws the same personalized order", async () => {
  const profile = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: ["A"],
    learningEnabled: true,
    events: [],
    now: new Date("2026-12-31T12:00:00Z"),
    history: [],
  });
  const artists = [
    { id: "A", weeklyListeners: 10 },
    { id: "B", weeklyListeners: 20 },
    { id: "C", weeklyListeners: 30 },
    { id: "D", weeklyListeners: 40 },
  ];
  const tracks = [
    ...catalog,
    { id: "d1", artistId: "D", primaryGenre: "R&B", secondaryGenre: null, descriptors: ["soul"], status: "approved" },
  ].map((track) => ({ ...track, status: "approved" }));
  const input = {
    artists,
    tracks,
    blocked: new Set<string>(),
    heard: {},
    excludedTrackIDs: new Set<string>(),
    excludedArtistIDs: new Set<string>(),
    count: 3,
    now: new Date("2026-12-31T12:00:00Z"),
    seed: "fixed-seed",
    profile,
    catalogForSimilarity: tracks,
  };
  const first = drawPersonalized(input).map((pick) => pick.id);
  const second = drawPersonalized(input).map((pick) => pick.id);
  assert.deepEqual(first, second);
  assert.equal(new Set(drawPersonalized(input).map((pick) => pick.artistId)).size, first.length);
});

test("behavior still changes scores after 24 confidence units", async () => {
  const now = new Date("2026-12-31T12:00:00Z");
  const events: TasteEvent[] = [];
  for (let i = 0; i < 24; i += 1) {
    const dayOffset = Math.floor(i / 4);
    const at = new Date(now.getTime() - dayOffset * 86_400_000);
    events.push(event({
      id: `d${i}`,
      kind: "dig",
      artistId: "A",
      trackId: "a1",
      at,
      dayKey: at.toISOString().slice(0, 10),
    }));
  }
  const before = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: ["A"],
    learningEnabled: true,
    events,
    now,
    history: [],
  });
  events.push(event({
    id: "later",
    kind: "dig",
    artistId: "C",
    trackId: "c1",
    genres: ["edm"],
    tags: ["club"],
    at: now,
    dayKey: "2026-12-31",
  }));
  const after = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: ["A"],
    learningEnabled: true,
    events,
    now,
    history: [],
  });
  assert.ok(before.confidence > 0.9);
  assert.ok(after.confidence > 0.9);
  assert.notEqual(tasteScore(catalog[2], before, catalog), tasteScore(catalog[2], after, catalog));
});

test("follows and revisits change feature scores after confidence exists", async () => {
  const now = new Date("2026-12-31T12:00:00Z");
  const dig = event({ id: "1", kind: "dig", artistId: "A", trackId: "a1", at: now, dayKey: "2026-12-31" });
  const withFollow = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: [],
    learningEnabled: true,
    events: [dig, event({ id: "2", kind: "follow", artistId: "C", genres: ["edm"], tags: ["club"], at: now, dayKey: "2026-12-31" })],
    now,
    history: [],
  });
  const withoutFollow = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: [],
    learningEnabled: true,
    events: [dig],
    now,
    history: [],
  });
  assert.ok(tasteScore(catalog[2], withFollow, catalog) > tasteScore(catalog[2], withoutFollow, catalog));
  const revisits = [dig];
  for (let i = 0; i < 4; i += 1) {
    revisits.push(event({ id: `r${i}`, kind: "revisit", artistId: "A", trackId: "a1", at: now, dayKey: "2026-12-31" }));
  }
  const revisited = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: [],
    learningEnabled: true,
    events: revisits,
    now,
    history: [],
  });
  assert.ok((revisited.longFeatures["track:a1"] ?? 0) > (withoutFollow.longFeatures["track:a1"] ?? 0));
  assert.ok(Math.abs((revisited.longFeatures["track:a1"] ?? 0) - 1.7) < 1e-9);
});

test("learning off ignores behavioral evidence", async () => {
  const now = new Date("2026-12-31T12:00:00Z");
  const profile = await buildTasteProfile({
    favoriteGenres: ["rap"],
    favoriteArtistIDs: ["A"],
    learningEnabled: false,
    events: [event({ id: "1", kind: "dig", artistId: "C", trackId: "c1", genres: ["edm"], tags: ["club"], at: now, dayKey: "2026-12-31" })],
    now,
    history: [],
  });
  assert.equal(profile.confidence, 0);
  assert.equal(profile.behaviorWeight, 0);
});

test("curated artists contribute a genre signal without playable tracks", async () => {
  const {artistReferenceScore}=await import("../src/taste.js");
  const track={id:"independent",artistId:"new",primaryGenre:"Trap",secondaryGenre:null,descriptors:[]};
  assert.ok(artistReferenceScore(track,["ref-don-toliver"],[])>artistReferenceScore(track,["ref-clairo"],[]));
});
