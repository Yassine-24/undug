import Foundation

enum Genre: String, Codable, CaseIterable, Identifiable, Hashable {
    case rap
    case rnb = "R&B"
    case alternativeHipHop = "alternative hip-hop"
    case edm = "EDM"

    var id: String { rawValue }

    var title: String {
        switch self {
        case .rap: return "rap"
        case .rnb: return "R&B"
        case .alternativeHipHop: return "alternative hip-hop"
        case .edm: return "EDM"
        }
    }

    var nearby: [Genre] {
        switch self {
        case .rap: return [.alternativeHipHop, .rnb]
        case .rnb: return [.rap, .alternativeHipHop]
        case .alternativeHipHop: return [.rap, .rnb, .edm]
        case .edm: return [.alternativeHipHop]
        }
    }

    static func parse(_ raw: String?) -> Genre? {
        guard let raw else { return nil }
        return Genre(rawValue: raw) ?? Genre.allCases.first { $0.title.caseInsensitiveCompare(raw) == .orderedSame }
    }
}

enum AgeBand: String, Codable, CaseIterable, Identifiable {
    case under16
    case teen
    case adult

    var id: String { rawValue }

    var title: String {
        switch self {
        case .under16: return "Under 16"
        case .teen: return "16 or 17"
        case .adult: return "18 or older"
        }
    }

    var canListen: Bool { self != .under16 }
    var canUpload: Bool { self == .adult }
}

enum TrackStatus: String, Codable {
    case pending
    case approved
    case rejected
    case withdrawn
    case takenDown
}

enum SubmissionStatus: String, Codable {
    case pending
    case approved
    case rejected
    case withdrawn
}

enum ReportKind: String, Codable, CaseIterable, Identifiable {
    case track
    case artist
    case ageConcern
    case rights
    case intimateImagery

    var id: String { rawValue }

    var title: String {
        switch self {
        case .track: return "Report this track"
        case .artist: return "Report this artist"
        case .ageConcern: return "Age or safety concern"
        case .rights: return "Rights or copyright"
        case .intimateImagery: return "Intimate image concern"
        }
    }
}

struct Artist: Identifiable, Codable, Hashable {
    var id: String
    var name: String
    var city: String
    var bio: String
    var genres: [String]
    var weeklyListeners: Int
    var verified: Bool
    var artwork: String
}

struct Track: Identifiable, Codable, Hashable {
    var id: String
    var artistId: String
    var title: String
    var primaryGenre: String
    var secondaryGenre: String?
    var descriptors: [String]
    var explicit: Bool
    var unreleased: Bool
    var plannedReleaseDate: String?
    var releaseURL: String?
    var clip: String
    var durationSeconds: Int
    var status: TrackStatus
    var territories: [String]

    var genres: [Genre] {
        [Genre.parse(primaryGenre), Genre.parse(secondaryGenre)].compactMap { $0 }
    }

    var crateGenreLabel: String {
        switch primaryGenre {
        case "alternative hip-hop": return "Alt hip-hop"
        case "rap": return "Rap"
        default: return primaryGenre
        }
    }

    var isReleased: Bool {
        !unreleased && releaseURL != nil
    }
}

struct CatalogFile: Codable {
    var artists: [Artist]
    var tracks: [Track]
}

struct ListenerProfile: Codable, Equatable {
    var ageBand: AgeBand?
    var favoriteGenres: [Genre]
    var favoriteArtistIDs: [String]
    var behavioralPersonalizationEnabled: Bool
    var onboardingComplete: Bool
    var artistInviteUnlocked: Bool
    var reviewerUnlocked: Bool
    var artistIdentityID: String?

    static let empty = ListenerProfile(
        ageBand: nil,
        favoriteGenres: [],
        favoriteArtistIDs: [],
        behavioralPersonalizationEnabled: false,
        onboardingComplete: false,
        artistInviteUnlocked: false,
        reviewerUnlocked: false,
        artistIdentityID: nil
    )

    var canUseBehavioralSignals: Bool {
        guard let ageBand else { return false }
        if ageBand == .teen { return behavioralPersonalizationEnabled }
        if ageBand == .adult { return behavioralPersonalizationEnabled }
        return false
    }
}

struct DailySet: Codable, Equatable {
    var dateKey: String
    var trackIDs: [String]
    var extraTrackIDs: [String]
    var currentIndex: Int
    var showingExtras: Bool
    var recapSeen: Bool

    var activeIDs: [String] { showingExtras ? extraTrackIDs : trackIDs }
}

struct CrateAction: Equatable {
    var trackID: String
    var index: Int
    var showingExtras: Bool
    var dug: Bool
    var addedDug: Bool
}

struct SavedRecord: Codable, Hashable, Identifiable {
    var trackID: String
    var savedAt: Date
    var lastRevisitedAt: Date?

    var id: String { trackID }
}

struct ListenEvent: Codable, Hashable {
    var trackID: String
    var artistID: String
    var startedAt: Date
    var activeSeconds: Double
    var completedFirstListen: Bool
}

struct Submission: Identifiable, Codable, Hashable {
    var id: String
    var artistID: String
    var title: String
    var primaryGenre: Genre
    var secondaryGenre: Genre?
    var descriptors: [String]
    var explicit: Bool
    var unreleased: Bool
    var plannedReleaseDate: String?
    var bio: String
    var rightsAttested: Bool
    var contributors: String
    var sampleDisclosure: String
    var clipFileName: String
    var artworkFileName: String
    var status: SubmissionStatus
    var reviewerNote: String?
    var createdAt: Date
}

struct ContentReport: Identifiable, Codable, Hashable {
    var id: String
    var kind: ReportKind
    var targetID: String
    var details: String
    var createdAt: Date
    var resolved: Bool
}

struct AnalyticsEvent: Codable, Hashable, Identifiable {
    var id: UUID
    var name: String
    var timestamp: Date
    var properties: [String: String]
}

enum DayKey {
    static func make(_ date: Date = Date()) -> String {
        let formatter = DateFormatter()
        formatter.calendar = Calendar(identifier: .gregorian)
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = .current
        formatter.dateFormat = "yyyy-MM-dd"
        return formatter.string(from: date)
    }
}
