import Foundation
import Observation
import SwiftUI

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
    var artistVisits: [String: [String]] = [:]
    var earlyFindArtistIDs: Set<String> = []
    var notificationsEnabled = false
    var pendingYou = false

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
        self.catalog = (try? catalogService.loadCatalog()) ?? CatalogFile(artists: [], tracks: [])
        playback.onClipFinished = { [weak self] in
            self?.handleClipFinished()
        }
        NowPlayingCenter.shared.configure(
            play: { [weak self] in self?.resumeFromRemote() },
            pause: { [weak self] in self?.pauseFromRemote() },
            toggle: { [weak self] in self?.togglePlayback() }
        )
        applyLaunchOverrides()
        refreshDailySetIfNeeded()
        applyPresentationOverrides()
        restoreFinishedCrateIfNeeded()
    }

    var shouldShowSwipeHint: Bool {
        !swipeHintSeen && (dailySet?.currentIndex ?? 0) == 0 && dailySet?.showingExtras != true
    }

    var diggingStreak: Int {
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
        guard ids.indices.contains(dailySet.currentIndex) else { return nil }
        return playableTrack(id: ids[dailySet.currentIndex])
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
        return max(0, dailySet.activeIDs.count - dailySet.currentIndex)
    }

    var crateStack: [Track] {
        guard let dailySet else { return [] }
        let ids = dailySet.activeIDs
        guard dailySet.currentIndex < ids.count else { return [] }
        return ids[dailySet.currentIndex...].prefix(3).compactMap(playableTrack)
    }

    var dugThisMonthCount: Int {
        let calendar = Calendar.current
        return saved.filter { calendar.isDate($0.savedAt, equalTo: Date(), toGranularity: .month) }.count
    }

    var finishedCrateCount: Int {
        guard let dailySet else { return 0 }
        return dailySet.showingExtras ? dailySet.extraTrackIDs.count : dailySet.trackIDs.count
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

    func completeOnboarding(age: AgeBand, genres: [Genre], artists: [String], personalization: Bool) {
        profile.ageBand = age
        profile.favoriteGenres = genres
        profile.favoriteArtistIDs = artists
        if age == .teen {
            profile.behavioralPersonalizationEnabled = personalization
        } else if age == .adult {
            profile.behavioralPersonalizationEnabled = personalization
        } else {
            profile.behavioralPersonalizationEnabled = false
        }
        profile.onboardingComplete = age.canListen
        persistProfile()
        analytics.log(AnalyticsName.onboardingCompleted, properties: [
            "ageBand": age.rawValue,
            "genres": genres.map(\.rawValue).joined(separator: ","),
            "personalization": profile.behavioralPersonalizationEnabled ? "on" : "off"
        ])
        refreshDailySetIfNeeded(force: true)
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

    func requestMorePicks() {
        guard var dailySet else { return }
        let excludedArtists = Set((dailySet.trackIDs + dailySet.extraTrackIDs).compactMap { tracksByID[$0]?.artistId })
        let excludedTracks = Set(dailySet.trackIDs + dailySet.extraTrackIDs)
        var input = rankingInput(count: 5, excludingToday: true)
        input.excludedArtistIDs = excludedArtists
        input.excludedTrackIDs = excludedTracks
        let available = RankingEngine.suitableTracks(input)
        let count = RankingEngine.extraCount(availableArtists: available.count)
        input.count = count
        let extras = RankingEngine.build(input)
        dailySet.extraTrackIDs = extras.map(\.id)
        dailySet.showingExtras = !extras.isEmpty
        dailySet.currentIndex = 0
        dailySet.recapSeen = true
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        rememberCrate(dailySet)
        showRecap = extras.isEmpty
        showCrateFinish = false
        lastCrateAction = nil
        analytics.log(AnalyticsName.morePicks, properties: ["count": "\(extras.count)"])
        if let track = currentTrack {
            play(track)
        }
    }

    func preloadCurrentClip() {
        guard let track = currentTrack else { return }
        playback.preload(track: track, url: catalogService.clipURL(for: track))
        preloadUpcomingClips()
    }

    func preloadUpcomingClips() {
        let upcoming = Array(crateStack.dropFirst().prefix(2))
        for track in upcoming {
            playback.preload(track: track, url: catalogService.clipURL(for: track))
        }
        if playAllActive, let nextID = playAllQueue.first, let track = playableTrack(id: nextID) {
            playback.preload(track: track, url: catalogService.clipURL(for: track))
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
            index: dailySet.currentIndex,
            showingExtras: dailySet.showingExtras,
            dug: true,
            addedDug: added
        )
        Haptics.light()
        advanceCrate()
    }

    func skipCurrent() {
        guard let track = currentTrack, let dailySet else { return }
        recordSkipIfNeeded()
        recordDecision(track: track, dug: false, extras: dailySet.showingExtras)
        lastCrateAction = CrateAction(
            trackID: track.id,
            index: dailySet.currentIndex,
            showingExtras: dailySet.showingExtras,
            dug: false,
            addedDug: false
        )
        analytics.log(AnalyticsName.skip, properties: ["trackID": track.id, "artistID": track.artistId])
        Haptics.light()
        advanceCrate()
    }

    func undoLastCrateAction() {
        guard let action = lastCrateAction, var dailySet else { return }
        dailySet.showingExtras = action.showingExtras
        dailySet.currentIndex = action.index
        dailySet.recapSeen = false
        self.dailySet = dailySet
        store.saveDailySet(dailySet)
        showRecap = false
        showCrateFinish = false
        crateDecisions.removeAll { $0.trackID == action.trackID && $0.extras == action.showingExtras }
        persistDecisions()
        if action.addedDug, let track = tracksByID[action.trackID] {
            undug(track)
        }
        lastCrateAction = nil
        if let track = currentTrack {
            play(track)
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
        let next = dailySet.currentIndex + 1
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
        dailySet.currentIndex = next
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
        playback.play(track: track, url: catalogService.clipURL(for: track))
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
        playback.play(track: track, url: catalogService.clipURL(for: track))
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
        if playback.currentTrackID == nil || playback.failed, let track = currentTrack {
            play(track)
        } else {
            playback.toggle()
        }
        syncPlaybackState()
    }

    func tickListenProgress() {
        syncPlaybackState()
        guard let trackID = playback.currentTrackID,
              let track = tracksByID[trackID] else { return }
        if playback.activeSeconds >= 10 {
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
        playback.play(track: track, url: catalogService.clipURL(for: track))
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
    }

    func block(_ artist: Artist) {
        blocked.insert(artist.id)
        store.saveBlocked(blocked)
        follows.remove(artist.id)
        store.saveFollows(follows)
        analytics.log(AnalyticsName.artistBlocked, properties: ["artistID": artist.id])
        refreshDailySetIfNeeded(force: true)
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

    func unlockArtist(code: String) -> Bool {
        guard profile.ageBand?.canUpload == true else { return false }
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normalized == "UNDUG-ARTIST" else { return false }
        profile.artistInviteUnlocked = true
        profile.artistIdentityID = profile.artistIdentityID ?? "vela-room"
        persistProfile()
        return true
    }

    func unlockReviewer(code: String) -> Bool {
        let normalized = code.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard normalized == "UNDUG-REVIEW" else { return false }
        profile.reviewerUnlocked = true
        persistProfile()
        return true
    }

    func submitClip(_ submission: Submission) {
        try? catalogService.submit(submission)
        submissions = catalogService.submissions()
        analytics.log(AnalyticsName.submissionCreated, properties: ["id": submission.id])
    }

    func withdrawSubmission(_ submission: Submission) {
        var copy = submission
        copy.status = .withdrawn
        try? catalogService.updateSubmission(copy)
        submissions = catalogService.submissions()
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        refreshDailySetIfNeeded(force: true)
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
        refreshDailySetIfNeeded(force: true)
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
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        notificationsEnabled = enabled
        store.saveNotificationsEnabled(enabled)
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
        guard launchAnimationPending, launchStartedAt == nil else { return }
        launchStartedAt = Date()
    }

    func skipLaunchAnimation() {
        guard launchAnimationPending else { return }
        if launchStartedAt == nil { launchStartedAt = Date() }
        if launchSkipAt == nil { launchSkipAt = Date() }
    }

    func launchElapsed(at date: Date = Date()) -> TimeInterval {
        guard let launchStartedAt else { return 0 }
        return max(0, date.timeIntervalSince(launchStartedAt))
    }

    func presentLaunchWordmark() {
        launchWordmarkPresented = true
    }

    func landLaunchWordmark() {
        launchWordmarkAtHeader = true
    }

    func finishLaunchAnimation() {
        launchAnimationPending = false
        launchWordmarkPresented = false
        launchWordmarkAtHeader = false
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
        if let index = crateDecisions.firstIndex(where: { $0.trackID == track.id && $0.extras == (dailySet?.showingExtras ?? false) }) {
            crateDecisions[index].dug = true
            persistDecisions()
        }
        Haptics.success()
    }

    func recapDecisions(dug: Bool) -> [CrateDecision] {
        let extras = dailySet?.showingExtras ?? false
        if dug { return CrateRecapLogic.dug(crateDecisions, extras: extras) }
        return CrateRecapLogic.skipped(crateDecisions, extras: extras)
    }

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
        if args.contains("-undugDemoListener") {
            profile = ListenerProfile(
                ageBand: .adult,
                favoriteGenres: [.rap, .rnb],
                favoriteArtistIDs: ["mira-vale", "lumen-grey"],
                behavioralPersonalizationEnabled: true,
                onboardingComplete: true,
                artistInviteUnlocked: false,
                reviewerUnlocked: false,
                artistIdentityID: nil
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
            profile.ageBand = .adult
            profile.onboardingComplete = true
            profile.artistInviteUnlocked = true
            profile.artistIdentityID = "vela-room"
            persistProfile()
            pendingStudio = true
            seedStudioStatsIfNeeded()
        }
        if args.contains("-undugShareCard") {
            pendingShareCard = true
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
        }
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
            pendingYou = true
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
}

enum AppTab: Hashable {
    case today
    case dug
}
