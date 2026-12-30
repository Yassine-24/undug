import Foundation

final class LocalStore {
    private let defaults = UserDefaults.standard
    private let encoder = JSONEncoder()
    private let decoder = JSONDecoder()

    private enum Key {
        static let profile = "undug.profile"
        static let saved = "undug.saved"
        static let follows = "undug.follows"
        static let blocked = "undug.blocked"
        static let daily = "undug.daily"
        static let listens = "undug.listens"
        static let skips = "undug.skips"
        static let submissions = "undug.submissions"
        static let reports = "undug.reports"
        static let hidden = "undug.hidden"
        static let publishedTracks = "undug.publishedTracks"
        static let publishedArtists = "undug.publishedArtists"
        static let analytics = "undug.analytics"
        static let firstListens = "undug.firstListens"
        static let heard = "undug.heard"
        static let crateOpened = "undug.crateOpened"
        static let swipeHint = "undug.swipeHintSeen"
        static let crateHistory = "undug.crateHistory"
        static let digDays = "undug.digDays"
        static let crateDecisions = "undug.crateDecisions"
        static let crateDecisionDay = "undug.crateDecisionDay"
        static let artistVisits = "undug.artistVisits"
        static let earlyFinds = "undug.earlyFinds"
        static let notifications = "undug.notifications"
        static let lastCrateAction = "undug.lastCrateAction"
        static let artistView = "undug.artistView"
    }

    func loadProfile() -> ListenerProfile {
        decode(ListenerProfile.self, key: Key.profile) ?? .empty
    }

    func saveProfile(_ profile: ListenerProfile) {
        encode(profile, key: Key.profile)
    }

    func loadSaved() -> [SavedRecord] {
        decode([SavedRecord].self, key: Key.saved) ?? []
    }

    func saveSaved(_ records: [SavedRecord]) {
        encode(records, key: Key.saved)
    }

    func loadFollows() -> Set<String> {
        Set(decode([String].self, key: Key.follows) ?? [])
    }

    func saveFollows(_ ids: Set<String>) {
        encode(Array(ids), key: Key.follows)
    }

    func loadBlocked() -> Set<String> {
        Set(decode([String].self, key: Key.blocked) ?? [])
    }

    func saveBlocked(_ ids: Set<String>) {
        encode(Array(ids), key: Key.blocked)
    }

    func loadDailySet() -> DailySet? {
        decode(DailySet.self, key: Key.daily)
    }

    func saveDailySet(_ set: DailySet) {
        encode(set, key: Key.daily)
    }

    func loadListens() -> [ListenEvent] {
        decode([ListenEvent].self, key: Key.listens) ?? []
    }

    func saveListens(_ events: [ListenEvent]) {
        encode(events, key: Key.listens)
    }

    func loadSkipCounts() -> [String: Int] {
        decode([String: Int].self, key: Key.skips) ?? [:]
    }

    func saveSkipCounts(_ counts: [String: Int]) {
        encode(counts, key: Key.skips)
    }

    func loadSubmissions() -> [Submission] {
        decode([Submission].self, key: Key.submissions) ?? []
    }

    func saveSubmissions(_ items: [Submission]) {
        encode(items, key: Key.submissions)
    }

    func loadReports() -> [ContentReport] {
        decode([ContentReport].self, key: Key.reports) ?? []
    }

    func saveReports(_ items: [ContentReport]) {
        encode(items, key: Key.reports)
    }

    func loadHiddenTrackIDs() -> Set<String> {
        Set(decode([String].self, key: Key.hidden) ?? [])
    }

    func saveHiddenTrackIDs(_ ids: Set<String>) {
        encode(Array(ids), key: Key.hidden)
    }

    func loadPublishedTracks() -> [Track] {
        decode([Track].self, key: Key.publishedTracks) ?? []
    }

    func savePublishedTracks(_ tracks: [Track]) {
        encode(tracks, key: Key.publishedTracks)
    }

    func loadPublishedArtists() -> [Artist] {
        decode([Artist].self, key: Key.publishedArtists) ?? []
    }

    func savePublishedArtists(_ artists: [Artist]) {
        encode(artists, key: Key.publishedArtists)
    }

    func loadAnalytics() -> [AnalyticsEvent] {
        decode([AnalyticsEvent].self, key: Key.analytics) ?? []
    }

    func saveAnalytics(_ events: [AnalyticsEvent]) {
        encode(events, key: Key.analytics)
    }

    func loadFirstListenArtists() -> Set<String> {
        Set(decode([String].self, key: Key.firstListens) ?? [])
    }

    func saveFirstListenArtists(_ ids: Set<String>) {
        encode(Array(ids), key: Key.firstListens)
    }

    func loadHeardTrackIDs() -> [String: Date] {
        decode([String: Date].self, key: Key.heard) ?? [:]
    }

    func saveHeardTrackIDs(_ map: [String: Date]) {
        encode(map, key: Key.heard)
    }

    func loadCrateOpenedDay() -> String? {
        defaults.string(forKey: Key.crateOpened)
    }

    func saveCrateOpenedDay(_ day: String) {
        defaults.set(day, forKey: Key.crateOpened)
    }

    func loadSwipeHintSeen() -> Bool {
        defaults.bool(forKey: Key.swipeHint)
    }

    func saveSwipeHintSeen(_ seen: Bool) {
        defaults.set(seen, forKey: Key.swipeHint)
    }

    func loadCrateHistory() -> [CrateHistoryEntry] {
        decode([CrateHistoryEntry].self, key: Key.crateHistory) ?? []
    }

    func saveCrateHistory(_ entries: [CrateHistoryEntry]) {
        encode(entries, key: Key.crateHistory)
    }

    func loadDigDays() -> Set<String> {
        Set(decode([String].self, key: Key.digDays) ?? [])
    }

    func saveDigDays(_ days: Set<String>) {
        encode(Array(days), key: Key.digDays)
    }

    func loadCrateDecisions(for day: String) -> [CrateDecision] {
        guard defaults.string(forKey: Key.crateDecisionDay) == day else { return [] }
        return decode([CrateDecision].self, key: Key.crateDecisions) ?? []
    }

    func saveCrateDecisions(_ decisions: [CrateDecision], day: String) {
        defaults.set(day, forKey: Key.crateDecisionDay)
        encode(decisions, key: Key.crateDecisions)
    }

    func loadArtistVisits() -> [String: [String]] {
        decode([String: [String]].self, key: Key.artistVisits) ?? [:]
    }

    func saveArtistVisits(_ visits: [String: [String]]) {
        encode(visits, key: Key.artistVisits)
    }

    func loadEarlyFinds() -> Set<String> {
        Set(decode([String].self, key: Key.earlyFinds) ?? [])
    }

    func saveEarlyFinds(_ ids: Set<String>) {
        encode(Array(ids), key: Key.earlyFinds)
    }

    func loadNotificationsEnabled() -> Bool {
        defaults.bool(forKey: Key.notifications)
    }

    func saveNotificationsEnabled(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.notifications)
    }

    func loadLastCrateAction() -> CrateAction? {
        decode(CrateAction.self, key: Key.lastCrateAction)
    }

    func saveLastCrateAction(_ action: CrateAction?) {
        if let action {
            encode(action, key: Key.lastCrateAction)
        } else {
            defaults.removeObject(forKey: Key.lastCrateAction)
        }
    }

    func loadArtistView() -> Bool {
        defaults.bool(forKey: Key.artistView)
    }

    func saveArtistView(_ enabled: Bool) {
        defaults.set(enabled, forKey: Key.artistView)
    }

    func resetAll() {
        [
            Key.profile, Key.saved, Key.follows, Key.blocked, Key.daily, Key.listens,
            Key.skips, Key.submissions, Key.reports, Key.hidden, Key.publishedTracks,
            Key.publishedArtists, Key.analytics, Key.firstListens, Key.heard, Key.crateOpened,
            Key.swipeHint, Key.crateHistory, Key.digDays, Key.crateDecisions, Key.crateDecisionDay,
            Key.artistVisits, Key.earlyFinds, Key.notifications, Key.lastCrateAction, Key.artistView
        ].forEach { defaults.removeObject(forKey: $0) }
        KeychainStore.clearToken()
    }

    private func encode<T: Encodable>(_ value: T, key: String) {
        if let data = try? encoder.encode(value) {
            defaults.set(data, forKey: key)
        }
    }

    private func decode<T: Decodable>(_ type: T.Type, key: String) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? decoder.decode(type, from: data)
    }
}
