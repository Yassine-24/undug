import Foundation
import Observation
import SwiftUI
import UserNotifications

@Observable
final class AppModel {
    var profile: ListenerProfile
    var catalog: CatalogFile
    var saved: [SavedRecord]
    var follows: Set<String>
    var blocked: Set<String>
    var dailySet: DailySet?
    var submissions: [Submission]
    var reports: [ContentReport]
    var showRecap = false
    var showCrateOpen = false
    var selectedTab: AppTab = .today
    var pendingArtistID: String?
    var lastError: String?
    var lastCrateAction: CrateAction?
    var demoMidSwipe = false
    var pendingStudio = false
    var pendingShareCard = false
    var playbackIsPlaying = false
    var playbackProgress = 0.0
    var playbackTrackID: String?
    var swipeHintSeen = false
    var crateHistory: [CrateHistoryEntry] = []
    var playAllActive = false
    var crateDecisions: [CrateDecision] = []
    var showCrateFinish = false
    var launchAnimationPending = true
    var launchStartedAt: Date?
    var launchSkipAt: Date?
    var launchWordmarkPresented = false
    var launchWordmarkAtHeader = false
    var rimGlowBoost = false
    var artistVisits: [String: [String]] = [:]
    var earlyFindArtistIDs: Set<String> = []
    var notificationsEnabled = false
    var pendingYou = false
    var currentUser: APIUser?
    var signedIn = false
    var usesRemoteCatalog = false
    var artistViewEnabled = false
    var isLoading = false
    var playbackError: String?
    var remoteClipURLs: [String: String] = [:]
    var remoteArtworkURLs: [String: String] = [:]
    var crateDayKey = DayKey.make()
    var pendingCropDemo = false
    var serverStreak: Int?
    var crateSyncing = false
    var crateGestureActive = false
    var artistSetupComplete = false
    var artistStatsCache: [String: (follows: Int, tracks: [ArtistTrackStats])] = [:]
    private struct QueuedDecision: Codable {
        let trackID: String
        let dug: Bool
        let listenSeconds: Double
        let requestID: String
        let batchID: String?
        let expectedIndex: Int
        let unavailable: Bool
    }
    private var refreshVersion = 0
    private var pendingRemoteDecisions: [QueuedDecision] = [] {
        didSet {
            guard let id = currentUser?.id else { return }
            let key = "pending.queues." + id
            if pendingRemoteDecisions.isEmpty { UserDefaults.standard.removeObject(forKey: key) }
            else { UserDefaults.standard.set(try? JSONEncoder().encode(pendingRemoteDecisions), forKey: key) }
        }
    }

    let store: LocalStore
    let catalogService: MockCatalogService
    let analytics: LocalAnalyticsLogger
    let playback = PlaybackController()

    private var skipCounts: [String: Int]
    private var heard: [String: Date]
    private var firstListenArtists: Set<String>
    private var sessionSavedIDs: Set<String> = []
    private var sessionFollowedIDs: Set<String> = []
    private var listenStartedAt: Date?
    private var digDays: Set<String> = []
    private var playAllQueue: [String] = []

    init(store: LocalStore = LocalStore()) {
        self.store = store
        self.catalogService = MockCatalogService(store: store)
        self.analytics = LocalAnalyticsLogger(store: store)
        self.profile = store.loadProfile()
        self.saved = store.loadSaved()
        self.follows = store.loadFollows()
        self.blocked = store.loadBlocked()
        self.dailySet = store.loadDailySet()
        self.submissions = catalogService.submissions()
        self.reports = catalogService.reports()
        self.skipCounts = store.loadSkipCounts()
        self.heard = store.loadHeardTrackIDs()
        self.firstListenArtists = store.loadFirstListenArtists()
        self.swipeHintSeen = store.loadSwipeHintSeen()
        self.crateHistory = store.loadCrateHistory()
        self.digDays = store.loadDigDays()
        self.artistVisits = store.loadArtistVisits()
        self.earlyFindArtistIDs = store.loadEarlyFinds()
        self.notificationsEnabled = store.loadNotificationsEnabled()
        self.crateDecisions = store.loadCrateDecisions(for: DayKey.make())
        self.lastCrateAction = store.loadLastCrateAction()
        self.artistViewEnabled = store.loadArtistView()
        #if DEBUG
        self.catalog = (try? catalogService.loadCatalog()) ?? CatalogFile(artists: [], tracks: [])
        #else
        self.catalog = CatalogFile(artists: [], tracks: [])
        #endif
        self.signedIn = KeychainStore.loadToken() != nil || ProcessInfo.processInfo.arguments.contains("-undugDemoListener")
        playback.onClipFinished = { [weak self] in
            self?.handleClipFinished()
        }
        NowPlayingCenter.shared.configure(
            play: { [weak self] in self?.resumeFromRemote() },
            pause: { [weak self] in self?.pauseFromRemote() },
            toggle: { [weak self] in self?.togglePlayback() }
        )
        applyLaunchOverrides()
        restoreLaunchRuntime()
        if usesRemoteCatalog || KeychainStore.loadToken() != nil {
            usesRemoteCatalog = true
            signedIn = true
        } else {
            #if DEBUG
            refreshDailySetIfNeeded()
            #endif
        }
        applyPresentationOverrides()
        restoreFinishedCrateIfNeeded()
        playback.observeInterruptions()
        if let token = KeychainStore.loadToken() {
            if let owner = profile.email, let cached = UserDefaults.standard.data(forKey: "lastCatalog"),
               let snapshot = try? JSONDecoder().decode(CachedDay.self, from: cached),
               snapshot.owner == owner, snapshot.date == dailySet?.dateKey {
                catalog = snapshot.catalog
            } else {
                catalog = CatalogFile(artists: [], tracks: [])
            }
            APIClient.memoryToken = token
            signedIn = true
            usesRemoteCatalog = true
            Task { await restoreSession() }
        }
    }

    var shouldShowSwipeHint: Bool {
        !swipeHintSeen && (dailySet?.currentIndex ?? 0) == 0
    }

    var diggingStreak: Int {
        if usesRemoteCatalog, let serverStreak { return serverStreak }
        var streak = 0
        var day = Date()
        if !digDays.contains(DayKey.make(day)) {
            guard let yesterday = Calendar.current.date(byAdding: .day, value: -1, to: day) else { return 0 }
            day = yesterday
        }
        while digDays.contains(DayKey.make(day)) {
            streak += 1
            guard let previous = Calendar.current.date(byAdding: .day, value: -1, to: day) else { break }
            day = previous
        }
        return streak
    }

    var artistsByID: [String: Artist] {
        Dictionary(uniqueKeysWithValues: catalog.artists.map { ($0.id, $0) })
    }

    var tracksByID: [String: Track] {
        Dictionary(uniqueKeysWithValues: catalog.tracks.map { ($0.id, $0) })
    }

    var currentTrack: Track? {
        guard let dailySet else { return nil }
        let ids = dailySet.activeIDs
        guard ids.indices.contains(dailySet.activeIndex) else { return nil }
        return playableTrack(id: ids[dailySet.activeIndex])
    }

    var todayTracks: [Track] {
        (dailySet?.trackIDs ?? []).compactMap(playableTrack)
    }

    var extraTracks: [Track] {
        (dailySet?.extraTrackIDs ?? []).compactMap(playableTrack)
    }

    var savedTracks: [Track] {
        saved.compactMap { playableTrack(id: $0.trackID) }
    }

    var dugTracks: [Track] { savedTracks }

    var recordsLeft: Int {
        guard let dailySet else { return 0 }
        return max(0, dailySet.activeIDs.count - dailySet.activeIndex)
    }

    var crateStack: [Track] {
        guard let dailySet else { return [] }
        let ids = dailySet.activeIDs
        guard dailySet.activeIndex < ids.count else { return [] }
        return ids[dailySet.activeIndex...].prefix(3).compactMap(playableTrack)
    }

    var dugThisMonthCount: Int {
        let calendar = Calendar.current
        return saved.filter { calendar.isDate($0.savedAt, equalTo: Date(), toGranularity: .month) }.count
    }

    var finishedCrateCount: Int {
        todayTracks.count + extraTracks.count
    }

    var dugInFinishedCrateCount: Int {
        recapDecisions(dug: true).count
    }

    var remainingSupplyNote: String? {
        let remaining = RankingEngine.suitableTracks(rankingInput(count: 20, excludingToday: true)).count
        if remaining == 0 {
            return "Today’s crate is thin. Replay Dug while the next set is prepared."
        }
        return nil
    }

    func artist(for track: Track) -> Artist? {
        artistsByID[track.artistId]
    }

    func sleeveArt(for track: Track) -> SleeveArt {
        let artist = artist(for: track)
        let monogram = Self.monogram(artist?.name ?? track.title)
        let cover = track.coverArt
        let profileName = artist?.artwork
        return SleeveChoice.art(
            coverName: cover,
            coverAvailable: cover.flatMap { MediaLibrary.artwork(named: $0) } != nil,
            profileName: profileName,
            profileAvailable: profileName.flatMap { MediaLibrary.artwork(named: $0) } != nil,
            seed: cover?.isEmpty == false ? track.id : "\(artist?.name ?? "")|\(track.id)",
            monogram: monogram
        )
    }

    func profileArt(for artist: Artist) -> SleeveArt {
        let monogram = Self.monogram(artist.name)
        if !artist.artwork.isEmpty, MediaLibrary.artwork(named: artist.artwork) != nil {
            return SleeveArt(fill: .image(artist.artwork), seed: artist.id, monogram: monogram, profileStyled: true)
        }
        return SleeveArt(fill: .placeholder, seed: "\(artist.name)|\(artist.id)", monogram: monogram, profileStyled: false)
    }

    func preloadCrateArtwork() {
        let names = crateStack.flatMap { track -> [String] in
            let art = sleeveArt(for: track)
            return [art.imageName].compactMap { $0 }
        }
        MediaLibrary.preloadArtwork(named: names)
    }

    static func monogram(_ name: String) -> String {
        let parts = name.split(separator: " ").prefix(2)
        let letters = parts.compactMap { $0.first }.map(String.init)
        return letters.joined().uppercased()
    }

    func playableTrack(id: String) -> Track? {
        guard let track = tracksByID[id] else { return nil }
        guard track.status == .approved else { return nil }
        guard !blocked.contains(track.artistId) else { return nil }
        return track
    }

    var savingTaste = false
    func completeOnboarding(genres: [Genre], artists: [String], personalization: Bool) {
        profile.ageBand = .adult
        profile.favoriteGenres = genres
        profile.favoriteArtistIDs = artists
        profile.behavioralPersonalizationEnabled = personalization
        profile.onboardingComplete = !usesRemoteCatalog
        persistProfile()
        analytics.log(AnalyticsName.onboardingCompleted, properties: [
            "genres": genres.map(\.rawValue).joined(separator: ","),
            "personalization": profile.behavioralPersonalizationEnabled ? "on" : "off"
        ])
        if usesRemoteCatalog {
            guard !savingTaste else { return }
            savingTaste = true
            Task {
                defer { savingTaste = false }
                do { try await APIClient.shared.updateProfile([
                    "favoriteGenres": genres.map(\.rawValue),
                    "favoriteArtistIds": artists,
                    "personalization": personalization,
                    "onboardingComplete": true
                ]) } catch { lastError = error.localizedDescription; return }
                await reconcileFromServer()
            }
        } else {
            refreshDailySetIfNeeded(force: true)
        }
    }

    func refreshDailySetIfNeeded(force: Bool = false) {
        let today = DayKey.make()
        if !force, let dailySet, dailySet.dateKey == today {
            return
        }
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        let available = RankingEngine.suitableTracks(rankingInput(count: 20, excludingToday: false))
        let count = RankingEngine.dailyCount(availableArtists: available.count)
        let picks = RankingEngine.build(rankingInput(count: count, excludingToday: false))
        let set = DailySet(
            dateKey: today,
            trackIDs: picks.map(\.id),
            extraTrackIDs: [],
            currentIndex: 0,
            showingExtras: false,
            recapSeen: false
        )
        dailySet = set
        store.saveDailySet(set)
        rememberCrate(set)
        sessionSavedIDs = []
        sessionFollowedIDs = []
        lastCrateAction = nil
        showRecap = picks.isEmpty
        showCrateFinish = false
        showCrateOpen = !picks.isEmpty && store.loadCrateOpenedDay() != today
        crateDecisions = []
        store.saveCrateDecisions([], day: today)
    }

    func preloadCurrentClip() {
        guard let track = currentTrack else { return }
        playback.preload(track: track, url: clipURL(for: track))
        preloadUpcomingClips()
    }

    func preloadUpcomingClips() {
        let upcoming = Array(crateStack.dropFirst().prefix(2))
        for track in upcoming {
            playback.preload(track: track, url: clipURL(for: track))
        }
        if playAllActive, let nextID = playAllQueue.first, let track = playableTrack(id: nextID) {
            playback.preload(track: track, url: clipURL(for: track))
        }
    }

    func markSwipeHintSeen() {
        guard !swipeHintSeen else { return }
        swipeHintSeen = true
        store.saveSwipeHintSeen(true)
    }

    func markCrateOpened() {
        store.saveCrateOpenedDay(DayKey.make())
        showCrateOpen = false
        if usesRemoteCatalog {
            Task { try? await APIClient.shared.openCrate() }
        }
    }

    func digCurrent() {
        guard let track = currentTrack, let dailySet else { return }
        let added = !isSaved(track)
        if added {
            dig(track)
        }
        recordDecision(track: track, dug: true, extras: dailySet.showingExtras)
        lastCrateAction = CrateAction(
            trackID: track.id,
            index: dailySet.activeIndex,
            showingExtras: dailySet.showingExtras,
            dug: true,
            addedDug: added
        )
        store.saveLastCrateAction(lastCrateAction)
        Haptics.light()
        pulseRimGlow()
        advanceCrate()
        if usesRemoteCatalog {
            enqueueRemoteDecision(trackID: track.id, dug: true)
        }
    }

    func skipCurrent() {
        guard let track = currentTrack, let dailySet else { return }
        recordSkipIfNeeded()
        recordDecision(track: track, dug: false, extras: dailySet.showingExtras)
        lastCrateAction = CrateAction(
            trackID: track.id,
            index: dailySet.activeIndex,
            showingExtras: dailySet.showingExtras,
            dug: false,
            addedDug: false
        )
        store.saveLastCrateAction(lastCrateAction)
        analytics.log(AnalyticsName.skip, properties: ["trackID": track.id, "artistID": track.artistId])
        Haptics.light()
        advanceCrate()
        if usesRemoteCatalog {
            enqueueRemoteDecision(trackID: track.id, dug: false)
        }
    }

    func undoLastCrateAction() {
        guard let action = lastCrateAction, var dailySet else { return }
        if action.showingExtras {
            dailySet.extraCurrentIndex = action.index
            dailySet.showingExtras = true
        } else {
            dailySet.currentIndex = action.index
        }
        dailySet.recapSeen = false
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        showRecap = false
        showCrateFinish = false
        crateDecisions.removeAll { $0.trackID == action.trackID }
        persistDecisions()
        if action.addedDug, let track = tracksByID[action.trackID] {
            undug(track)
        }
        lastCrateAction = nil
        store.saveLastCrateAction(nil)
        if usesRemoteCatalog {
            Task { await undoRemoteDecision() }
        }
        if let track = currentTrack {
            play(track)
        }
    }

    private func enqueueRemoteDecision(trackID: String, dug: Bool) {
        let extras = dailySet?.showingExtras == true
        pendingRemoteDecisions.append(QueuedDecision(
            trackID: trackID, dug: dug, listenSeconds: playback.activeSeconds,
            requestID: UUID().uuidString, batchID: extras ? dailySet?.extraBatchID : nil,
            expectedIndex: lastCrateAction?.index ?? 0, unavailable: false
        ))
        Task { await flushRemoteDecisions() }
    }

    private func flushRemoteDecisions() async {
        guard !crateSyncing else { return }
        crateSyncing = true
        defer { crateSyncing = false }
        while let next = pendingRemoteDecisions.first {
            do {
                if let batchID = next.batchID {
                    let extra = next.dug
                        ? try await APIClient.shared.digExtra(trackID: next.trackID, listenSeconds: next.listenSeconds, requestID: next.requestID, batchID: batchID, expectedIndex: next.expectedIndex)
                        : try await APIClient.shared.skipExtra(trackID: next.trackID, listenSeconds: next.listenSeconds, requestID: next.requestID, batchID: batchID, expectedIndex: next.expectedIndex)
                    guard pendingRemoteDecisions.first?.requestID == next.requestID else { return }
                    applyRemoteExtras(extra, preserveLocalProgress: true)
                } else {
                    let crate = next.dug
                        ? try await APIClient.shared.dig(trackID: next.trackID, listenSeconds: next.listenSeconds, requestID: next.requestID, expectedIndex: next.expectedIndex)
                        : try await APIClient.shared.skip(trackID: next.trackID, listenSeconds: next.listenSeconds, requestID: next.requestID, expectedIndex: next.expectedIndex, unavailable: next.unavailable)
                    guard pendingRemoteDecisions.first?.requestID == next.requestID else { return }
                    applyRemoteCrate(crate, preserveLocalProgress: true)
                }
                pendingRemoteDecisions.removeFirst()
            } catch APIError.conflict {
                guard pendingRemoteDecisions.first?.requestID == next.requestID else { return }
                pendingRemoteDecisions.removeAll()
                await refreshRemoteCrate(force: true)
                return
            } catch {
                lastError = error.localizedDescription
                return
            }
        }
    }

    private func undoRemoteDecision() async {
        do {
            if dailySet?.showingExtras == true, let batchID = dailySet?.extraBatchID {
                let extra = try await APIClient.shared.undoExtra(batchID: batchID, requestID: UUID().uuidString)
                applyRemoteExtras(extra, preserveLocalProgress: false)
            } else {
                let crate = try await APIClient.shared.undo()
                applyRemoteCrate(crate, preserveLocalProgress: false)
            }
            applyFinishedCratePresentation()
            if let track = currentTrack { play(track) }
        } catch {
            lastError = error.localizedDescription
            await reconcileFromServer(forceCrate: true)
        }
    }

    func dig(_ track: Track) {
        guard !isSaved(track) else { return }
        saved.insert(SavedRecord(trackID: track.id, savedAt: Date(), lastRevisitedAt: nil), at: 0)
        sessionSavedIDs.insert(track.id)
        recordDigDay()
        analytics.log(AnalyticsName.save, properties: ["trackID": track.id, "artistID": track.artistId])
        recordFirstListen(for: track, reason: "save")
        recordEarlyFindIfNeeded(track)
        store.saveSaved(saved)
    }

    func undug(_ track: Track) {
        guard let index = saved.firstIndex(where: { $0.trackID == track.id }) else { return }
        saved.remove(at: index)
        analytics.log(AnalyticsName.unsave, properties: ["trackID": track.id])
        store.saveSaved(saved)
    }

    func seekPlayback(to progress: Double) {
        playback.seek(to: progress)
        syncPlaybackState()
    }

    private func advanceCrate() {
        guard var dailySet else { return }
        let ids = dailySet.activeIDs
        let next = dailySet.activeIndex + 1
        if next >= ids.count {
            playback.pause()
            showCrateFinish = true
            showRecap = false
            dailySet.recapSeen = true
            if dailySet.showingExtras {
                dailySet.extraCurrentIndex = next
            } else {
                dailySet.currentIndex = next
            }
            self.dailySet = dailySet
            store.saveDailySet(dailySet)
            analytics.log(AnalyticsName.recapViewed, properties: ["date": dailySet.dateKey])
            return
        }
        if dailySet.showingExtras {
            dailySet.extraCurrentIndex = next
        } else {
            dailySet.currentIndex = next
        }
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        showRecap = false
        preloadUpcomingClips()
        if let track = currentTrack {
            play(track)
        }
    }

    func move(by delta: Int) {
        guard var dailySet else { return }
        let ids = dailySet.activeIDs
        guard !ids.isEmpty else {
            showRecap = true
            return
        }
        recordSkipIfNeeded()
        let next = dailySet.currentIndex + delta
        if next >= ids.count {
            playback.pause()
            showCrateFinish = true
            showRecap = false
            dailySet.recapSeen = true
            self.dailySet = dailySet
            store.saveDailySet(dailySet)
            analytics.log(AnalyticsName.recapViewed, properties: ["date": dailySet.dateKey])
            return
        }
        dailySet.currentIndex = max(0, next)
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        showRecap = false
        Haptics.select()
        if let track = currentTrack {
            play(track)
        }
    }

    func play(_ track: Track) {
        guard track.status == .approved, !blocked.contains(track.artistId) else { return }
        playAllActive = false
        playback.play(track: track, url: clipURL(for: track))
        syncPlaybackState()
        publishNowPlaying(for: track)
        listenStartedAt = Date()
        heard[track.id] = Date()
        store.saveHeardTrackIDs(heard)
        analytics.log(AnalyticsName.clipStarted, properties: [
            "trackID": track.id,
            "artistID": track.artistId,
            "unreleased": track.unreleased ? "true" : "false"
        ])
        markSavedRevisitIfNeeded(track)
        preloadUpcomingClips()
    }

    func playAllDug(_ tracks: [Track]) {
        let ids = tracks.map(\.id)
        guard let first = ids.first, let track = playableTrack(id: first) else { return }
        playAllQueue = Array(ids.dropFirst())
        playAllActive = true
        playback.play(track: track, url: clipURL(for: track))
        syncPlaybackState()
        publishNowPlaying(for: track)
        analytics.log(AnalyticsName.clipStarted, properties: [
            "trackID": track.id,
            "artistID": track.artistId,
            "unreleased": track.unreleased ? "true" : "false"
        ])
        preloadUpcomingClips()
    }

    func artistStats(for artistID: String) -> (follows: Int, tracks: [ArtistTrackStats]) {
        if let cached = artistStatsCache[artistID] { return cached }
        let events = analytics.events()
        let follows = events.filter { $0.name == AnalyticsName.follow && $0.properties["artistID"] == artistID }.count
        let tracks = catalog.tracks.filter { $0.artistId == artistID && $0.status == .approved }.map { track in
            let digs = events.filter { $0.name == AnalyticsName.save && $0.properties["trackID"] == track.id }.count
            let skips = events.filter { $0.name == AnalyticsName.skip && $0.properties["trackID"] == track.id }.count
            let starts = events.filter { $0.name == AnalyticsName.clipStarted && $0.properties["trackID"] == track.id }.count
            return ArtistTrackStats(trackID: track.id, title: track.title, digs: digs, skips: skips, starts: starts)
        }
        return (follows, tracks)
    }

    func togglePlayback() {
        if playback.failed, let id = playback.currentTrackID, let active = playableTrack(id: id) {
            Task {
                if usesRemoteCatalog { await refreshRemoteCatalog() }
                if playback.currentTrackID == id, playableTrack(id: id) != nil { play(active) }
            }
        } else if playback.currentTrackID == nil, let track = currentTrack {
            play(track)
        } else {
            playback.toggle()
        }
        syncPlaybackState()
    }

    private var countedTrack: String?
    func tickListenProgress() {
        syncPlaybackState()
        guard let trackID = playback.currentTrackID,
              let track = tracksByID[trackID] else { return }
        if playback.activeSeconds < 10 { countedTrack = nil }
        if playback.activeSeconds >= 10 {
            if usesRemoteCatalog, countedTrack != track.id {
                countedTrack = track.id
                Task { try? await APIClient.shared.recordListen(track) }
            }
            recordFirstListen(for: track, reason: "active_play")
        }
    }

    func syncPlaybackState() {
        playbackIsPlaying = playback.isPlaying
        playbackProgress = playback.progress
        playbackTrackID = playback.currentTrackID
        if let id = playback.currentTrackID, let track = tracksByID[id] {
            publishNowPlaying(for: track)
        }
    }

    private func publishNowPlaying(for track: Track) {
        let artist = artist(for: track)?.name ?? "undug"
        let artName = sleeveArt(for: track).imageName
        let image = artName.flatMap { MediaLibrary.artwork(named: $0) }
        NowPlayingCenter.shared.update(
            title: track.title,
            artist: artist,
            duration: playback.duration,
            elapsed: playback.progress * playback.duration,
            playing: playback.isPlaying,
            artwork: image
        )
    }

    private func resumeFromRemote() {
        playback.resume()
        syncPlaybackState()
    }

    private func pauseFromRemote() {
        playback.pause()
        syncPlaybackState()
    }

    private func handleClipFinished() {
        guard playAllActive else { return }
        guard let nextID = playAllQueue.first else {
            playAllActive = false
            return
        }
        playAllQueue.removeFirst()
        guard let track = playableTrack(id: nextID) else {
            handleClipFinished()
            return
        }
        playback.play(track: track, url: clipURL(for: track))
        syncPlaybackState()
        publishNowPlaying(for: track)
        preloadUpcomingClips()
    }

    func toggleSave(_ track: Track) {
        if isSaved(track) {
            undug(track)
        } else {
            dig(track)
            Haptics.success()
        }
        if usesRemoteCatalog {
            Task {
                do {
                    if isSaved(track) {
                        try await APIClient.shared.saveDug(track.id)
                    } else {
                        try await APIClient.shared.removeDug(track.id)
                    }
                } catch {
                    lastError = error.localizedDescription
                    await reconcileFromServer()
                }
            }
        }
    }

    func isSaved(_ track: Track) -> Bool {
        saved.contains { $0.trackID == track.id }
    }

    func toggleFollow(_ artist: Artist) {
        if follows.contains(artist.id) {
            follows.remove(artist.id)
            analytics.log(AnalyticsName.unfollow, properties: ["artistID": artist.id])
        } else {
            follows.insert(artist.id)
            sessionFollowedIDs.insert(artist.id)
            analytics.log(AnalyticsName.follow, properties: ["artistID": artist.id])
            if let track = catalog.tracks.first(where: { $0.artistId == artist.id }) {
                recordFirstListen(for: track, reason: "follow")
            }
            Haptics.success()
        }
        store.saveFollows(follows)
        if usesRemoteCatalog {
            Task {
                if follows.contains(artist.id) {
                    try? await APIClient.shared.follow(artist.id)
                } else {
                    try? await APIClient.shared.unfollow(artist.id)
                }
            }
        }
    }

    func block(_ artist: Artist) {
        if let id = playback.currentTrackID, tracksByID[id]?.artistId == artist.id {
            playback.stop(resetProgress: true)
            syncPlaybackState()
        }
        blocked.insert(artist.id)
        store.saveBlocked(blocked)
        follows.remove(artist.id)
        store.saveFollows(follows)
        analytics.log(AnalyticsName.artistBlocked, properties: ["artistID": artist.id])
        if usesRemoteCatalog {
            Task { try? await APIClient.shared.block(artist.id) }
        }
        skipUnplayableCurrentTrack()
    }

    func unblock(_ artist: Artist) {
        blocked.remove(artist.id)
        store.saveBlocked(blocked)
        if usesRemoteCatalog {
            Task { try? await APIClient.shared.unblock(artist.id) }
        }
    }

    var blockedArtists: [Artist] {
        blocked.compactMap { artistsByID[$0] }.sorted { $0.name < $1.name }
    }

    var canToggleArtistView: Bool {
        #if DEBUG
        return true
        #else
        return currentUser?.role == "admin" || currentUser?.role == "artist"
        #endif
    }

    func clipURL(for track: Track) -> URL? {
        if let remote = remoteClipURLs[track.id] {
            let local = RemoteMediaCache.localClipURL(named: track.clip)
            if FileManager.default.fileExists(atPath: local.path) { return local }
            return URL(string: remote)
        }
        return catalogService.clipURL(for: track) ?? MediaLibrary.clipURL(named: (track.clip as NSString).lastPathComponent)
    }

    func report(kind: ReportKind, targetID: String, details: String) {
        let report = ContentReport(
            id: UUID().uuidString,
            kind: kind,
            targetID: targetID,
            details: details,
            createdAt: Date(),
            resolved: false
        )
        try? catalogService.addReport(report)
        reports = catalogService.reports()
        analytics.log(AnalyticsName.reportSubmitted, properties: ["kind": kind.rawValue, "targetID": targetID])
    }

    func redeemInvite(_ code: String) async -> String {
        do {
            let artistID = try await APIClient.shared.redeemInvite(code)
            profile.artistInviteUnlocked = true
            profile.artistIdentityID = artistID
            profile.role = "artist"
            persistProfile()
            artistViewEnabled = true
            store.saveArtistView(true)
            await refreshRemoteCatalog()
            return "Studio unlocked."
        } catch {
            return error.localizedDescription
        }
    }

    func submitClip(_ submission: Submission) {
        try? catalogService.submit(submission)
        submissions = catalogService.submissions()
        analytics.log(AnalyticsName.submissionCreated, properties: ["id": submission.id])
    }

    func withdrawSubmission(_ submission: Submission) async throws {
        if usesRemoteCatalog {
            try await APIClient.shared.withdrawSubmission(submission.id)
            await refreshArtistWorkspace()
            await refreshRemoteCatalog()
            return
        }
        var copy = submission
        copy.status = .withdrawn
        try catalogService.updateSubmission(copy)
        submissions = catalogService.submissions()
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        skipUnplayableCurrentTrack()
    }

    func review(_ submission: Submission, approve: Bool, note: String) {
        var copy = submission
        copy.status = approve ? .approved : .rejected
        copy.reviewerNote = note
        try? catalogService.updateSubmission(copy)
        submissions = catalogService.submissions()
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        analytics.log(AnalyticsName.submissionReviewed, properties: [
            "id": submission.id,
            "decision": approve ? "approved" : "rejected"
        ])
    }

    func takedown(trackID: String) {
        catalogService.takedown(trackID: trackID)
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        analytics.log(AnalyticsName.takedown, properties: ["trackID": trackID])
        skipUnplayableCurrentTrack()
    }

    func resolveReport(_ report: ContentReport) {
        try? catalogService.resolveReport(id: report.id)
        reports = catalogService.reports()
    }

    func addReleaseLink(trackID: String, url: String) {
        catalogService.addReleaseLink(trackID: trackID, url: url)
        catalog = (try? catalogService.loadCatalog()) ?? catalog
    }

    func setPersonalization(_ enabled: Bool) {
        profile.behavioralPersonalizationEnabled = enabled
        persistProfile()
    }

    func setFavoriteGenres(_ genres: [Genre]) {
        profile.favoriteGenres = Genre.allCases.filter { genres.contains($0) }
        persistProfile()
        if usesRemoteCatalog {
            Task { try? await APIClient.shared.updateProfile(["favoriteGenres": profile.favoriteGenres.map(\.rawValue)]) }
        }
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        notificationsEnabled = enabled
        store.saveNotificationsEnabled(enabled)
        scheduleCrateReminder(enabled)
        if usesRemoteCatalog {
            Task { try? await APIClient.shared.updateProfile(["notificationsEnabled": enabled]) }
        }
    }

    func setArtistView(_ enabled: Bool) {
        artistViewEnabled = enabled
        store.saveArtistView(enabled)
        if usesRemoteCatalog {
            Task { try? await APIClient.shared.updateProfile(["artistView": enabled]) }
        }
    }

    func saveEditedProfile(displayName: String, username: String, bio: String, genres: [Genre], favorites: [String], photo: Data?) async -> String? {
        do {
            try await APIClient.shared.updateProfile([
                "displayName": displayName,
                "username": username,
                "bio": bio,
                "favoriteGenres": genres.map(\.rawValue),
                "favoriteArtistIds": favorites,
                "timezone": TimeZone.current.identifier
            ])
            if let photo {
                if photo.isEmpty { try await APIClient.shared.removePhoto(artist: false) }
                else { try await APIClient.shared.uploadProfilePhoto(photo) }
            }
            await reconcileFromServer()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func handleForeground() {
        if usesRemoteCatalog {
            Task {
                await flushRemoteDecisions()
                await reconcileFromServer(forceCrate: !crateGestureActive && pendingRemoteDecisions.isEmpty)
            }
            return
        }
        let today = DayKey.make()
        if crateDayKey != today || dailySet?.dateKey != today {
            crateDayKey = today
            refreshDailySetIfNeeded(force: true)
        }
    }

    var followedArtists: [Artist] {
        catalog.artists.filter { follows.contains($0.id) && !blocked.contains($0.id) }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var mostDugArtists: [DugArtistCount] {
        var counts: [String: Int] = [:]
        for record in saved {
            guard let track = tracksByID[record.trackID] else { continue }
            counts[track.artistId, default: 0] += 1
        }
        return counts.compactMap { id, count in
            guard let artist = artistsByID[id] else { return nil }
            return DugArtistCount(artist: artist, count: count)
        }
        .sorted {
            if $0.count != $1.count { return $0.count > $1.count }
            return $0.artist.name.localizedCaseInsensitiveCompare($1.artist.name) == .orderedAscending
        }
        .prefix(5)
        .map { $0 }
    }

    var earlyFindArtists: [Artist] {
        earlyFindArtistIDs.compactMap { artistsByID[$0] }
            .sorted { $0.name.localizedCaseInsensitiveCompare($1.name) == .orderedAscending }
    }

    var tasteShift: [TasteWeek] {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        return (0..<4).map { offset in
            let end = calendar.date(byAdding: .day, value: -(offset * 7), to: today) ?? today
            let start = calendar.date(byAdding: .day, value: -6, to: end) ?? end
            var counts: [Genre: Int] = [:]
            for record in saved {
                let day = calendar.startOfDay(for: record.savedAt)
                guard day >= start, day <= end, let track = tracksByID[record.trackID] else { continue }
                if let genre = Genre.parse(track.primaryGenre) {
                    counts[genre, default: 0] += 1
                }
            }
            let total = counts.values.reduce(0, +)
            let bars = Genre.allCases.compactMap { genre -> TasteBar? in
                guard let count = counts[genre], total > 0 else { return nil }
                return TasteBar(genre: genre, share: CGFloat(count) / CGFloat(total))
            }
            let leading = counts.max { $0.value < $1.value }?.key
            let label = offset == 0 ? "This week" : "\(offset)w ago"
            let summary = total == 0 ? "No digs" : (leading.map { "Mostly \($0.title)" } ?? "\(total) dug")
            return TasteWeek(
                id: DayKey.make(start),
                label: label,
                summary: summary,
                leading: leading,
                bars: bars
            )
        }
    }

    private func recordEarlyFindIfNeeded(_ track: Track) {
        guard let artist = artist(for: track), artist.weeklyListeners < 50 else { return }
        guard !earlyFindArtistIDs.contains(artist.id) else { return }
        earlyFindArtistIDs.insert(artist.id)
        store.saveEarlyFinds(earlyFindArtistIDs)
    }

    func resetPilot() {
        playback.stop(resetProgress: true)
        pendingRemoteDecisions.removeAll()
        bonusError = nil
        store.resetAll()
        profile = .empty
        saved = []
        follows = []
        blocked = []
        dailySet = nil
        submissions = []
        reports = []
        skipCounts = [:]
        heard = [:]
        firstListenArtists = []
        swipeHintSeen = false
        crateHistory = []
        digDays = []
        crateDecisions = []
        artistVisits = [:]
        earlyFindArtistIDs = []
        notificationsEnabled = false
        showCrateFinish = false
        playAllActive = false
        playAllQueue = []
        lastCrateAction = nil
        NowPlayingCenter.shared.clear()
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        showRecap = false
        showCrateOpen = false
        showCrateFinish = false
    }

    func todaysSavedTracks() -> [Track] {
        let ids = Set((dailySet?.trackIDs ?? []) + (dailySet?.extraTrackIDs ?? []))
        return saved.compactMap { record in
            guard ids.contains(record.trackID) else { return nil }
            return playableTrack(id: record.trackID)
        }
    }

    func todaysFollowedArtists() -> [Artist] {
        sessionFollowedIDs.compactMap { artistsByID[$0] }
    }

    func beginLaunchAnimation() {
        guard launchAnimationPending else { return }
        if launchStartedAt == nil {
            launchStartedAt = LaunchRuntime.startedAt ?? Date()
        }
        LaunchRuntime.startedAt = launchStartedAt
    }

    func skipLaunchAnimation() {
        guard launchAnimationPending else { return }
        if launchStartedAt == nil { launchStartedAt = LaunchRuntime.startedAt ?? Date() }
        if launchSkipAt == nil { launchSkipAt = Date() }
        LaunchRuntime.startedAt = launchStartedAt
        LaunchRuntime.skipAt = launchSkipAt
    }

    func launchElapsed(at date: Date = Date()) -> TimeInterval {
        guard let launchStartedAt else { return 0 }
        return max(0, date.timeIntervalSince(launchStartedAt))
    }

    func presentLaunchWordmark() {
        launchWordmarkPresented = true
        LaunchRuntime.presented = true
    }

    func landLaunchWordmark() {
        launchWordmarkAtHeader = true
        LaunchRuntime.landed = true
    }

    func finishLaunchAnimation() {
        launchAnimationPending = false
        launchWordmarkPresented = false
        launchWordmarkAtHeader = false
        LaunchRuntime.finished = true
    }

    private func restoreLaunchRuntime() {
        if LaunchRuntime.finished {
            launchAnimationPending = false
            return
        }
        guard let started = LaunchRuntime.startedAt else { return }
        launchStartedAt = started
        launchWordmarkPresented = LaunchRuntime.presented
        launchWordmarkAtHeader = LaunchRuntime.landed
        launchSkipAt = LaunchRuntime.skipAt
    }

    private func pulseRimGlow() {
        rimGlowBoost = true
        Task { @MainActor in
            try? await Task.sleep(for: .milliseconds(420))
            rimGlowBoost = false
        }
    }

    var launchHeaderOwnsWordmark: Bool {
        !launchAnimationPending || launchWordmarkAtHeader || !launchWordmarkPresented
    }

    func completeCrateFinish() {
        showCrateFinish = false
        showRecap = true
    }

    func digFromRecap(_ track: Track) {
        dig(track)
        if let index = crateDecisions.firstIndex(where: { $0.trackID == track.id }) {
            crateDecisions[index].dug = true
            persistDecisions()
        }
        Haptics.success()
        if usesRemoteCatalog {
            Task {
                do {
                    try await APIClient.shared.saveDug(track.id)
                } catch {
                    lastError = error.localizedDescription
                    await reconcileFromServer()
                }
            }
        }
    }

    func recapDecisions(dug: Bool) -> [CrateDecision] {
        allDailyDecisions.filter { $0.dug == dug }
    }

    var allDailyDecisions: [CrateDecision] {
        (todayTracks + extraTracks).compactMap { track in
            crateDecisions.last { $0.trackID == track.id }
        }
    }

    var hasQueueNext: Bool { playAllActive && !playAllQueue.isEmpty }
    func advanceQueue() { if hasQueueNext { handleClipFinished() } }

    var libraryArtists: [Artist] {
        var ids: [String] = []
        for artist in catalog.artists.sorted(by: { $0.name < $1.name }) where follows.contains(artist.id) && !blocked.contains(artist.id) {
            ids.append(artist.id)
        }
        for record in saved {
            guard let artistID = tracksByID[record.trackID]?.artistId else { continue }
            if !ids.contains(artistID), !blocked.contains(artistID) {
                ids.append(artistID)
            }
        }
        return ids.compactMap { artistsByID[$0] }
    }

    func artistsMatching(_ query: String) -> [Artist] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return [] }
        return catalog.artists
            .filter { !blocked.contains($0.id) && $0.name.localizedCaseInsensitiveContains(needle) }
            .sorted { $0.name < $1.name }
    }

    func markArtistVisited(_ artist: Artist) {
        let ids = catalog.tracks
            .filter { $0.artistId == artist.id && $0.status == .approved }
            .map(\.id)
            .sorted()
        artistVisits[artist.id] = ids
        store.saveArtistVisits(artistVisits)
    }

    func artistHasNewTrack(_ artist: Artist) -> Bool {
        guard let seen = artistVisits[artist.id] else { return false }
        let current = Set(catalog.tracks.filter { $0.artistId == artist.id && $0.status == .approved }.map(\.id))
        return !current.subtracting(seen).isEmpty
    }

    private func recordDecision(track: Track, dug: Bool, extras: Bool) {
        let seconds = playback.currentTrackID == track.id ? playback.activeSeconds : 0
        crateDecisions.removeAll { $0.trackID == track.id && $0.extras == extras }
        crateDecisions.append(CrateDecision(trackID: track.id, dug: dug, listenSeconds: seconds, extras: extras))
        persistDecisions()
    }

    private func persistDecisions() {
        store.saveCrateDecisions(crateDecisions, day: dailySet?.dateKey ?? DayKey.make())
    }

    private func restoreFinishedCrateIfNeeded() {
        guard let dailySet, dailySet.recapSeen, !showRecap else { return }
        let ids = dailySet.activeIDs
        let decided = Set(crateDecisions.filter { $0.extras == dailySet.showingExtras }.map(\.trackID))
        guard !ids.isEmpty, ids.allSatisfy({ decided.contains($0) }) else { return }
        showRecap = true
        showCrateFinish = false
        showCrateOpen = false
    }

    func openReleaseLink(for track: Track) {
        playback.pause()
        analytics.log(AnalyticsName.releaseLinkOpened, properties: ["trackID": track.id])
    }

    private func persistProfile() {
        store.saveProfile(profile)
    }

    private func rankingInput(count: Int, excludingToday: Bool) -> RankingInput {
        var excludedTracks: Set<String> = []
        var excludedArtists: Set<String> = []
        if excludingToday, let dailySet {
            excludedTracks = Set(dailySet.trackIDs + dailySet.extraTrackIDs)
            excludedArtists = Set(excludedTracks.compactMap { tracksByID[$0]?.artistId })
        }
        return RankingInput(
            artists: catalog.artists,
            tracks: catalog.tracks,
            profile: profile,
            saved: saved,
            follows: follows,
            blocked: blocked,
            skipCounts: skipCounts,
            heard: heard,
            excludedTrackIDs: excludedTracks,
            excludedArtistIDs: excludedArtists,
            count: count,
            now: Date()
        )
    }

    private func recordFirstListen(for track: Track, reason: String) {
        guard !firstListenArtists.contains(track.artistId) else { return }
        firstListenArtists.insert(track.artistId)
        store.saveFirstListenArtists(firstListenArtists)
        analytics.log(AnalyticsName.firstListen, properties: [
            "artistID": track.artistId,
            "trackID": track.id,
            "reason": reason,
            "unreleased": track.unreleased ? "true" : "false"
        ])
    }

    private func markSavedRevisitIfNeeded(_ track: Track) {
        guard let index = saved.firstIndex(where: { $0.trackID == track.id }) else { return }
        let record = saved[index]
        let withinSevenDays = Date().timeIntervalSince(record.savedAt) <= 7 * 24 * 60 * 60
        let laterSession = Date().timeIntervalSince(record.savedAt) > 30
        if withinSevenDays && laterSession {
            saved[index].lastRevisitedAt = Date()
            store.saveSaved(saved)
            analytics.log(AnalyticsName.savedRevisit, properties: ["trackID": track.id])
        }
        if laterSession, usesRemoteCatalog {
            let playbackID = UUID().uuidString
            Task {
                try? await APIClient.shared.revisitDug(track.id, playbackID: playbackID)
            }
        }
    }

    private func recordSkipIfNeeded() {
        guard profile.canUseBehavioralSignals,
              let track = currentTrack,
              playback.activeSeconds < 4,
              playback.activeSeconds > 0.4 else { return }
        skipCounts[track.primaryGenre, default: 0] += 1
        store.saveSkipCounts(skipCounts)
    }

    private func applyLaunchOverrides() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-undugReset") {
            store.resetAll()
            profile = .empty
            saved = []
            follows = []
            blocked = []
            dailySet = nil
            skipCounts = [:]
            heard = [:]
            firstListenArtists = []
            submissions = []
            reports = []
            swipeHintSeen = false
            crateHistory = []
            digDays = []
            crateDecisions = []
            artistVisits = [:]
            earlyFindArtistIDs = []
            notificationsEnabled = false
            playAllActive = false
            playAllQueue = []
            catalogService.reloadFromDisk()
            catalog = (try? catalogService.loadCatalog()) ?? catalog
        }
        let demoArgs = ["-undugDemoListener", "-undugStudio", "-undugSkipCrateOpen", "-undugShowYou", "-undugShowSettings", "-undugPostSongFlow", "-undugSeedSaved", "-undugCropDemo", "-undugCoverStack", "-undugPhotoFit", "-undugReleaseCard", "-undugShowRecap", "-undugLastRecord", "-undugMidSwipe", "-undugForceCrateOpen"]
        if args.contains(where: { demoArgs.contains($0) }) {
            signedIn = true
        }
        if args.contains("-undugDemoListener") {
            signedIn = true
            usesRemoteCatalog = false
            profile = ListenerProfile(
                ageBand: .adult,
                favoriteGenres: [.rap, .rnb],
                favoriteArtistIDs: ["mira-vale", "lumen-grey"],
                behavioralPersonalizationEnabled: true,
                onboardingComplete: true,
                artistInviteUnlocked: false,
                reviewerUnlocked: false,
                artistIdentityID: nil,
                email: "demo@undug.app",
                username: "demo",
                role: "listener",
                displayName: "Demo",
                bio: "",
                photoFileName: ""
            )
            persistProfile()
            seedDemoHistoryIfNeeded()
        }
        if args.contains("-undugSeedSaved") {
            let seedIDs = [
                "mira-vale-porch-light-cipher",
                "lumen-grey-after-hours-key",
                "june-harbor-open-space",
                "copper-hour-unhurried",
                "night-orchard-afterclub",
                "paper-lantern-tape-hiss"
            ]
            saved = seedIDs.enumerated().map { index, id in
                SavedRecord(
                    trackID: id,
                    savedAt: Date().addingTimeInterval(-Double(index) * 4 * 24 * 60 * 60),
                    lastRevisitedAt: nil
                )
            }
            store.saveSaved(saved)
            follows.formUnion(["mira-vale", "lumen-grey", "june-harbor"])
            store.saveFollows(follows)
            for id in ["mira-vale", "june-harbor", "paper-lantern"] {
                earlyFindArtistIDs.insert(id)
            }
            store.saveEarlyFinds(earlyFindArtistIDs)
        }
        if let index = args.firstIndex(of: "-undugTab"), args.indices.contains(index + 1) {
            switch args[index + 1] {
            case "saved", "dug", "liked": selectedTab = .dug
            default: selectedTab = .today
            }
        }
        if let index = args.firstIndex(of: "-undugArtist"), args.indices.contains(index + 1) {
            pendingArtistID = args[index + 1]
        }
        if args.contains("-undugStudio") {
            signedIn = true
            profile.ageBand = .adult
            profile.onboardingComplete = true
            profile.artistInviteUnlocked = true
            profile.artistIdentityID = "vela-room"
            persistProfile()
            pendingStudio = true
            artistViewEnabled = true
            seedStudioStatsIfNeeded()
        }
        if args.contains("-undugShareCard") {
            pendingShareCard = true
        }
        if args.contains("-undugCropDemo") {
            signedIn = true
            profile.ageBand = .adult
            profile.onboardingComplete = true
            profile.artistInviteUnlocked = true
            profile.artistIdentityID = "vela-room"
            persistProfile()
            pendingCropDemo = true
            launchAnimationPending = false
            LaunchRuntime.finished = true
        }
    }

    private func rememberCrate(_ set: DailySet) {
        var history = crateHistory.filter { $0.dateKey != set.dateKey }
        history.append(CrateHistoryEntry(dateKey: set.dateKey, trackIDs: set.trackIDs + set.extraTrackIDs))
        history.sort { $0.dateKey > $1.dateKey }
        crateHistory = history
        store.saveCrateHistory(history)
    }

    private func recordDigDay() {
        digDays.insert(DayKey.make())
        store.saveDigDays(digDays)
    }

    private func seedDemoHistoryIfNeeded() {
        if digDays.isEmpty {
            let calendar = Calendar.current
            for offset in 1...5 {
                if let day = calendar.date(byAdding: .day, value: -offset, to: Date()) {
                    digDays.insert(DayKey.make(day))
                }
            }
            store.saveDigDays(digDays)
        }
        if crateHistory.filter({ $0.dateKey != DayKey.make() }).isEmpty {
            let ids = Array(catalog.tracks.prefix(8).map(\.id))
            let calendar = Calendar.current
            var history = crateHistory
            for offset in 1...4 {
                guard let day = calendar.date(byAdding: .day, value: -offset, to: Date()) else { continue }
                let key = DayKey.make(day)
                if history.contains(where: { $0.dateKey == key }) { continue }
                let rotated = Array(ids.dropFirst(offset) + ids.prefix(offset))
                history.append(CrateHistoryEntry(dateKey: key, trackIDs: rotated))
            }
            history.sort { $0.dateKey > $1.dateKey }
            crateHistory = history
            store.saveCrateHistory(history)
        }
    }

    private func seedRecapDecisionsIfNeeded(_ set: DailySet) {
        let extras = set.showingExtras
        let ids = set.activeIDs
        guard crateDecisions.filter({ $0.extras == extras }).isEmpty else { return }
        crateDecisions = ids.enumerated().map { index, id in
            let dug = index % 3 != 1
            let seconds = dug ? 12 : (index % 2 == 0 ? 1.2 : 6)
            if dug, let track = playableTrack(id: id), !isSaved(track) {
                saved.insert(SavedRecord(trackID: id, savedAt: Date(), lastRevisitedAt: nil), at: 0)
            }
            return CrateDecision(trackID: id, dug: dug, listenSeconds: seconds, extras: extras)
        }
        store.saveSaved(saved)
        persistDecisions()
    }

    private func seedArtistDotIfNeeded() {
        follows.insert("mira-vale")
        store.saveFollows(follows)
        let ids = catalog.tracks.filter { $0.artistId == "mira-vale" && $0.status == .approved }.map(\.id).sorted()
        if ids.count > 1 {
            artistVisits["mira-vale"] = Array(ids.dropLast())
            store.saveArtistVisits(artistVisits)
        }
        for artist in libraryArtists where artist.id != "mira-vale" {
            markArtistVisited(artist)
        }
    }

    private func seedStudioStatsIfNeeded() {
        guard analytics.events().isEmpty else { return }
        let tracks = catalog.tracks.filter { $0.artistId == "vela-room" }
        for (index, track) in tracks.enumerated() {
            for _ in 0..<(6 - index) {
                analytics.log(AnalyticsName.save, properties: ["trackID": track.id, "artistID": track.artistId])
            }
            for _ in 0..<(2 + index) {
                analytics.log(AnalyticsName.skip, properties: ["trackID": track.id, "artistID": track.artistId])
            }
            analytics.log(AnalyticsName.clipStarted, properties: ["trackID": track.id, "artistID": track.artistId])
        }
        for _ in 0..<4 {
            analytics.log(AnalyticsName.follow, properties: ["artistID": "vela-room"])
        }
    }

    private func applyPresentationOverrides() {
        let args = ProcessInfo.processInfo.arguments
        if args.contains("-undugSkipCrateOpen") {
            store.saveCrateOpenedDay(DayKey.make())
            showCrateOpen = false
        }
        if args.contains("-undugForceCrateOpen") {
            showCrateOpen = currentTrack != nil
        }
        if args.contains("-undugSkipLaunch") {
            launchAnimationPending = false
            LaunchRuntime.finished = true
        }
        #if DEBUG
        if args.contains("-undugGenrePreview") || args.contains("-undugArtistPreview") { profile.onboardingComplete = false }
        if args.contains("-undugPausedPlayer"), let track = currentTrack {
            playback.currentTrackID = track.id
        }
        #endif
        if args.contains("-undugShowRecap"), var dailySet {
            dailySet.currentIndex = dailySet.activeIDs.count
            dailySet.recapSeen = true
            self.dailySet = dailySet
            store.saveDailySet(dailySet)
            seedRecapDecisionsIfNeeded(dailySet)
            showRecap = true
            showCrateFinish = false
            showCrateOpen = false
        }
        if args.contains("-undugLastRecord"), var dailySet, !dailySet.activeIDs.isEmpty {
            dailySet.currentIndex = dailySet.activeIDs.count - 1
            dailySet.recapSeen = false
            self.dailySet = dailySet
            store.saveDailySet(dailySet)
            showRecap = false
            showCrateFinish = false
            showCrateOpen = false
            store.saveCrateOpenedDay(DayKey.make())
        }
        if args.contains("-undugSeedArtistDot") {
            seedArtistDotIfNeeded()
        }
        if args.contains("-undugMidSwipe") {
            demoMidSwipe = true
            showCrateOpen = false
            store.saveCrateOpenedDay(DayKey.make())
        }
        if args.contains("-undugShowYou") {
            selectedTab = .you
        }
        if args.contains("-undugCoverStack") {
            pinCrate(startingWith: "paper-lantern-tape-hiss")
            swipeHintSeen = true
            store.saveSwipeHintSeen(true)
        }
        if args.contains("-undugReleaseCard") || args.contains("-undugPhotoFit") {
            swipeHintSeen = true
            store.saveSwipeHintSeen(true)
        }
        if args.contains("-undugReleaseCard") {
            pinCrate(startingWith: "june-harbor-night-signal")
        }
        if let index = args.firstIndex(of: "-undugPhotoFit"), args.indices.contains(index + 1) {
            let trackID: String
            switch args[index + 1] {
            case "tall": trackID = "hana-ito-north-window"
            case "wide": trackID = "sol-rivera-roof-light"
            case "offcenter": trackID = "ellis-ward-side-door"
            case "tiny": trackID = "priya-shah-small-print"
            default: trackID = "nia-calder-close-harmony"
            }
            pinCrate(startingWith: trackID)
        }
    }

    private func pinCrate(startingWith trackID: String) {
        guard playableTrack(id: trackID) != nil else { return }
        var ids = [trackID]
        for track in catalog.tracks where track.id != trackID {
            guard playableTrack(id: track.id) != nil else { continue }
            ids.append(track.id)
            if ids.count == 3 { break }
        }
        let set = DailySet(
            dateKey: DayKey.make(),
            trackIDs: ids,
            extraTrackIDs: [],
            currentIndex: 0,
            showingExtras: false,
            recapSeen: false
        )
        dailySet = set
        store.saveDailySet(set)
        showCrateOpen = false
        showRecap = false
        showCrateFinish = false
        store.saveCrateOpenedDay(DayKey.make())
        crateDecisions = []
        persistDecisions()
    }

    private func skipUnplayableCurrentTrack() {
        guard var dailySet else { return }
        while dailySet.activeIndex < dailySet.activeIDs.count,
              playableTrack(id: dailySet.activeIDs[dailySet.activeIndex]) == nil {
            let trackID = dailySet.activeIDs[dailySet.activeIndex]
            if dailySet.showingExtras {
                dailySet.extraCurrentIndex += 1
            } else {
                dailySet.currentIndex += 1
            }
            if usesRemoteCatalog {
                pendingRemoteDecisions.append(QueuedDecision(trackID: trackID, dug: false, listenSeconds: 0, requestID: UUID().uuidString, batchID: dailySet.showingExtras ? dailySet.extraBatchID : nil, expectedIndex: dailySet.activeIndex - 1, unavailable: true))
            }
        }
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        if usesRemoteCatalog, !pendingRemoteDecisions.isEmpty {
            Task { await flushRemoteDecisions() }
        }
    }

    func signUp(email: String, username: String, password: String, ageConfirmed: Bool, role: String, code: String, invite: String) async {
        lastError = nil
        guard ageConfirmed else {
            lastError = "Confirm you are 18 or older and agree to the Terms and Privacy Policy."
            return
        }
        do {
            let response = try await APIClient.shared.signup(email: email, username: username, password: password, role: role, code: code, invite: invite)
            APIClient.memoryToken = response.token
            KeychainStore.saveToken(response.token)
            applyAuth(response.user)
            await reconcileFromServer()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func logIn(email: String, password: String) async {
        lastError = nil
        do {
            let response = try await APIClient.shared.login(email: email, password: password)
            APIClient.memoryToken = response.token
            KeychainStore.saveToken(response.token)
            applyAuth(response.user)
            await restoreSession()
        } catch {
            lastError = error.localizedDescription
        }
    }

    func requestPasswordReset(email: String) async {
        lastError = nil
        do {
            try await APIClient.shared.requestReset(email: email)
            lastError = "If that email has an account, a reset request was recorded."
        } catch {
            lastError = error.localizedDescription
        }
    }

    func logOut() {
        refreshVersion += 1
        UserDefaults.standard.removeObject(forKey: "lastCatalog")
        resetPilot()
        remoteClipURLs = [:]
        remoteArtworkURLs = [:]
        catalog = CatalogFile(artists: [], tracks: [])
        KeychainStore.clearToken()
        APIClient.memoryToken = nil
        currentUser = nil
        signedIn = false
        usesRemoteCatalog = false
        profile = .empty
        persistProfile()
        serverStreak = nil
        playback.stop(resetProgress: true)
    }

    func deleteAccount() async throws {
        try await APIClient.shared.deleteAccount()
        logOut()
    }

    private func restoreSession() async {
        await reconcileFromServer()
    }

    func reconcileFromServer(forceCrate: Bool = true) async {
        guard usesRemoteCatalog || KeychainStore.loadToken() != nil else { return }
        refreshVersion += 1
        let version = refreshVersion
        do {
            try? await APIClient.shared.updateProfile(["timezone": TimeZone.current.identifier])
            let state = try await APIClient.shared.state()
            guard version == refreshVersion, usesRemoteCatalog, currentUser == nil || currentUser?.id == state.user.id else { return }
            let restoring = currentUser == nil
            applyAuth(state.user)
            if restoring, let data = UserDefaults.standard.data(forKey: "pending.queues." + state.user.id),
               let queue = try? JSONDecoder().decode([QueuedDecision].self, from: data), !queue.isEmpty {
                pendingRemoteDecisions = queue
                Task { await flushRemoteDecisions() }
            }
            profile.favoriteGenres = state.profile.favoriteGenres.compactMap(Genre.parse)
            profile.favoriteArtistIDs = state.profile.favoriteArtistIds
            profile.behavioralPersonalizationEnabled = state.profile.personalization
            profile.onboardingComplete = state.profile.onboardingComplete
            if profile.onboardingComplete { UserDefaults.standard.removeObject(forKey: "taste." + state.user.id) }
            profile.artistIdentityID = state.artistId
            profile.artistInviteUnlocked = state.user.role == "artist" || state.user.role == "admin"
            profile.displayName = state.profile.displayName ?? ""
            profile.bio = state.profile.bio ?? ""
            let photo = ((state.profile.photoKey ?? "") as NSString).lastPathComponent
            await RemoteMediaCache.ensureArtwork(named: photo, remote: state.profile.photoURL)
            if profile.photoFileName != photo, !profile.photoFileName.isEmpty {
                try? FileManager.default.removeItem(at: RemoteMediaCache.localClipURL(named: profile.photoFileName))
            }
            profile.photoFileName = photo
            notificationsEnabled = state.profile.notificationsEnabled
            store.saveNotificationsEnabled(notificationsEnabled)
            artistViewEnabled = state.user.role == "artist" || state.user.role == "admin"
            persistProfile()
            saved = state.saved
            store.saveSaved(saved)
            follows = Set(state.follows)
            store.saveFollows(follows)
            blocked = Set(state.blocks)
            store.saveBlocked(blocked)
            crateHistory = state.history
            store.saveCrateHistory(crateHistory)
            serverStreak = state.streak
            await refreshRemoteCatalog()
            await refreshArtistWorkspace()
            guard version == refreshVersion else { return }
            if forceCrate, !crateGestureActive, pendingRemoteDecisions.isEmpty, !crateSyncing {
                if let crate = state.crate {
                    applyRemoteCrate(crate, preserveLocalProgress: true)
                    if let batch = state.extras?.last {
                        applyRemoteExtras(batch, preserveLocalProgress: true)
                    }
                    showCrateOpen = !crate.opened && !crate.trackIDs.isEmpty && crate.currentIndex == 0
                    applyFinishedCratePresentation()
                } else if state.profile.onboardingComplete {
                    await refreshRemoteCrate(force: true)
                }
            }
        } catch APIError.unauthorized {
            if version == refreshVersion { logOut(); lastError = "Sign in again to continue." }
        } catch {
            lastError = error.localizedDescription
        }
    }

    var isArtistAccount: Bool {
        currentUser?.role == "artist" || currentUser?.role == "admin" || profile.role == "artist"
    }

    var isReviewerAccount: Bool {
        currentUser?.role == "reviewer" || currentUser?.role == "admin"
    }

    var crateIsFinished: Bool {
        guard let dailySet, !dailySet.trackIDs.isEmpty else { return false }
        if dailySet.showingExtras {
            return dailySet.extraCurrentIndex >= dailySet.extraTrackIDs.count
        }
        return dailySet.currentIndex >= dailySet.trackIDs.count
    }

    private func applyFinishedCratePresentation() {
        if crateIsFinished {
            showCrateOpen = false
            if !showCrateFinish {
                showRecap = true
            }
        } else {
            showRecap = false
            showCrateFinish = false
        }
    }

    func refreshArtistWorkspace() async {
        guard isArtistAccount else { return }
        if let remote = try? await APIClient.shared.submissions() {
            submissions = remote
        }
        if let artistID = profile.artistIdentityID, let stats = try? await APIClient.shared.artistStats(artistID) {
            artistStatsCache[artistID] = stats
        }
    }

    func completeArtistSetup(name: String, city: String, bio: String, genres: [Genre], links: String, photo: Data?) async -> String? {
        do {
            try await APIClient.shared.updateArtistProfile(city: city, bio: bio, name: name, links: links, genres: genres.map(\.rawValue))
            if let photo {
                try await APIClient.shared.uploadArtistPhoto(photo)
            }
            try await APIClient.shared.updateProfile(["onboardingComplete": true, "displayName": name, "bio": bio])
            profile.onboardingComplete = true
            persistProfile()
            await reconcileFromServer()
            return nil
        } catch {
            return error.localizedDescription
        }
    }

    func skipArtistSetup() async {
        try? await APIClient.shared.updateProfile(["onboardingComplete": true])
        profile.onboardingComplete = true
        persistProfile()
    }

    private func applyAuth(_ user: APIUser) {
        currentUser = user
        signedIn = true
        usesRemoteCatalog = true
        profile.email = user.email
        profile.username = user.username
        profile.role = user.role
        profile.ageBand = .adult
        persistProfile()
    }

    func refreshRemoteCatalog() async {
        do {
            let owner = currentUser?.id
            let remote = try await APIClient.shared.catalog()
            guard owner == currentUser?.id, usesRemoteCatalog else { return }
            let retained = Set(remote.artists.map { ($0.artwork as NSString).lastPathComponent }
                + remote.tracks.map { ($0.clip as NSString).lastPathComponent }
                + remote.tracks.compactMap { $0.coverArt.map { ($0 as NSString).lastPathComponent } })
            let previousIDs = Set(catalog.tracks.map(\.id))
            let previous = Set(catalog.artists.map(\.artwork) + catalog.tracks.map(\.clip) + catalog.tracks.compactMap(\.coverArt))
            for name in previous.subtracting(retained) where !name.isEmpty && UUID(uuidString: (name as NSString).deletingPathExtension) != nil {
                try? FileManager.default.removeItem(at: RemoteMediaCache.localClipURL(named: name))
            }
            remoteClipURLs = Dictionary(uniqueKeysWithValues: remote.tracks.compactMap { track in
                guard let url = track.clipURL else { return nil }
                return (track.id, url)
            })
            remoteArtworkURLs = Dictionary(uniqueKeysWithValues: remote.artists.compactMap { artist in
                guard let url = artist.artworkURL else { return nil }
                return (artist.artwork, url)
            })
            catalog = CatalogFile(
                artists: remote.artists.map {
                    Artist(id: $0.id, name: $0.name, city: $0.city, bio: $0.bio, genres: $0.genres, weeklyListeners: $0.weeklyListeners, verified: $0.verified, artwork: ($0.artwork as NSString).lastPathComponent, links: $0.links, backgroundURL: $0.backgroundURL)
                },
                tracks: remote.tracks.map {
                    Track(
                        id: $0.id,
                        artistId: $0.artistId,
                        title: $0.title,
                        primaryGenre: $0.primaryGenre,
                        secondaryGenre: $0.secondaryGenre,
                        descriptors: $0.descriptors,
                        explicit: $0.explicit,
                        unreleased: $0.unreleased,
                        plannedReleaseDate: $0.plannedReleaseDate,
                        releaseURL: $0.releaseURL,
                        clip: ($0.clip as NSString).lastPathComponent,
                        durationSeconds: $0.durationSeconds,
                        status: TrackStatus(rawValue: $0.status) ?? .approved,
                        territories: $0.territories,
                        coverArt: $0.coverArt.map { ($0 as NSString).lastPathComponent },
                        excerptStartSeconds: $0.excerptStartSeconds ?? 0
                    )
                }
            )
            if let id = playback.currentTrackID, playableTrack(id: id) == nil, previousIDs.contains(id) {
                playback.stop(resetProgress: true)
                syncPlaybackState()
            }
            for artist in remote.artists {
                await RemoteMediaCache.ensureArtwork(named: (artist.artwork as NSString).lastPathComponent, remote: artist.artworkURL)
            }
            for track in remote.tracks {
                if let cover = track.coverArt {
                    await RemoteMediaCache.ensureArtwork(named: (cover as NSString).lastPathComponent, remote: track.coverURL)
                }

            }
            if usesRemoteCatalog {
                cacheDay()
            } else {
                if let savedRemote = try? await APIClient.shared.dug() { saved = savedRemote; store.saveSaved(saved) }
                if let followRemote = try? await APIClient.shared.follows() { follows = Set(followRemote); store.saveFollows(follows) }
                if let blockRemote = try? await APIClient.shared.blocks() { blocked = Set(blockRemote); store.saveBlocked(blocked) }
                if let history = try? await APIClient.shared.crateHistory() { crateHistory = history; store.saveCrateHistory(history) }
            }
        } catch {
            lastError = error.localizedDescription
        }
    }

    private struct CachedDay: Codable {
        let owner: String
        let date: String
        let catalog: CatalogFile
    }

    private func cacheDay() {
        guard let owner = currentUser?.email, let day = dailySet else { return }
        let ids = Set(day.trackIDs + day.extraTrackIDs)
        let tracks = catalog.tracks.filter { ids.contains($0.id) }
        guard !tracks.isEmpty else {
            if ids.isEmpty { UserDefaults.standard.removeObject(forKey: "lastCatalog") }
            return
        }
        let artistIDs = Set(tracks.map(\.artistId))
        let artists = catalog.artists.filter { artistIDs.contains($0.id) }.map { artist in
            var copy = artist
            copy.backgroundURL = nil
            return copy
        }
        let snapshot = CachedDay(owner: owner, date: day.dateKey, catalog: CatalogFile(artists: artists, tracks: tracks))
        UserDefaults.standard.set(try? JSONEncoder().encode(snapshot), forKey: "lastCatalog")
    }

    func refreshRemoteCrate(force: Bool) async {
        do {
            let crate = try await APIClient.shared.crateToday()
            applyRemoteCrate(crate)
            if let extras = try? await APIClient.shared.extrasToday(), let latest = extras.last {
                applyRemoteExtras(latest, preserveLocalProgress: dailySet?.showingExtras == true)
            }
            showCrateOpen = !crate.opened && !crate.trackIDs.isEmpty && crate.currentIndex == 0
            applyFinishedCratePresentation()
        } catch {
            lastError = error.localizedDescription
        }
    }

    var requestingBonus = false
    var bonusError: String?
    func requestExtras() async {
        guard usesRemoteCatalog, !requestingBonus, dailySet?.extraBatchID == nil, crateIsFinished else { return }
        requestingBonus = true
        defer { requestingBonus = false }
        bonusError = nil
        let deadline = Date().addingTimeInterval(5)
        Task { await flushRemoteDecisions() }
        while !pendingRemoteDecisions.isEmpty || crateSyncing {
            if Date() > deadline || Task.isCancelled {
                bonusError = "Still syncing your picks. Try again in a moment."
                return
            }
            try? await Task.sleep(nanoseconds: 50_000_000)
        }
        do {
            let batch = try await APIClient.shared.extras(requestID: UUID().uuidString, count: 4)
            applyRemoteExtras(batch, preserveLocalProgress: false)
            showRecap = false
            showCrateFinish = false
            if let track = currentTrack { play(track) }
        } catch {
            bonusError = error.localizedDescription
        }
    }

    private func applyRemoteExtras(_ batch: ExtraBatchResponse, preserveLocalProgress: Bool) {
        guard var dailySet, dailySet.dateKey == batch.dateKey else { return }
        if preserveLocalProgress, dailySet.extraBatchID == batch.batchId, dailySet.extraTrackIDs == batch.trackIDs, dailySet.extraCurrentIndex > batch.currentIndex {
            return
        }
        dailySet.extraTrackIDs = batch.trackIDs
        dailySet.extraBatchID = batch.batchId
        dailySet.extraCurrentIndex = min(batch.currentIndex, batch.trackIDs.count)
        dailySet.showingExtras = !batch.trackIDs.isEmpty
        dailySet.recapSeen = dailySet.extraCurrentIndex >= batch.trackIDs.count
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        cacheDay()
        crateDecisions.removeAll { $0.extras }
        crateDecisions.append(contentsOf: (batch.decisions ?? []).map {
            CrateDecision(trackID: $0.trackID, dug: $0.action == "dig", listenSeconds: $0.listenSeconds, extras: true)
        })
        persistDecisions()
    }

    private func applyRemoteCrate(_ crate: CrateResponse, preserveLocalProgress: Bool = false) {
        if preserveLocalProgress, let dailySet, dailySet.dateKey == crate.dateKey, dailySet.trackIDs == crate.trackIDs, dailySet.currentIndex > crate.currentIndex {
            return
        }
        let set = DailySet(
            dateKey: crate.dateKey,
            trackIDs: crate.trackIDs,
            extraTrackIDs: dailySet?.dateKey == crate.dateKey ? (dailySet?.extraTrackIDs ?? []) : [],
            currentIndex: min(crate.currentIndex, crate.trackIDs.count),
            extraCurrentIndex: dailySet?.dateKey == crate.dateKey ? (dailySet?.extraCurrentIndex ?? 0) : 0,
            extraBatchID: dailySet?.dateKey == crate.dateKey ? dailySet?.extraBatchID : nil,
            showingExtras: dailySet?.dateKey == crate.dateKey ? (dailySet?.showingExtras ?? false) : false,
            recapSeen: crate.recapSeen
        )
        let bonus = dailySet?.dateKey == crate.dateKey ? crateDecisions.filter { $0.extras } : []
        dailySet = set
        store.saveDailySet(set)
        rememberCrate(set)
        crateDayKey = crate.dateKey
        cacheDay()
        crateDecisions = (crate.decisions ?? []).map {
            CrateDecision(trackID: $0.trackID, dug: $0.action == "dig", listenSeconds: $0.listenSeconds, extras: false)
        }
        crateDecisions.append(contentsOf: bonus)
        persistDecisions()
        if crate.opened {
            store.saveCrateOpenedDay(crate.dateKey)
        }
    }

    private func scheduleCrateReminder(_ enabled: Bool) {
        let center = UNUserNotificationCenter.current()
        center.removePendingNotificationRequests(withIdentifiers: ["undug.crate.ready"])
        guard enabled else { return }
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in
            guard granted else { return }
            var date = DateComponents()
            date.hour = 9
            date.minute = 0
            let content = UNMutableNotificationContent()
            content.title = "Your crate is ready"
            content.body = "Today’s undug crate is waiting."
            content.sound = .default
            let trigger = UNCalendarNotificationTrigger(dateMatching: date, repeats: true)
            let request = UNNotificationRequest(identifier: "undug.crate.ready", content: content, trigger: trigger)
            center.add(request)
        }
    }
}

enum AppTab: Hashable {
    case today
    case dug
    case you
    case post
}

/// Survives AppModel recreation during the first cold launch so the wordmark does not restart.
enum LaunchRuntime {
    static var startedAt: Date?
    static var skipAt: Date?
    static var presented = false
    static var landed = false
    static var finished = false
}
