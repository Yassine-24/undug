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
    var selectedTab: AppTab = .today
    var pendingArtistID: String?
    var lastError: String?
    var playbackIsPlaying = false
    var playbackProgress = 0.0
    var playbackTrackID: String?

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
        self.catalog = (try? catalogService.loadCatalog()) ?? CatalogFile(artists: [], tracks: [])
        applyLaunchOverrides()
        refreshDailySetIfNeeded()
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

    var remainingSupplyNote: String? {
        let remaining = RankingEngine.suitableTracks(rankingInput(count: 20, excludingToday: true)).count
        if remaining == 0 {
            return "Today’s crate is thin. Replay Saved while the next set is prepared."
        }
        return nil
    }

    func artist(for track: Track) -> Artist? {
        artistsByID[track.artistId]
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
        sessionSavedIDs = []
        sessionFollowedIDs = []
        showRecap = picks.isEmpty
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
        showRecap = extras.isEmpty
        analytics.log(AnalyticsName.morePicks, properties: ["count": "\(extras.count)"])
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
            showRecap = true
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
        playback.play(track: track, url: catalogService.clipURL(for: track))
        syncPlaybackState()
        listenStartedAt = Date()
        heard[track.id] = Date()
        store.saveHeardTrackIDs(heard)
        analytics.log(AnalyticsName.clipStarted, properties: [
            "trackID": track.id,
            "artistID": track.artistId,
            "unreleased": track.unreleased ? "true" : "false"
        ])
        markSavedRevisitIfNeeded(track)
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
    }

    func toggleSave(_ track: Track) {
        if let index = saved.firstIndex(where: { $0.trackID == track.id }) {
            saved.remove(at: index)
            analytics.log(AnalyticsName.unsave, properties: ["trackID": track.id])
        } else {
            saved.insert(SavedRecord(trackID: track.id, savedAt: Date(), lastRevisitedAt: nil), at: 0)
            sessionSavedIDs.insert(track.id)
            analytics.log(AnalyticsName.save, properties: ["trackID": track.id, "artistID": track.artistId])
            recordFirstListen(for: track, reason: "save")
            Haptics.success()
        }
        store.saveSaved(saved)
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
        catalog = (try? catalogService.loadCatalog()) ?? catalog
        showRecap = false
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
        }
        if args.contains("-undugSeedSaved") {
            let seedIDs = ["mira-vale-porch-light-cipher", "lumen-grey-after-hours-key", "june-harbor-open-space"]
            saved = seedIDs.map { SavedRecord(trackID: $0, savedAt: Date().addingTimeInterval(-3600), lastRevisitedAt: nil) }
            store.saveSaved(saved)
        }
        if let index = args.firstIndex(of: "-undugTab"), args.indices.contains(index + 1) {
            switch args[index + 1] {
            case "saved": selectedTab = .saved
            default: selectedTab = .today
            }
        }
        if let index = args.firstIndex(of: "-undugArtist"), args.indices.contains(index + 1) {
            pendingArtistID = args[index + 1]
        }
    }
}

enum AppTab: Hashable {
    case today
    case saved
}
