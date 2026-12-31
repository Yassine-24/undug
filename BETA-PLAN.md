# undug beta launch plan

**Hold invitations until the core flow passes on a signed TestFlight build.** A listener should be able to verify an email, choose familiar sounds, hear cleared independent artists, and return to a complete daily list. The beta can launch with manual taste selection. Each external connection ships separately after clearance and a real account test.

This is a source audit and implementation plan at `d6b56ef`. It covers the Swift app, Node API, migrations, media, admin, tests, deployment files, legal copy, brand assets, [picks plan](undug-picks-plan.md) and the personal.os note `05 - Projects/undug/undug.md`. Live infrastructure, actual catalog counts, provider credentials and device behavior remain unverified. No tests or deployments were run during planning.

## In scope and release order

| Order | What is missing | Evidence required to close it |
|---|---|---|
| 0 | Confirm pilot boundaries, real supply and safe staging | Document eligible inventory, restore a backup, confirm credential rotation |
| 1 | Verified signup, recovery and artist access | Real inbox and database checks prove zero accounts before verification |
| 2 | Stable Today and one limited bonus round | Two devices recover the same ordered list under failures |
| 3 | Broader taste choices and onboarding | A new listener finds familiar names and changes the first draw |
| 4 | Crop, storage cleanup and You | Reinstall restores images, replacement removes obsolete bytes |
| 5 | Persistent player | All playback surfaces agree during pause, resume and navigation |
| 6 | Moderation, withdrawal and distribution rehearsal | A signed build passes the full artist and listener journey |
| Separate | Apple Music and Spotify | Each service passes its own permission and live data checks |

Start artist recruitment and policy review immediately. Keep existing server ranking, square sleeves, swipe gestures, opening animation, Glass colors and DUG feedback. The current request supersedes the older disconnected-history direction only where provider rules allow it.

## 0. Establish the pilot and protect existing data

- **The first beta is 18+ for everyone, including listeners and artists.** Retain the current minimum and target 25–50 invited listeners plus invited verified artists in cleared territories. Have qualified reviewers assess rights, consent, privacy, takedowns, retention and territory coverage before invitations.
- The note flags a previously shared database credential. Verify rotation or replace it, update dependent services, invalidate the old credential and confirm connectivity. Keep secrets out of logs and handoffs. Inspect actual Render capacity, storage limits, cold starts and backup retention. The free database declaration in [render.yaml](render.yaml) cannot establish live settings. Choose always-on capacity if measured cold starts disrupt playback.
- Use separate staging credentials and disposable Postgres for tests. Rehearse migration, restore and rollback with representative media. Confirm admin access and health after restore. Record baseline API latency, media bytes and failed plays.
- Count approved, playable, territory-eligible tracks by taste group and distinct artist. Simulate seven consecutive days with blocks, withdrawals and maximum extras. Proposed pilot budget is five base picks plus up to two extras. Seven days need 35 distinct eligible clips per group before extras, up to 49 with all bonuses, with enough distinct artists per day. Overlap between groups is allowed. Reduce extras first when supply is tight.
- [remove-demo.ts](server/src/remove-demo.ts) needs a dry-run inventory, reference cleanup and a recoverable backup before removal. Check saved lists, crate arrays, bonus batches and media. Keep mock content in debug fixtures only. Confirm a release network failure cannot substitute demo music. Mainstream names are taste references only.

## 1. Verify email before account creation

**Current gap.** [index.ts](server/src/index.ts) creates users at signup and lacks production reset delivery. TailTyme’s backend/app/routes/auth.py registers an unverified user before issuing a code. Reuse its delivery and verification UX ideas while changing the order.

1. In AuthFlow and APIClient collect email, check eligibility and request a signup challenge. Show the masked destination, code AutoFill, paste, edit email, resend countdown and accessible error messages. Preserve input on delivery failure.
2. Add a migration for short-lived challenges keyed by normalized email and purpose. Store a protected code digest, expiry, attempt count and consumed time. Suggested defaults are six digits, ten minutes, five attempts and 60 seconds between sends. Apply shared per-email and IP limits, neutral responses and expiry cleanup. Resend invalidates the old code. Never log codes.
3. Verification returns a short-lived single-use signup proof bound to email. No user, profile, artist, session or media exists yet. Collect password, handle, confirmation that the applicant is at least 18, current terms version and role. Validate invitations and artist approval server-side. Lock and consume the proof in the same transaction as account and profile creation. Issue a session only after commit. A handle conflict must allow retry without losing valid proof.
4. Retain password login and Keychain storage. Connect a transactional email sender, verify its domain and exercise bounce, timeout and retry paths. Use a separate recovery challenge, revoke old sessions after reset and clear account-local caches on logout. Require existing unverified users to prove ownership on their next login without duplicating profiles. Disable legacy signup bypasses at cutover and provide an update message for old builds.

**Pass** — For both roles, verify the app and API reject missing or declined 18+ confirmation even with valid email proof. Query staging after request, resend, wrong code, expiry and abandonment. There must be zero new accounts. Race two valid completions and confirm one account. Test real delivery to two mailbox providers, app restart, login, reset, deletion and invitation reuse.

## 2. Fix Today before changing its appearance

**Likely causes to reproduce.** [TodayView](undug/Features/Today/TodayView.swift#L42) treats a missing current track like empty supply. [AppModel](undug/App/AppModel.swift#L155) resolves IDs against a separately loaded catalog. Its [reconciliation](undug/App/AppModel.swift#L1834) can discard bonus decisions while leaving bonus mode active. Failed queued decisions can also delay extras indefinitely. These findings explain plausible failure paths. Capture a failing test before calling the bug fixed.

| Situation | Listener sees |
|---|---|
| First open, catalog still loading | Loading state, then the first eligible card |
| Reopen or refresh during listening | Same order, decisions and next undecided card |
| Base complete | Full base list with one Keep Digging action if eligible |
| Bonus started | Resume the unfinished bonus, including after a restart |
| Bonus complete | One ordered list, with “Dug deeper” only beside bonus tracks |
| Offline or request failed | Last valid list for this account and day, sync status and retry |
| Server confirms zero eligible tracks | A clear shortage message and next refresh time |

- Make [crate.ts](server/src/crate.ts) return one authoritative snapshot containing account/day, revision, ordered base and bonus IDs, origin, decisions, completion, availability and bonus eligibility. Include playable metadata or hydrate missing IDs before switching views. Refresh signed URLs separately. Derive progress from decisions. A missing cursor after completion opens the list.
- In AppModel and LocalStore cache snapshots by account and server day. Merge pending decisions by stable event ID, ignore stale responses, retry with backoff and bound the sync wait. Show a retry action if progress cannot sync. Never overwrite good data with a partial response. Use [day.ts](server/src/day.ts) consistently across foreground, midnight, DST and travel. Pin the pilot timezone per account to prevent repeated resets. Label stale offline days explicitly.
- Currently [extras](server/src/crate.ts#L397) deduplicate by request ID and the app can request eight with a fresh UUID. Require base completion on the server. Serialize issuance per user/day and enforce a unique daily grant in Postgres. Replay the original batch on retries or competing requests. Preserve historical multiple batches in existing recaps, with no new grant that day. Do not spend the grant on failed or empty draws.
- Apply the server cap even to older clients. Exclude today's artists and recent clips, reserve tomorrow’s eligible base first, then draw up to two from the remainder. Simulate the remaining week before widening supply. Keep [ranking.ts](server/src/ranking.ts) and picks logic shared. The current daily count reaches eight. Make pilot counts configurable.
- On block, withdrawal, moderation removal or account deletion, invalidate affected metadata, media and playback across base, extra_batches, history, Dug and caches. Preserve surviving order. Never revive removed tracks from offline state after sync.

**Pass** — Exercise slow catalog, missing ID, failed decision upload, stale refresh, double tap, competing devices, force quit mid-bonus, all tracks removed, midnight and account switch. Assert no duplicate grant, repeated artist, blank completion or endless spinner. Log counts, revision and failure reason without listener names.

## 3. Make the first crate feel personal

[OnboardingFlow](undug/Features/Onboarding/OnboardingFlow.swift#L79) shows the first 12 catalog artists. [Models](undug/Models/Models.swift) defines four genres. [taste.ts](server/src/taste.ts#L127) needs matching tracks to infer an artist’s sound. Adding names to the screen alone would leave many selections ineffective.

**Proposed starter directory** — Use independently curated IDs, aliases, multiple genre tags and sound descriptors. These are examples for the picker, with no implied affiliation, audio rights or artist accounts. Start with recognizable names and expand toward at least 12 useful matches per enabled genre.

| Genre | Example choices |
|---|---|
| Rap | Drake, Kendrick Lamar, J. Cole, Future, Cardi B |
| R&B | SZA, Brent Faiyaz, Summer Walker, The Weeknd, Giveon |
| Alternative hip-hop | Tyler, the Creator · Denzel Curry · JID · Doechii · Vince Staples |
| EDM | Calvin Harris, Zedd, Martin Garrix, Skrillex, Fred again.. |
| Trap and melodic rap | Don Toliver, Travis Scott, Gunna, Lil Uzi Vert, Young Thug |
| Pop | Ariana Grande, Billie Eilish, Sabrina Carpenter, Dua Lipa, Olivia Rodrigo |
| Indie and alternative | Clairo, Tame Impala, The Marías, Steve Lacy, Arctic Monkeys |
| Rock | Paramore, Linkin Park, Foo Fighters, Deftones, Green Day |
| Afrobeats | Tems, Rema, Burna Boy, Ayra Starr, Wizkid |
| Latin urbano | Bad Bunny, Karol G, Feid, J Balvin, Rauw Alejandro |
| House | Disclosure, FISHER, Peggy Gou, Dom Dolla, Chris Lake |
| Country | Zach Bryan, Kacey Musgraves, Luke Combs, Megan Moroney, Shaboozey |

1. Keep the welcome short. Show progress, scrollable genre chips, clear selected states, persistent Continue, Back and Skip. Explain that picks can change later. Keep the keyboard, large text and smaller phones from covering actions.
2. On the artist page show selected names first, then interleave matches across chosen genres. Deduplicate multi-genre artists. For R&B plus melodic rap, surface SZA, Don Toliver, Brent Faiyaz and Travis Scott early. Offer accent-insensitive search across the entire directory and Browse all. Use compact text chips and a selection count. Preserve choices on Back. With no genres, show a varied selection.
3. Explain personalization in one sentence, allow opt-out and review before saving. Persist a resumable draft per account. Save preferences before requesting the first crate. A save failure offers retry without losing selections. Allow later editing in You. Never silently follow a reference artist.
4. Version the taxonomy across server validation, studio upload, moderation, Swift decoding, adjacency and ranking. Keep legacy raw values and tolerate unknown IDs. Roll out compatible clients before new values reach older decoders. Offer a related mix with clear wording if a genre lacks supply.
5. Store reference IDs separately from follows. Map existing favorites safely. Use curated vectors for reference artists and retain existing independent artist support. Preserve the approved 75/15/10 mature weighting, behavioral opt-out, one artist per day and exposure balancing. Measure the proposed 20% underexposed share across eligible draws.

**Pass** — With identical fixtures and randomness, compare two taste profiles and inspect score changes. Test no selections, cross-genre search, aliases, offline resume, opt-out, old profiles and edits. Issued crates stay stable. Names alone must never create playable tracks.

## 4. Crop once and keep You uncluttered

[PhotoFit](undug/Services/PhotoFit.swift) uses a fixed crop. Profile writes in index.ts can leave old objects. The remote photo URL path needs to reach the actual views. [storage.ts](server/src/storage.ts) and render.yaml support storing bytes inside Postgres, so every persistent extra version adds storage.

- Reuse one square editor in EditProfileView, ArtistSetupFlow and Studio for portraits and backgrounds. Normalize orientation, start with an automatic fill, allow pan, pinch, reset, cancel and confirm. Clamp to avoid blank edges. Show circular avatar and square previews from the same crop. Preserve the old image until save succeeds.
- Proposed default is one compressed square master per image, up to 1536 pixels without upscaling. Strip location metadata, validate decoded dimensions and type server-side, and downsample into a bounded device cache for list rows. Compare 1024 and 1536 on a large screen. Measure actual bytes, download time and memory. A 300 KB master plus a 20 KB thumbnail costs 320 KB per image before overhead. Add a server thumbnail only if measured transfer savings warrant it.
- Store immutable versioned keys. Swap the profile pointer transactionally, then delete unreferenced old bytes and variants through a retryable cleanup job. Removal clears the pointer and caches immediately. Unify listener, artist and submission photo paths. Prevent stale submission references from retaining old avatars. Give published covers their own explicit asset ownership when artists elect to keep them. Never delete another live cover. Sweep failed uploads and historical orphans after a dry run.
- In [YouView](undug/Features/You/YouView.swift) keep the header and stats, then **Most Dug → Following → Genres → Favorite Artists**. Use small portraits with initials fallback in the first two sections, short previews and See all. Use compact genre chips and plain favorite names in the existing Following style. Use the same remote image loader on artist pages and relevant credits.

**Pass** — Rotate, crop and cancel large portrait and landscape photos. Test two rapid changes, failed upload, removal, relaunch, second device, expiring URLs, shared cover and account deletion. Compare database object keys and byte totals before and after cleanup.

## 5. Keep playback within reach

Use the supplied IMG_7479.jpg as the shape and spacing reference. Place one translucent rounded capsule above the tab bar with square artwork, title, artist and two controls. Preserve the app palette. Hide it when no track is loaded.

```text
╭──────────────────────────────────────╮
│  [art]   Track title         Ⅱ    ▶▶ │
│          Artist                      │
╰──────────────────────────────────────╯
    Today        Dug        You
```

- Replace fixed bottom padding in [RootView](undug/App/RootView.swift) with a shared safe-area inset. Show play while paused. Disable next when the source queue ends. Reuse PlaybackController and NowPlayingCenter. Never start a second player or record a skip just because the listener expanded the bar.
- Tap artwork or text to expand the active card with square cover, title, artist link, genre, release status/date, progress, playback, Dig state and reviewed links where available. Collapse to the same tab, scroll offset and playback position. Keep controls independent from the expand gesture. Avoid duplicate controls on the full card.
- Verify Today, Dug, history and artist playback, long titles, VoiceOver, large type, interruptions, headphones, lock screen, removal and logout. The expanded card must match the audible track even after switching tabs.

## Separate rollout for listening services

[historySource.ts](server/src/historySource.ts) is a placeholder. Keep providers disabled by default and omit unavailable buttons. A successful login alone proves no taste data reached ranking.

**Apple Music first, subject to clearance.** Check the [Apple agreement](https://developer.apple.com/support/downloads/terms/apple-developer-program/Apple-Developer-Program-License-Agreement-English.pdf#page=33) for this independent discovery use. Confirm the proposed use of favorites is permitted before processing data. Enable [MusicKit](https://developer.apple.com/help/account/services/musickit) on the signed App ID, add the usage description and request authorization only on tap. Check subscription and library availability. Use [MusicKit](https://developer.apple.com/musickit/) favorite artists as an explicit signal. Match locally to independent directory entries, preview matches and save only confirmed choices where allowed. Describe the feature as favorites import. Do not imply complete listening history.

**Spotify remains blocked pending clearance.** [Spotify policy, section III](https://developer.spotify.com/policy) restricts profiling and combining services. Obtain explicit clearance for this use and verify [account access limits](https://developer.spotify.com/personal/blog/2026-12-08-updates-to-spotify-for-developers) before development. If cleared, use authorization code with PKCE and only user-top-read for [top artists](https://developer.spotify.com/documentation/web-api/reference/get-users-top-artists-and-tracks). Keep secrets out of the client. If clearance is unavailable, retain independent manual selection.

**Proof per provider** — Use a signed phone and a real non-owner account with known favorites. Record anonymized counts for returned, matched, confirmed and persisted selections. Demonstrate the expected next-draw score change against a fixed fixture. Test denial, empty results, offline operation, expired authorization, rate limiting, revocation and deletion. Disconnect must clear provider tokens and derived data without removing independent manual selections. Never require a connection to finish signup.

## 6. Rehearse the release

- Verify artist invitations and reviewer permissions on the API. In Studio retain the 30-second cutter, preview and optional cover. Validate actual audio format, duration and size on the server. Require rights records, permitted territories, release status and reviewed links. Enforce availability in catalog, draws and media delivery.
- Run a cleared staging clip through upload → reviewer range playback → reject and resubmit → approve → listener playback → Dig → follow → report/block → withdrawal → account deletion. Use a second listener to verify global withdrawal versus personal blocking. Confirm revoked media access, stale link expiry and cleanup of bonus lists and stored bytes.
- Confirm the same 18+ requirement in TestFlight invitations, signup and terms. Reconcile legal copy in legal/, LegalViews, index.ts and admin. Test support, takedown contact and deletion. Check privacy declarations, app icon, signing, review instructions and TestFlight invite access against the release build. Confirm territories before expanding beyond the initial cohort.
- Run server build and tests against disposable Postgres, then UndugTests plus new integration and UI tests. Smoke-test a small and large iPhone, including a physical device on cellular and Wi-Fi. Attach build ID, environment, results and unresolved defects. Block invites on data loss, unauthorized access, unreliable signup or playback, or missing clearance.
- Start with a small invited group before expanding to 25–50. Monitor OTP delivery, onboarding abandonment, unexpected empty crates, first-play failures, duplicate grants and media growth. Review week-two return, seven-day Dug revisits, follows, artist coverage, repeat submissions and dig rate before tuning. Pause invitations on regressions. Existing PERSONALIZED_EXTRAS and PERSONALIZED_PICKS switches can pause extras or revert ranking. Keep verification and rights checks enforced during rollback.

## Efficient implementation handoff

Work one numbered section at a time. Read that section, its named files and directly related tests. Search symbols before opening large files. Start with a failing case, settle the API response once, then update Swift and tests together. Use one shared snapshot, taxonomy, image editor and player. Avoid broad refactors or another full scan unless a dependency changes.

Finish each step with a short record of changed files, migrations, checks run, results and remaining blocker. Run targeted tests per change and full suites at integration boundaries. Keep catalog curation separate from UI edits. Stop provider work at failed clearance gates.

**Additional proposals beyond the requested UI** include a supply simulation, artist invitation enforcement, recovery email, stale request protection, media cleanup retries, server audio checks, staging restore rehearsal, privacy-safe monitoring and gradual TestFlight rollout.
