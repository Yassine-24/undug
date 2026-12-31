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
    case adult

    var id: String { rawValue }
    var title: String { "18 or older" }
    var canListen: Bool { true }
    var canUpload: Bool { true }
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

struct ReviewerArtistProfile: Codable, Hashable {
    var id: String
    var name: String
    var city: String
    var bio: String
    var genres: [String]
    var weeklyListeners: Int
    var verified: Bool
    var artwork: String
    var artworkURL: String?
    var links: String?

    var artist: Artist {
        Artist(
            id: id,
            name: name,
            city: city,
            bio: bio,
            genres: genres,
            weeklyListeners: weeklyListeners,
            verified: verified,
            artwork: artwork,
            links: links
        )
    }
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
    /// Profile photo filename. Empty when the artist has not added one.
    var artwork: String
    var links: String? = nil
}

enum SleeveFill: Equatable, Hashable {
    case image(String)
    case placeholder
}

struct SleeveArt: Equatable, Hashable {
    var fill: SleeveFill
    var seed: String
    var monogram: String
    /// Profile photos are cropped and vignetted so they read as a sleeve.
    var profileStyled: Bool

    var imageName: String? {
        if case .image(let name) = fill { return name }
        return nil
    }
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
    /// Track cover uploaded by the artist. Nil falls back to the profile photo.
    var coverArt: String? = nil
    /// Seconds into the clip where the excerpt starts. Artists pick the catchiest part.
    var excerptStartSeconds: Double = 0

    enum CodingKeys: String, CodingKey {
        case id, artistId, title, primaryGenre, secondaryGenre, descriptors, explicit
        case unreleased, plannedReleaseDate, releaseURL, clip, durationSeconds, status
        case territories, coverArt, excerptStartSeconds
    }

    init(
        id: String,
        artistId: String,
        title: String,
        primaryGenre: String,
        secondaryGenre: String?,
        descriptors: [String],
        explicit: Bool,
        unreleased: Bool,
        plannedReleaseDate: String?,
        releaseURL: String?,
        clip: String,
        durationSeconds: Int,
        status: TrackStatus,
        territories: [String],
        coverArt: String? = nil,
        excerptStartSeconds: Double = 0
    ) {
        self.id = id
        self.artistId = artistId
        self.title = title
        self.primaryGenre = primaryGenre
        self.secondaryGenre = secondaryGenre
        self.descriptors = descriptors
        self.explicit = explicit
        self.unreleased = unreleased
        self.plannedReleaseDate = plannedReleaseDate
        self.releaseURL = releaseURL
        self.clip = clip
        self.durationSeconds = durationSeconds
        self.status = status
        self.territories = territories
        self.coverArt = coverArt
        self.excerptStartSeconds = excerptStartSeconds
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        artistId = try container.decode(String.self, forKey: .artistId)
        title = try container.decode(String.self, forKey: .title)
        primaryGenre = try container.decode(String.self, forKey: .primaryGenre)
        secondaryGenre = try container.decodeIfPresent(String.self, forKey: .secondaryGenre)
        descriptors = try container.decode([String].self, forKey: .descriptors)
        explicit = try container.decode(Bool.self, forKey: .explicit)
        unreleased = try container.decode(Bool.self, forKey: .unreleased)
        plannedReleaseDate = try container.decodeIfPresent(String.self, forKey: .plannedReleaseDate)
        releaseURL = try container.decodeIfPresent(String.self, forKey: .releaseURL)
        clip = try container.decode(String.self, forKey: .clip)
        durationSeconds = try container.decode(Int.self, forKey: .durationSeconds)
        status = try container.decode(TrackStatus.self, forKey: .status)
        territories = try container.decode([String].self, forKey: .territories)
        coverArt = try container.decodeIfPresent(String.self, forKey: .coverArt)
        excerptStartSeconds = try container.decodeIfPresent(Double.self, forKey: .excerptStartSeconds) ?? 0
    }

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
    var email: String?
    var username: String?
    var role: String?
    var displayName: String = ""
    var bio: String = ""
    var photoFileName: String = ""

    static let empty = ListenerProfile(
        ageBand: nil,
        favoriteGenres: [],
        favoriteArtistIDs: [],
        behavioralPersonalizationEnabled: true,
        onboardingComplete: false,
        artistInviteUnlocked: false,
        reviewerUnlocked: false,
        artistIdentityID: nil,
        email: nil,
        username: nil,
        role: nil,
        displayName: "",
        bio: "",
        photoFileName: ""
    )

    var canUseBehavioralSignals: Bool {
        behavioralPersonalizationEnabled
    }

    enum CodingKeys: String, CodingKey {
        case ageBand, favoriteGenres, favoriteArtistIDs, behavioralPersonalizationEnabled
        case onboardingComplete, artistInviteUnlocked, reviewerUnlocked, artistIdentityID
        case email, username, role, displayName, bio, photoFileName
    }

    init(
        ageBand: AgeBand?,
        favoriteGenres: [Genre],
        favoriteArtistIDs: [String],
        behavioralPersonalizationEnabled: Bool,
        onboardingComplete: Bool,
        artistInviteUnlocked: Bool,
        reviewerUnlocked: Bool,
        artistIdentityID: String?,
        email: String?,
        username: String?,
        role: String?,
        displayName: String = "",
        bio: String = "",
        photoFileName: String = ""
    ) {
        self.ageBand = ageBand
        self.favoriteGenres = favoriteGenres
        self.favoriteArtistIDs = favoriteArtistIDs
        self.behavioralPersonalizationEnabled = behavioralPersonalizationEnabled
        self.onboardingComplete = onboardingComplete
        self.artistInviteUnlocked = artistInviteUnlocked
        self.reviewerUnlocked = reviewerUnlocked
        self.artistIdentityID = artistIdentityID
        self.email = email
        self.username = username
        self.role = role
        self.displayName = displayName
        self.bio = bio
        self.photoFileName = photoFileName
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        ageBand = try container.decodeIfPresent(AgeBand.self, forKey: .ageBand)
        favoriteGenres = try container.decodeIfPresent([Genre].self, forKey: .favoriteGenres) ?? []
        favoriteArtistIDs = try container.decodeIfPresent([String].self, forKey: .favoriteArtistIDs) ?? []
        behavioralPersonalizationEnabled = try container.decodeIfPresent(Bool.self, forKey: .behavioralPersonalizationEnabled) ?? true
        onboardingComplete = try container.decodeIfPresent(Bool.self, forKey: .onboardingComplete) ?? false
        artistInviteUnlocked = try container.decodeIfPresent(Bool.self, forKey: .artistInviteUnlocked) ?? false
        reviewerUnlocked = try container.decodeIfPresent(Bool.self, forKey: .reviewerUnlocked) ?? false
        artistIdentityID = try container.decodeIfPresent(String.self, forKey: .artistIdentityID)
        email = try container.decodeIfPresent(String.self, forKey: .email)
        username = try container.decodeIfPresent(String.self, forKey: .username)
        role = try container.decodeIfPresent(String.self, forKey: .role)
        displayName = try container.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        bio = try container.decodeIfPresent(String.self, forKey: .bio) ?? ""
        photoFileName = try container.decodeIfPresent(String.self, forKey: .photoFileName) ?? ""
    }
}

struct DailySet: Codable, Equatable {
    var dateKey: String
    var trackIDs: [String]
    var extraTrackIDs: [String] = []
    var currentIndex: Int
    var extraCurrentIndex: Int = 0
    var extraBatchID: String?
    var showingExtras: Bool = false
    var recapSeen: Bool

    var activeIDs: [String] { showingExtras ? extraTrackIDs : trackIDs }
    var activeIndex: Int { showingExtras ? extraCurrentIndex : currentIndex }

    enum CodingKeys: String, CodingKey {
        case dateKey, trackIDs, extraTrackIDs, currentIndex, extraCurrentIndex, extraBatchID, showingExtras, recapSeen
    }

    init(
        dateKey: String,
        trackIDs: [String],
        extraTrackIDs: [String] = [],
        currentIndex: Int,
        extraCurrentIndex: Int = 0,
        extraBatchID: String? = nil,
        showingExtras: Bool = false,
        recapSeen: Bool
    ) {
        self.dateKey = dateKey
        self.trackIDs = trackIDs
        self.extraTrackIDs = extraTrackIDs
        self.currentIndex = currentIndex
        self.extraCurrentIndex = extraCurrentIndex
        self.extraBatchID = extraBatchID
        self.showingExtras = showingExtras
        self.recapSeen = recapSeen
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        dateKey = try container.decode(String.self, forKey: .dateKey)
        trackIDs = try container.decode([String].self, forKey: .trackIDs)
        extraTrackIDs = try container.decodeIfPresent([String].self, forKey: .extraTrackIDs) ?? []
        currentIndex = try container.decode(Int.self, forKey: .currentIndex)
        extraCurrentIndex = try container.decodeIfPresent(Int.self, forKey: .extraCurrentIndex) ?? 0
        extraBatchID = try container.decodeIfPresent(String.self, forKey: .extraBatchID)
        showingExtras = try container.decodeIfPresent(Bool.self, forKey: .showingExtras) ?? false
        recapSeen = try container.decode(Bool.self, forKey: .recapSeen)
    }
}

struct CrateHistoryEntry: Codable, Equatable, Identifiable, Hashable {
    var dateKey: String
    var trackIDs: [String]

    var id: String { dateKey }
}

struct ArtistTrackStats: Equatable {
    var trackID: String
    var title: String
    var digs: Int
    var skips: Int
    var starts: Int

    var skipRate: Double {
        let decisions = digs + skips
        guard decisions > 0 else { return 0 }
        return Double(skips) / Double(decisions)
    }
}

struct CrateAction: Codable, Equatable {
    var trackID: String
    var index: Int
    var showingExtras: Bool
    var dug: Bool
    var addedDug: Bool
}

struct CrateDecision: Codable, Equatable, Identifiable {
    var trackID: String
    var dug: Bool
    var listenSeconds: Double
    var extras: Bool

    var id: String { "\(extras ? "extra" : "main")-\(trackID)" }

    var barelyHeard: Bool { !dug && listenSeconds < 3 }
}

enum CrateRecapLogic {
    static func dug(_ decisions: [CrateDecision], extras: Bool) -> [CrateDecision] {
        decisions.filter { $0.extras == extras && $0.dug }
    }

    static func skipped(_ decisions: [CrateDecision], extras: Bool) -> [CrateDecision] {
        let skipped = decisions.filter { $0.extras == extras && !$0.dug }
        return skipped.sorted { lhs, rhs in
            if lhs.barelyHeard != rhs.barelyHeard { return lhs.barelyHeard && !rhs.barelyHeard }
            return false
        }
    }

    static func matches(_ query: String, title: String, artistName: String) -> Bool {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return true }
        return title.localizedCaseInsensitiveContains(needle) || artistName.localizedCaseInsensitiveContains(needle)
    }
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
    var clipURL: String? = nil
    /// Optional track cover. Empty when the artist did not add one.
    var artworkFileName: String
    var artworkURL: String? = nil
    var profilePhotoFileName: String = ""
    var artistProfile: ReviewerArtistProfile? = nil
    /// Seconds into the clip where the excerpt should start.
    var excerptStartSeconds: Double = 0
    var status: SubmissionStatus
    var reviewerNote: String?
    var createdAt: Date

    enum CodingKeys: String, CodingKey {
        case id, artistID, title, primaryGenre, secondaryGenre, descriptors, explicit
        case unreleased, plannedReleaseDate, bio, rightsAttested, contributors, sampleDisclosure
        case clipFileName, clipURL, artworkFileName, artworkURL, coverURL, profilePhotoFileName, artistProfile, excerptStartSeconds, status, reviewerNote, createdAt
    }

    init(
        id: String,
        artistID: String,
        title: String,
        primaryGenre: Genre,
        secondaryGenre: Genre?,
        descriptors: [String],
        explicit: Bool,
        unreleased: Bool,
        plannedReleaseDate: String?,
        bio: String,
        rightsAttested: Bool,
        contributors: String,
        sampleDisclosure: String,
        clipFileName: String,
        clipURL: String? = nil,
        artworkFileName: String,
        artworkURL: String? = nil,
        profilePhotoFileName: String = "",
        artistProfile: ReviewerArtistProfile? = nil,
        excerptStartSeconds: Double = 0,
        status: SubmissionStatus,
        reviewerNote: String?,
        createdAt: Date
    ) {
        self.id = id
        self.artistID = artistID
        self.title = title
        self.primaryGenre = primaryGenre
        self.secondaryGenre = secondaryGenre
        self.descriptors = descriptors
        self.explicit = explicit
        self.unreleased = unreleased
        self.plannedReleaseDate = plannedReleaseDate
        self.bio = bio
        self.rightsAttested = rightsAttested
        self.contributors = contributors
        self.sampleDisclosure = sampleDisclosure
        self.clipFileName = clipFileName
        self.clipURL = clipURL
        self.artworkFileName = artworkFileName
        self.artworkURL = artworkURL
        self.profilePhotoFileName = profilePhotoFileName
        self.artistProfile = artistProfile
        self.excerptStartSeconds = excerptStartSeconds
        self.status = status
        self.reviewerNote = reviewerNote
        self.createdAt = createdAt
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decode(String.self, forKey: .id)
        artistID = try container.decode(String.self, forKey: .artistID)
        title = try container.decode(String.self, forKey: .title)
        primaryGenre = try container.decode(Genre.self, forKey: .primaryGenre)
        secondaryGenre = try container.decodeIfPresent(Genre.self, forKey: .secondaryGenre)
        descriptors = try container.decode([String].self, forKey: .descriptors)
        explicit = try container.decode(Bool.self, forKey: .explicit)
        unreleased = try container.decode(Bool.self, forKey: .unreleased)
        plannedReleaseDate = try container.decodeIfPresent(String.self, forKey: .plannedReleaseDate)
        bio = try container.decode(String.self, forKey: .bio)
        rightsAttested = try container.decode(Bool.self, forKey: .rightsAttested)
        contributors = try container.decode(String.self, forKey: .contributors)
        sampleDisclosure = try container.decode(String.self, forKey: .sampleDisclosure)
        clipFileName = try container.decode(String.self, forKey: .clipFileName)
        clipURL = try container.decodeIfPresent(String.self, forKey: .clipURL)
        artworkFileName = try container.decodeIfPresent(String.self, forKey: .artworkFileName) ?? ""
        artworkURL = try container.decodeIfPresent(String.self, forKey: .artworkURL)
            ?? container.decodeIfPresent(String.self, forKey: .coverURL)
        profilePhotoFileName = try container.decodeIfPresent(String.self, forKey: .profilePhotoFileName) ?? ""
        artistProfile = try container.decodeIfPresent(ReviewerArtistProfile.self, forKey: .artistProfile)
        excerptStartSeconds = try container.decodeIfPresent(Double.self, forKey: .excerptStartSeconds) ?? 0
        status = try container.decode(SubmissionStatus.self, forKey: .status)
        reviewerNote = try container.decodeIfPresent(String.self, forKey: .reviewerNote)
        createdAt = try container.decode(Date.self, forKey: .createdAt)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(id, forKey: .id)
        try container.encode(artistID, forKey: .artistID)
        try container.encode(title, forKey: .title)
        try container.encode(primaryGenre, forKey: .primaryGenre)
        try container.encodeIfPresent(secondaryGenre, forKey: .secondaryGenre)
        try container.encode(descriptors, forKey: .descriptors)
        try container.encode(explicit, forKey: .explicit)
        try container.encode(unreleased, forKey: .unreleased)
        try container.encodeIfPresent(plannedReleaseDate, forKey: .plannedReleaseDate)
        try container.encode(bio, forKey: .bio)
        try container.encode(rightsAttested, forKey: .rightsAttested)
        try container.encode(contributors, forKey: .contributors)
        try container.encode(sampleDisclosure, forKey: .sampleDisclosure)
        try container.encode(clipFileName, forKey: .clipFileName)
        try container.encodeIfPresent(clipURL, forKey: .clipURL)
        try container.encode(artworkFileName, forKey: .artworkFileName)
        try container.encodeIfPresent(artworkURL, forKey: .artworkURL)
        try container.encodeIfPresent(artworkURL, forKey: .coverURL)
        try container.encode(profilePhotoFileName, forKey: .profilePhotoFileName)
        try container.encodeIfPresent(artistProfile, forKey: .artistProfile)
        try container.encode(excerptStartSeconds, forKey: .excerptStartSeconds)
        try container.encode(status, forKey: .status)
        try container.encodeIfPresent(reviewerNote, forKey: .reviewerNote)
        try container.encode(createdAt, forKey: .createdAt)
    }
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
