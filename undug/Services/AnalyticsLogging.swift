import Foundation

protocol AnalyticsLogging: AnyObject {
    func log(_ name: String, properties: [String: String])
    func events() -> [AnalyticsEvent]
}

final class LocalAnalyticsLogger: AnalyticsLogging {
    private let store: LocalStore

    init(store: LocalStore) {
        self.store = store
    }

    func log(_ name: String, properties: [String: String] = [:]) {
        var events = store.loadAnalytics()
        events.append(
            AnalyticsEvent(
                id: UUID(),
                name: name,
                timestamp: Date(),
                properties: properties
            )
        )
        if events.count > 500 {
            events = Array(events.suffix(500))
        }
        store.saveAnalytics(events)
    }

    func events() -> [AnalyticsEvent] {
        store.loadAnalytics()
    }
}

enum AnalyticsName {
    static let onboardingCompleted = "onboarding_completed"
    static let clipStarted = "clip_started"
    static let firstListen = "first_listen"
    static let save = "save"
    static let unsave = "unsave"
    static let skip = "skip"
    static let follow = "follow"
    static let unfollow = "unfollow"
    static let savedRevisit = "saved_revisit_within_7_days"
    static let morePicks = "more_picks_requested"
    static let recapViewed = "daily_recap_viewed"
    static let releaseLinkOpened = "release_link_opened"
    static let reportSubmitted = "report_submitted"
    static let artistBlocked = "artist_blocked"
    static let submissionCreated = "submission_created"
    static let submissionReviewed = "submission_reviewed"
    static let takedown = "takedown"
}
