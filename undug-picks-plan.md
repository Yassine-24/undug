# Undug personalized picks

Give each listener a fresh mix of music that reflects what they chose at signup and what they discover in Undug.

**Approved for implementation handoff.** Planning is complete. Implementation and deployment require a separate request.

## Handoff to the implementing model

This standalone plan covers the Undug Swift app, TypeScript server and PostgreSQL database. All paths are relative to the Undug repository. Read the current files before editing and preserve unrelated work. The listener decisions are settled. Treat engineering details, timing thresholds and score tuning as proposed pilot defaults. No implementation or deployment is part of this document.

**Decisions to preserve.** Keep each issued crate stable. Draw new batches using current taste, with one artist per day. Use selected artists as musical references only. Give behavior up to 75% at 24 confidence points, with 15% for artist similarity and 10% for signup preferences when both exist. Keep learning after that point. Adapt exploration separately. Apply progressive skip penalties and count follows and intentional revisits. Leave external listening history disconnected.

## In scope

- Define how to draw picks at random while giving stronger matches better odds.
- Set starting weights for onboarding preferences, selected artists, digs, skips, follows and revisits. Show how their influence changes as evidence builds.
- Explain how a listener’s actions change future picks, including cases where behavior conflicts with their original choices.
- Specify a stub for optional Spotify and Apple Music history. Picks must work with no connected account.

## Adaptive taste profile

Once enough feedback accumulates, give behavior 75% of the taste score, selected artists 15% and signup preferences 10%. Let behavior gain influence gradually. Fade older evidence and limit the effect of a single session.

Proposed starting point when both explicit inputs exist and learning is enabled. Let confidence c rise from 0 to 1 as reliable feedback accumulates. Set behavior to 75% × c and split the remainder 60% to artists and 40% to signup preferences.

| Confidence | Behavior | Artists | Signup preferences |
|---|---:|---:|---:|
| New listener | 0% | 60% | 40% |
| Halfway | 37.5% | 37.5% | 25% |
| Established | 75% | 15% | 10% |

## Selected artists as taste references

Use 100% of the selected artist component for musical similarity. Give zero points for matching an artist ID. Selection alone does not block that artist. Score their music against other references and independent taste signals. Never compare a candidate to its own artist profile.

For example, if the listener selects only artist A, a track by B can earn the full similarity score for matching A’s sound. A track by A gets no evidence from that reference. Keep this component separate from a later follow or dig.

## Adaptive exploration

Start with five close matches, two adjacent sounds and one wildcard per eight picks. Adapt future crates to each listener’s response to unfamiliar sounds. Keep artist exposure independent of musical distance.

| Proposed mix | Close | Adjacent | Wildcard |
|---|---:|---:|---:|
| Cautious | 6 | 2 | 0 |
| Starting mix | 5 | 2 | 1 |
| Adventurous | 4 | 2 | 2 |

Record each pick’s category when served so later taste changes cannot rewrite the evidence. Compare recent dig rates on exploratory picks with the listener’s own close matches. As a pilot rule, require at least 12 decisions in each group across several days. Move one step per review if the exploratory rate is within 5 percentage points of the close rate or better and includes at least three digs. Step down if it trails by 20 points or more. Otherwise hold. Review after each 12 new exploration decisions. Keep adjacent picks even in cautious mode so discovery can recover.

## Progressive negative feedback

One skip affects only the track. Two distinct skipped tracks by the same artist can lower artist affinity. Skips across three distinct artists sharing a characteristic can lower affinity for that characteristic. Later digs offset penalties. A skip never blocks an artist.

### Proposed pilot weights

The app sends listening seconds with each decision. Validate active playback and clip duration before using timing. Count one final decision per presentation. Ignore undone actions, playback failures and abandoned clips.

| Action | Evidence points |
|---|---:|
| Dig | +1.00 |
| Active follow | +1.50 |
| Intentional revisit of a dug track | +0.40 initially |
| Automatic save | 0 |
| Unfollow | Remove the active follow contribution |
| Skip before 2 seconds or with unknown timing | −0.05 |
| Skip after at least 2 seconds and before halfway | −0.35 |
| Skip from halfway to under 90% | −0.15 |
| Skip at 90% or later after at least 2 seconds | −0.05 |

Apply the under-two-second rule first. For broader penalties, count only −0.35 and −0.15 skips in the last 28 days. Require at least two listening days for a shared sound. Recompute after undo or expiry. Test these thresholds during the pilot.

### Follows and revisits

Apply both signals inside behavior only. A follow adds one contribution to the artist and to their genres and tags in proportion to their approved catalog feature frequencies. Decay it from the follow date. Unfollowing removes it without adding a penalty. Following again replaces the old signal. Signup selections never create follows.

A revisit supports the same features as a dig. Proposed limit per track and local day is +0.40, +0.20, +0.10, then zero. Count distinct listener-initiated returns to a saved track. Ignore automatic loops, resumes and duplicate requests. A dig, its automatic save and two later intentional returns on the same day contribute 1.60 points before decay.

The server in server/src/index.ts stores only the latest revisit on saved_records. Record future revisit timestamps with unique playback IDs and enforce uniqueness per listener. Do not infer repeat counts from old timestamps. Keep follows unique by listener and artist. Refresh the profile after each confirmed change. With learning off, omit both signals from ranking.

Keep the 24-point confidence calculation and exploration decisions tied to digs and skips. Repeated plays cannot accelerate the confidence schedule. At zero confidence, follows and revisits have no ranking effect until the first qualifying decision.

## Rolling confidence and taste

Count each dig as one unit of confidence and each qualifying skip as half a unit once it contributes to a broader preference. Other skips add no confidence. Count each decision once even when several features match. Cap each day at four units and halve each day’s contribution every 60 days. Let c equal the smaller of 1 and total remaining units divided by 24.

For example, four digs on day one give behavior 12.5% of the next taste score. Twelve effective units give it 37.5%. At 24 it reaches 75%. Confidence measures how much evidence exists. The signed points above determine which music it favors.

If only one explicit source exists, give it the entire remaining share. If neither exists, use a neutral baseline for that share and sample across genres and artists until there is evidence. With learning off, set c to zero and keep exploration at its initial mix. Preserve blocks and eligibility rules.

**Keep learning after 24 points.** Cap the weight of behavior, never the event history used to estimate taste. Recompute after each confirmed decision or undo and refresh decay before each draw. Repeated departures from past taste should move recommendations toward current interests without requiring a reset.

### Proposed response to changing taste

Compute two behavioral scores from the same eligible evidence. Give recent evidence a 7-day half-life in the short view and a 60-day half-life in the long view. Multiply each event’s points by 2 raised to the power of negative age in days divided by the relevant half-life. Blend the resulting scores within the behavioral share. Never add confidence twice.

| Situation | Recent | Long term |
|---|---:|---:|
| Usual listening | 30% | 70% |
| Sustained change | 65% | 35% |

Use the last 12 valid decisions within 14 days. Enter the faster mix when at least four digs across two days and two artists share a sound that was outside the listener’s close matches when shown. Store the original match category and tags with the impression. Repeated skips of former favorites can reduce their scores under the progressive rules, but cannot reveal which new sound to promote.

Recheck on every update. Stay in the faster mix while at least two of those qualifying digs remain in the window. Otherwise return to the usual mix. Rebuild from valid events on undo. If the listener alternates between several sounds, retain evidence for each and sample across them. Avoid replacing the entire profile with the latest genre.

For example, at full confidence the recent view normally contributes 22.5% of total taste. During a shift it contributes 48.75%. The long view still contributes 26.25%, selected artists 15% and onboarding 10%.

## Current behavior and proposed changes

The server selects by score and then shuffles the order. Draw from eligible tracks with weighted odds before saving the daily crate. Treat underexposed artists and unfamiliar sounds separately. A little-known artist can be a close taste match.

Onboarding offers optional catalog favorites separately from follows. The server rewards exact artist IDs. To find similar artists, build a summary of genres and tags from each favorite’s approved tracks. Let strong similarity qualify a candidate even across genre boundaries.

Align server/src/ranking.ts and undug/Services/RankingEngine.swift with shared test cases. Swift also uses saved tags and revisits. In server/src/crate.ts, exclude undone feedback from learning, since skip totals can survive undo. Count a dig and its automatic save once. Respect the listening preference when using behavioral signals.

## When recommendations change

**Keep today’s crate fixed.** After a dig, skip or undo, update the profile immediately. Preserve the saved IDs and order, including unseen picks. Reloads and other devices read the same crate. Always suppress newly blocked or unavailable music at playback.

**Use fresh evidence for new draws.** Newly requested extras and the next daily crate use the latest confirmed profile. For example, digging pick three leaves picks four through eight alone. Extras requested afterward can favor that sound. Undo reverses the evidence for subsequent draws without reshuffling any saved batch.

The server already persists daily_crates by listener and local day. Swift has extraTrackIDs, but no server extras route was evident in server/src. Plan for a separate extras request with a stable request ID. Wait for pending decisions to sync, then atomically save the new batch and its profile revision. Retries return the saved batch. Exclude artists and tracks already assigned that day. Keep extras progress separate from the daily cursor.

## Proposed weighted draw

These are approved starting values for pilot testing. Use the server as the authority for connected listeners. Swift should render returned IDs in order and use the same scoring fixtures for any local ranking.

### Score one candidate

1. Normalize genre and tag IDs. Score signup match G as 1 for a chosen primary or secondary genre, 0.5 for an adjacent genre and 0 otherwise. Treat missing listener inputs as described above.
2. For each reference artist, calculate the fraction of their approved tracks carrying each genre or tag. Compare the candidate’s binary feature vectors with these frequency vectors using cosine similarity. Weight genres 40% and tags 60%, redistributing missing dimensions. Use the best eligible artist similarity A to preserve distinct interests. With no usable comparison for this candidate, use neutral 0.5.
3. For each behavioral time horizon, sum decayed signed points by feature. Digs support the track, artist, genres and tags. Apply skip penalties only at the levels that pass the progressive rules. Map each feature sum s to 0.5 + 0.5 × s / (2 + |s|). Unseen features score 0.5. Combine track 10%, artist 15%, mean genre 25% and mean tag 50%. Use neutral for missing groups. Blend horizons to get B. Include follows and revisits as defined above. Remove legacy flat bonuses for follows, saves and revisits.
4. With both explicit sources, taste T = 0.75c × B + (1 − 0.75c) × (0.6A + 0.4G). At full confidence, B = 0.8, A = 0.6 and G = 1 yield T = 0.79. This is a ranking score, not a predicted dig probability.

### Draw without replacement

1. Filter to approved, playable, unblocked tracks with valid artists. Keep the existing three-day track cooldown when fresh supply exists. Never relax blocks, approval or same-day exclusions.
2. Start with close matches at T ≥ 0.65, adjacent at 0.40 ≤ T < 0.65 and wildcards below 0.40. With no taste evidence, draw across genres without recording invented match categories. Scale smaller batches proportionally, assigning leftover slots by largest fractional remainder. If a pool runs dry, use the closest available pool and log the actual category. Return a shorter batch if necessary.
3. Aim for two of eight picks from artists in the lowest quartile of weekly listeners within their primary genre. Count them inside the taste mix. Fill these slots first where suitable supply exists. Avoid forcing weak matches to meet exposure goals.
4. Within each pool, assign weight exp((T − 1) / 0.20). Give each artist the weight of their strongest eligible track. Draw an artist in proportion to that weight, then draw one of their tracks by its weight. Remove the artist across all pools. This keeps a large catalog from buying extra chances. A 0.20 score advantage gives about 2.72 times the odds within the same draw.
5. Sort inputs by stable ID before sampling. Seed draws and final ordering by listener, local day, batch ID and ranking version. Persist the winning order, categories, feature snapshots and profile revision with the batch. Do not reroll an existing batch on a profile update.

## Engineering blueprint

### Data flow

The server owns connected ranking and batch identity. The app can show an optimistic gesture while the server verifies it. A profile is a calculation over evidence, so undo can restore the previous result without guessing which scores to subtract.

```text
Swift app                         TypeScript server                  PostgreSQL
Gesture or revisit  ────────────> Validate and deduplicate ────────> Events + revision
Signup or follow    ────────────> Update explicit state ───────────> Profile + follows

Request batch ──────────────────> Find saved batch ─── yes ──────> Return saved order
                                         │ no
                                         ▼
                Catalog + preferences + valid events + empty history source
                                         │
                                         ▼
                     Build taste → score → sample → persist → return
```

### Write path and concurrency

```text
Client                      Server                         Database
  │ decision with ID          │                               │
  ├──────────────────────────>│ lock listener, check ID       │
  │                           ├──────────────────────────────>│
  │                           │ event + cursor + revision     │
  │                           │<────────────────────── commit ┤
  │<──────── acknowledgment ──┤                               │
  │ extras with new ID        │                               │
  ├──────────────────────────>│ read committed evidence       │
  │                           ├────────────── save extras ───>│
  │<──────── saved batch ─────┤                               │
```

Serialize mutations and draws per listener in a transaction using the same lock order, listener first, then batch. Capture one clock value, local day and catalog snapshot per draw. Never wait on the client inside a transaction. A failed transaction leaves no event, cursor advance or request receipt. Rebuild on demand from authoritative rows for the pilot. A revision change invalidates cached state immediately. A later cache must also account for elapsed time, settings, catalog edits and ranking version.

### Proposed migration

Add the next numbered migration under `server/migrations` after checking the latest number. The reviewed checkout ends at `002_account_state.sql`. Extend existing tables additively. Here, IDs for users and batches are UUIDs and track and artist IDs are text.

| Storage | Fields and constraints | Purpose |
|---|---|---|
| profiles | taste_revision bigint default 0, learning start timestamp if needed | Increment on every accepted input change, including corrections |
| daily_crates | nullable ranking_version, taste_revision and draw_seed | Preserve existing unique listener/day and stored track_ids |
| extra_batches | id, user_id, day, timezone, request_id, track_ids, current_index, ranking_version, taste_revision, draw_seed, created_at | Unique listener/request. Index listener/day. Keep the daily row untouched |
| pick_context | user_id, either daily crate_id or extra_batch_id, position, track_id, artist_id, genre IDs, tag IDs, playable seconds, actual category, exposure flag | Exactly one parent. Unique position and track per parent. Snapshot at draw |
| crate_events | nullable extra_batch_id, request_id and link to pick context | Preserve daily crate_id. For new events require exactly one parent. Add a unique active extra decision per extra batch/track where undone is false |
| revisit_events | user_id, playback_id, track_id, local day, occurred_at, feature snapshot | Unique listener/playback. Index listener/track/day and time |
| request_receipts | user_id, request_id, operation, target, payload fingerprint, result reference | Unique listener/request. Detect conflicting retries, including undo |
| follows and saved_records | Reuse follows.created_at and saved_records.last_revisited_at | Keep active follows and existing library behavior. Never count a saved row as another dig |

Use ownership checks on every parent reference. Cascade user deletion through all new records. Exclude withdrawn tracks from draws. Keep private preference data out of public artist analytics. Index active decisions by listener and creation time. Keep migration checks compatible with legacy null crate IDs. Audit all readers of crate_events for whether they need daily-only or both kinds of feedback.

**Existing data.** Retain saved daily orders. For legacy valid daily events use current approved metadata where available and mark reconstructed features. Unknown categories cannot train exploration or shift detection. Never infer actions from aggregate skip_counts. Legacy saves do not establish replay counts. Avoid retroactive use of activity collected while learning was disabled. If consent history is unavailable, start behavioral learning from confirmed enabled use at rollout. Preserve explicit preferences and library contents.

### API contract

Keep authentication and existing JSON field casing. Derive listener identity from the session. New fields on existing routes are additive. Daily responses keep crateId, dateKey, trackIDs, currentIndex, recapSeen, opened and decisions. Return tasteRevision as the revision used for the draw and currentRevision separately for current state.

| Route | Proposed contract |
|---|---|
| GET /crate/today and POST /crate/open | Return the existing daily payload. Generate once on first access using server localDayKey and the listener’s normalized zone |
| POST /crate/dig or /crate/skip | Keep trackId and listenSeconds. New clients add requestId, batchId and expectedIndex. Return authoritative batch state and decisionId |
| POST /crate/undo | New clients send requestId, batchId and decisionId for the latest active decision in that batch. Preserve old daily-only calls |
| POST /crate/extras | New route. Send requestId and count from 1 to 8, default 8. Return batchId, dateKey, trackIDs, currentIndex, decisions and both revisions. An exhausted pool returns an empty list and exhausted true |
| GET /crate/extras | New route. Return the listener’s saved extra batches for today, in creation order, without generating another |
| POST /dug/:trackId/revisit | Add playbackId. Verify a saved track and record once. Older clients without an ID update only the legacy timestamp |
| POST or DELETE /follows/:artistId | Preserve existing behavior. Increment revision only on a real state transition. New clients include requestId to protect against delayed retries |

Example of a new extras call and an abbreviated response with only two eligible artists remaining.

```json
{
  "requestId": "d23185e8-4756-40de-8722-f221382b8c12",
  "count": 3
}
```

```json
{
  "batchId": "c71ee151-3f17-4572-9114-d45b62d71f82",
  "dateKey": "2026-12-31",
  "trackIDs": ["track-a", "track-b"],
  "currentIndex": 0,
  "decisions": [],
  "tasteRevision": 19,
  "currentRevision": 19,
  "exhausted": true
}
```

Check receipts before validating the current cursor. Same ID and payload returns the original operation’s identity and latest authoritative state without applying it again. Reject changed payloads, stale cursors or an invalid undo with 409 and reconcile from the server. Reject invalid input with 400, unauthenticated calls with 401 and inaccessible batches with 404. Reject nonfinite or negative times. Clamp valid seconds to the playable excerpt length. Treat unavailable duration as unknown timing. A local midnight must never redirect a queued action to the next day’s crate. Use its original batch, or return a conflict if it cannot be reconciled.

**Undo and saves.** In one transaction mark the targeted decision undone, rewind its own cursor and restore the prior library state. Record whether this dig created the save. Never remove an earlier independent save. Rebuild the affected evidence, including threshold crossings and exploration state. A retry of the original dig after undo must not resurrect it.

### Reference pseudocode

```text
profileAt(listener, now):
  load explicit choices and settings
  if learning disabled: return explicit-only profile with default exploration
  load valid daily and extras decisions in time order, breaking ties by event ID
  remove undone, failed and duplicate evidence before grouping
  determine qualifying artist and sound skip groups over the last 28 days
  compute daily confidence units, cap at 4, decay, then divide total by 24
  clamp confidence to [0, 1]
  merge active follows and capped intentional returns for feature scores only
  calculate short and long feature sums using event age, never batch age
  replay exploration and shift rules from recorded impression categories
  return preferences, confidence, two feature maps, shift state and exploration mix

draw(listener, day, kind, request, now):
  lock listener and return a matching persisted result if present
  load profileAt(listener, now) and eligible catalog
  exclude all assignments for this listener/day across both batch kinds before cooldown fallback
  score tracks and compute exposure quartiles over distinct artists per genre
  allocate quotas for the requested size capped by available distinct artists
  draw exposure slots within quotas, then fill outstanding quotas
  after each choice remove that artist everywhere and decrement actual quota
  if supply is short, reassign remaining slots once to available pools
  shuffle selected tracks with the remaining seeded random stream
  persist batch, contexts and receipt together, then return saved order
```

Proposed tie rules for reproducibility. Use sorted UTF-8 IDs and one versioned random generator with shared test vectors. Supply a fixed clock and explicit seed in tests. Select the first cumulative weight greater than a uniform draw in [0, total). Break equal quota remainders in close, adjacent, wildcard order. Scale exposure targets to the nearest quarter of the batch, rounding half up. Unknown weekly listener counts do not qualify for reserved slots. When every known count ties, skip the reservation. Never spin on an empty pool.

For exploration reviews, use up to the latest 24 decisions per group over 60 days. Require at least two distinct days and 12 decisions per group. Combine adjacent and wildcard as exploratory. Divide digs by valid digs plus skips. Exclude unclassified impressions. Evaluate at most once per 12 additional exploratory decisions, then advance the review marker. Replaying the same evidence must produce the same state.

### File map and delivery order

| Phase | Work and ownership | Exit check |
|---|---|---|
| 1. Freeze examples | Add shared synthetic listening histories, feature vectors, timestamps and expected scores under a fixture directory. Review server/src/ranking.ts and undug/Services/RankingEngine.swift | Current and intended behavior differ in documented cases. No production data needed |
| 2. Capture reliable evidence | Add migration, update server/src/crate.ts and server/src/index.ts for event identity, undo, snapshots and revisit writes | Apply to empty and legacy test databases. Retry, race and undo tests pass with old daily payloads |
| 3. Build the profile | Proposed server/src/taste.ts for evidence, confidence and shifts. Proposed server/src/historySource.ts for the empty source | Rebuilding from the same events gives identical scores. Turning learning off removes behavioral influence |
| 4. Replace selection | server/src/ranking.ts owns filtering, scoring, quotas and sampling. server/src/crate.ts owns snapshot reads and persistence. Reuse server/src/day.ts | Fixed-seed fixtures and distribution checks pass. No daily order changes on reload |
| 5. Connect extras and iOS | Add routes in server/src/index.ts, payloads in undug/Services/APIClient.swift and undug/Models/Models.swift, and queue handling in undug/App/AppModel.swift | A queued decision reaches the server before extras. Another device sees the same daily crate and extra orders |
| 6. Validate and release | Extend server/test/crate.test.ts, add ranking unit tests and update UndugTests/RankingEngineTests.swift. Review onboarding copy in undug/Features/Onboarding/OnboardingFlow.swift | Pass the checks below before enabling for pilot listeners |

**Swift details.** Capture active playback seconds and the outgoing track before advancing playback. Persist pending operations per signed-in account with stable IDs, including undo. Serialize them in order. While offline, retain issued picks and hold new connected draws until sync. Never replay a queue against another account. Keep the seven-day analytics check in markSavedRevisitIfNeeded separate from ranking. Send one revisit per intentional playback start even after seven days. Remove recordSkipIfNeeded as a ranking input. Keep local demo ranking aligned through shared examples without replacing server orders.

**Provider boundary.** Define a read-only history source returning a list of provider name, normalized artist or sound ID, affinity, confidence and observed time. Inject the empty source into profile construction. Test that it returns an empty list and makes no network calls. Do not add tokens, provider SDKs, permission screens, accounts or background imports.

## Review and verification

- Replay identical inputs with a fixed seed. Vary seeds to verify selection changes and higher scores win more often. Check artist uniqueness, rare supply, missing tags and empty catalogs.
- Replay dig, retry, skip, undo, follow, unfollow and repeated revisit sequences. Confirm four same-day returns add only 0.70 before decay. Compare with a clean rebuild. Verify no duplicate evidence or stale penalties, including across devices.
- Test a one-day detour, sustained shift, alternating tastes and inactivity. Check both sides of the 24-point cap and verify learning continues after saturation.
- Compare dig rates by actual category, distinct artists discovered, repeat rates and exposure share against the current ranking. Track missing metadata and fallback frequency before tuning. The proposed coefficients have not been validated on listeners.

### Acceptance scenarios

| Fixture | Expected result |
|---|---|
| No signup data, no events | Diverse eligible picks, neutral scoring and no fabricated category evidence |
| Artist A selected, B shares tags, C unrelated | B outranks C with all else equal. A gains no identity bonus |
| 4, 12 and 24 effective confidence units | Behavior weighs 12.5%, 37.5% and 75%. Further feedback still changes feature scores |
| 30-second clip skipped at 1, 2, 15 and 27 seconds | Evidence is −0.05, −0.35, −0.15 and −0.05 respectively |
| Two qualifying skips of different tracks by A, then undo the second | A loses its artist penalty. The first track retains its own penalty |
| Three qualifying skips across different artists sharing a tag over two days | Only shared features meeting the threshold receive broader penalties |
| Four off-profile digs sharing a tag across two artists on two days in the last 12 | Recent share moves to 65% of behavior. One isolated detour leaves it at 30% |
| 12 close decisions with six digs and 12 exploratory decisions with two digs across several days | Exploration moves one step toward cautious. Reload does not trigger another move |
| Two equal-size eligible artists with a 0.20 score gap in one unrestricted slot | Across 10,000 independent seeds the stronger artist should win about 73% of draws. Investigate deviations over two percentage points |
| Two simultaneous requests for the same day or extras request ID | Exactly one persisted order. Distinct extra requests never reuse assigned artists |
| New block or rights withdrawal after issue | The item cannot play. Skip the unavailable slot without generating negative feedback or reranking other slots |
| Learning disabled or history provider absent | Disabled learning ignores all behavioral evidence. The empty provider alone leaves native ranking unchanged |

### Release checks and rollback

Run `npm run build` and `npm test` from `server` with a disposable test database. Run the UndugTests target on an available iOS simulator. Exercise signup, first crate, undo during sync, revisit, follow, extras, relaunch and day rollover with two clients. Include an interrupted transaction and stale request retry.

Version the new ranking behind a server flag. First compare both rankers privately on the same eligible snapshots without persisting alternate picks or counting extra impressions. Then enable a small pilot. Review dig rate per decided pick alongside completion, artist coverage, repeat exposure and fallback rates by crate size. Compare similar listener cohorts and show sample sizes. Do not infer listener preference from simulated draws.

Pause rollout on duplicate batches, blocked playback, lost undo, cross-account leakage or unexpected profile changes while learning is off. Route future draws back to the previous ranker only if it respects the same privacy and eligibility settings. Otherwise use an explicit-only fallback. Retain existing orders and additive schema. Disable new extras requests separately while preserving access to issued batches.

## Deferred

Leave provider connections, permissions and listening history imports for a later release. This handoff covers planning only.

Proposed stub for Spotify and Apple Music. Reserve a provider-neutral source returning optional artist and sound affinities with source, confidence and observation date. For this release it always returns no evidence, contributes zero weight and makes no requests. An absent source must produce identical picks under the same seed. Keep future imported evidence separate from Undug decisions so disconnecting can remove it without changing native history.
