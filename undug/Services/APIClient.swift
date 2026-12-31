import Foundation

enum APIConfig {
    static let defaultsKey = "undug.apiBaseURL"

    static var baseURL: URL {
        if let stored = UserDefaults.standard.string(forKey: defaultsKey), let url = URL(string: stored), !stored.isEmpty {
            return url
        }
        return URL(string: "https://undug-api.onrender.com")!
    }

    static func setBaseURL(_ value: String) {
        UserDefaults.standard.set(value, forKey: defaultsKey)
    }
}

struct APIUser: Codable, Equatable {
    var id: String
    var email: String
    var username: String
    var role: String
}

struct APIProfile: Codable, Equatable {
    var favoriteGenres: [String]
    var favoriteArtistIds: [String]
    var personalization: Bool
    var onboardingComplete: Bool
    var notificationsEnabled: Bool
    var displayName: String?
    var bio: String?
    var photoKey: String?
    var photoURL: String?
    var timezone: String?
    var artistView: Bool?
}

struct AuthResponse: Codable {
    var token: String
    var user: APIUser
}

struct MeResponse: Codable {
    var user: APIUser
    var profile: APIProfile
    var artistId: String?
}

struct AccountState: Codable {
    var user: APIUser
    var profile: APIProfile
    var artistId: String?
    var extras: [ExtraBatchResponse]?
    var crate: CrateResponse?
    var saved: [SavedRecord]
    var follows: [String]
    var blocks: [String]
    var history: [CrateHistoryEntry]
    var streak: Int
}

struct AdminReportDTO: Codable, Identifiable {
    var id: String
    var kind: String
    var targetID: String
    var details: String
    var createdAt: Date
    var resolved: Bool

    enum CodingKeys: String, CodingKey {
        case id, kind, details, resolved
        case targetID = "target_id"
        case createdAt = "created_at"
    }
}

struct CrateDecisionDTO: Codable {
    var trackID: String
    var action: String
    var listenSeconds: Double
}

struct CrateResponse: Codable {
    var crateId: String?
    var dateKey: String
    var trackIDs: [String]
    var currentIndex: Int
    var recapSeen: Bool
    var opened: Bool
    var decisions: [CrateDecisionDTO]?
    var tasteRevision: Int?
    var currentRevision: Int?
}

struct ExtraBatchResponse: Codable {
    var batchId: String
    var dateKey: String
    var trackIDs: [String]
    var currentIndex: Int
    var decisions: [CrateDecisionDTO]?
    var tasteRevision: Int?
    var currentRevision: Int?
    var exhausted: Bool?
}

struct ExtraBatchList: Codable {
    var batches: [ExtraBatchResponse]
}

struct UsernameAvailability: Codable {
    var available: Bool
}

struct RemoteTrackDTO: Codable {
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
    var clipURL: String?
    var durationSeconds: Int
    var status: String
    var territories: [String]
    var coverArt: String?
    var coverURL: String?
    var excerptStartSeconds: Double?
}

struct RemoteArtistDTO: Codable {
    var id: String
    var name: String
    var city: String
    var bio: String
    var genres: [String]
    var weeklyListeners: Int
    var verified: Bool
    var artwork: String
    var artworkURL: String?
    var backgroundURL: String?
    var links: String?
}

struct RemoteCatalogDTO: Codable {
    var artists: [RemoteArtistDTO]
    var tracks: [RemoteTrackDTO]
}

enum APIError: LocalizedError {
    case message(String)
    case offline
    case unauthorized
    case conflict(String)

    var errorDescription: String? {
        switch self {
        case .message(let text), .conflict(let text): return text
        case .unauthorized: return "Sign in again to continue."
        case .offline: return "Can't reach undug right now. Check the connection and try again."
        }
    }
}

final class APIClient {
    static let shared = APIClient()
    static var memoryToken: String?
    private let session = URLSession.shared
    private let decoder: JSONDecoder = {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .custom { decoder in
            let value = try decoder.singleValueContainer().decode(String.self)
            let parser = ISO8601DateFormatter()
            parser.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
            if let date = parser.date(from: value) { return date }
            parser.formatOptions = [.withInternetDateTime]
            if let date = parser.date(from: value) { return date }
            throw DecodingError.dataCorrupted(.init(codingPath: decoder.codingPath, debugDescription: "Invalid timestamp"))
        }
        return decoder
    }()

    func health() async -> Bool {
        guard let url = URL(string: "/health", relativeTo: APIConfig.baseURL) else { return false }
        do {
            let (_, response) = try await session.data(from: url)
            return (response as? HTTPURLResponse)?.statusCode == 200
        } catch {
            return false
        }
    }

    func requestSignup(_ email: String) async throws {
        let _: OKResponse = try await send("/auth/signup-request", method: "POST", body: ["email":email], authed: false)
    }

    func reset(email: String, code: String, password: String) async throws {
        let _: OKResponse = try await send("/auth/reset", method: "POST", body: ["email":email,"code":code,"password":password], authed: false)
    }

    func signup(email: String, username: String, password: String, role: String, code: String, invite: String) async throws -> AuthResponse {
        try await send("/auth/signup", method: "POST", body: [
            "email": email,
            "username": username,
            "password": password,
            "ageConfirmed": true, "code": code, "invite": invite,
            "role": role
        ], authed: false)
    }

    func login(email: String, password: String) async throws -> AuthResponse {
        try await send("/auth/login", method: "POST", body: [
            "email": email,
            "password": password
        ], authed: false)
    }

    func requestReset(email: String) async throws {
        let _: OKResponse = try await send("/auth/reset-request", method: "POST", body: ["email": email], authed: false)
    }

    func deleteAccount() async throws {
        let _: OKResponse = try await send("/auth/account", method: "DELETE", body: nil, authed: true)
    }

    func me() async throws -> MeResponse {
        try await send("/me", method: "GET", body: nil, authed: true)
    }

    func state() async throws -> AccountState {
        try await send("/state", method: "GET", body: nil, authed: true)
    }

    func usernameAvailable(_ username: String) async throws -> Bool {
        let encoded = username.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? username
        let wrap: UsernameAvailability = try await send("/auth/username-available?username=\(encoded)", method: "GET", body: nil, authed: true)
        return wrap.available
    }

    func updateProfile(_ body: [String: Any]) async throws {
        let _: ProfileWrap = try await send("/profile", method: "PUT", body: body, authed: true)
    }

    func removePhoto(artist: Bool) async throws {
        let _: OKResponse = try await send(artist ? "/artist/photo" : "/profile/photo", method: "DELETE", body: nil, authed: true)
    }

    func updateArtistBackground(_ jpeg: Data?) async throws {
        if let jpeg { try await uploadPhoto(path: "/artist/background", data: jpeg) }
        else {
            let _: OKResponse = try await send("/artist/background", method: "DELETE", body: nil, authed: true)
        }
    }

    func uploadProfilePhoto(_ data: Data) async throws {
        try await uploadPhoto(path: "/profile/photo", data: data)
    }

    func uploadArtistPhoto(_ data: Data) async throws {
        try await uploadPhoto(path: "/artist/photo", data: data)
    }

    func catalog() async throws -> RemoteCatalogDTO {
        try await send("/catalog", method: "GET", body: nil, authed: true)
    }

    func crateToday() async throws -> CrateResponse {
        try await send("/crate/today", method: "GET", body: nil, authed: true)
    }

    func openCrate() async throws {
        let _: OKResponse = try await send("/crate/open", method: "POST", body: [:], authed: true)
    }

    func recordListen(_ track: Track) async throws {
        let _: OKResponse = try await send("/listens", method: "POST", body: [
            "artistId": track.artistId, "trackId": track.id, "activeSeconds": 10
        ], authed: true)
    }

    func dig(trackID: String, listenSeconds: Double, requestID: String? = nil, batchID: String? = nil, expectedIndex: Int? = nil) async throws -> CrateResponse {
        try await send("/crate/dig", method: "POST", body: decisionBody(trackID: trackID, listenSeconds: listenSeconds, requestID: requestID, batchID: batchID, expectedIndex: expectedIndex), authed: true)
    }

    func skip(trackID: String, listenSeconds: Double, requestID: String? = nil, batchID: String? = nil, expectedIndex: Int? = nil, unavailable: Bool = false) async throws -> CrateResponse {
        var body = decisionBody(trackID: trackID, listenSeconds: listenSeconds, requestID: requestID, batchID: batchID, expectedIndex: expectedIndex)
        if unavailable { body["unavailable"] = true }
        return try await send("/crate/skip", method: "POST", body: body, authed: true)
    }

    func digExtra(trackID: String, listenSeconds: Double, requestID: String, batchID: String, expectedIndex: Int) async throws -> ExtraBatchResponse {
        try await send("/crate/dig", method: "POST", body: decisionBody(trackID: trackID, listenSeconds: listenSeconds, requestID: requestID, batchID: batchID, expectedIndex: expectedIndex), authed: true)
    }

    func skipExtra(trackID: String, listenSeconds: Double, requestID: String, batchID: String, expectedIndex: Int) async throws -> ExtraBatchResponse {
        try await send("/crate/skip", method: "POST", body: decisionBody(trackID: trackID, listenSeconds: listenSeconds, requestID: requestID, batchID: batchID, expectedIndex: expectedIndex), authed: true)
    }

    private func decisionBody(trackID: String, listenSeconds: Double, requestID: String?, batchID: String?, expectedIndex: Int?) -> [String: Any] {
        var body: [String: Any] = ["trackId": trackID, "listenSeconds": listenSeconds]
        if let requestID { body["requestId"] = requestID }
        if let batchID { body["batchId"] = batchID }
        if let expectedIndex { body["expectedIndex"] = expectedIndex }
        return body
    }

    func extras(requestID: String, count: Int = 8) async throws -> ExtraBatchResponse {
        try await send("/crate/extras", method: "POST", body: ["requestId": requestID, "count": count], authed: true)
    }

    func extrasToday() async throws -> [ExtraBatchResponse] {
        let wrap: ExtraBatchList = try await send("/crate/extras", method: "GET", body: nil, authed: true)
        return wrap.batches
    }

    func undo(batchID: String? = nil, requestID: String? = nil) async throws -> CrateResponse {
        var body: [String: Any] = [:]
        if let batchID { body["batchId"] = batchID }
        if let requestID { body["requestId"] = requestID }
        return try await send("/crate/undo", method: "POST", body: body, authed: true)
    }

    func undoExtra(batchID: String, requestID: String) async throws -> ExtraBatchResponse {
        try await send("/crate/undo", method: "POST", body: ["batchId": batchID, "requestId": requestID], authed: true)
    }

    func crateHistory() async throws -> [CrateHistoryEntry] {
        let wrap: HistoryWrap = try await send("/crate/history", method: "GET", body: nil, authed: true)
        return wrap.history
    }

    func dug() async throws -> [SavedRecord] {
        let wrap: DugWrap = try await send("/dug", method: "GET", body: nil, authed: true)
        return wrap.saved
    }

    func saveDug(_ trackID: String) async throws {
        let _: OKResponse = try await send("/dug/\(trackID)", method: "POST", body: [:], authed: true)
    }

    func revisitDug(_ trackID: String, playbackID: String) async throws {
        let _: OKResponse = try await send("/dug/\(trackID)/revisit", method: "POST", body: ["playbackId": playbackID], authed: true)
    }

    func removeDug(_ trackID: String) async throws {
        let _: OKResponse = try await send("/dug/\(trackID)", method: "DELETE", body: nil, authed: true)
    }

    func follow(_ artistID: String) async throws {
        let _: OKResponse = try await send("/follows/\(artistID)", method: "POST", body: [:], authed: true)
    }

    func unfollow(_ artistID: String) async throws {
        let _: OKResponse = try await send("/follows/\(artistID)", method: "DELETE", body: nil, authed: true)
    }

    func follows() async throws -> [String] {
        let wrap: FollowWrap = try await send("/follows", method: "GET", body: nil, authed: true)
        return wrap.follows
    }

    func block(_ artistID: String) async throws {
        let _: OKResponse = try await send("/blocks/\(artistID)", method: "POST", body: [:], authed: true)
    }

    func unblock(_ artistID: String) async throws {
        let _: OKResponse = try await send("/blocks/\(artistID)", method: "DELETE", body: nil, authed: true)
    }

    func blocks() async throws -> [String] {
        let wrap: BlockWrap = try await send("/blocks", method: "GET", body: nil, authed: true)
        return wrap.blocks
    }

    func report(kind: String, targetID: String, details: String) async throws {
        let _: IDResponse = try await send("/reports", method: "POST", body: [
            "kind": kind, "targetId": targetID, "details": details
        ], authed: true)
    }

    func redeemInvite(_ code: String) async throws -> String {
        let wrap: InviteWrap = try await send("/artist/invite", method: "POST", body: ["code": code], authed: true)
        return wrap.artistId
    }

    func updateArtistProfile(city: String? = nil, bio: String? = nil, name: String? = nil, links: String? = nil, genres: [String]? = nil) async throws {
        var body: [String: Any] = [:]
        if let city { body["city"] = city }
        if let bio { body["bio"] = bio }
        if let name { body["name"] = name }
        if let links { body["links"] = links }
        if let genres { body["genres"] = genres }
        let _: OKResponse = try await send("/artist/profile", method: "PUT", body: body, authed: true)
    }

    func submissions() async throws -> [Submission] {
        let wrap: SubmissionWrap = try await send("/submissions", method: "GET", body: nil, authed: true)
        return wrap.submissions
    }

    func reviewQueue() async throws -> [Submission] {
        let wrap: SubmissionWrap = try await send("/admin/submissions", method: "GET", body: nil, authed: true)
        return wrap.submissions
    }

    func reviewReports() async throws -> [AdminReportDTO] {
        let wrap: ReviewReportWrap = try await send("/admin/reports", method: "GET", body: nil, authed: true)
        return wrap.reports
    }

    func approveSubmission(_ id: String, note: String) async throws {
        let _: OKResponse = try await send("/admin/submissions/\(id)/approve", method: "POST", body: ["note": note], authed: true)
    }

    func rejectSubmission(_ id: String, reason: String) async throws {
        let _: OKResponse = try await send("/admin/submissions/\(id)/reject", method: "POST", body: ["reason": reason], authed: true)
    }

    func resolveReviewReport(_ id: String) async throws {
        let _: OKResponse = try await send("/admin/reports/\(id)/resolve", method: "POST", body: [:], authed: true)
    }

    func takedownTrack(_ id: String) async throws {
        let _: OKResponse = try await send("/admin/tracks/\(id)/takedown", method: "POST", body: [:], authed: true)
    }

    func withdrawSubmission(_ id: String) async throws {
        let _: OKResponse = try await send("/submissions/\(id)/withdraw", method: "POST", body: [:], authed: true)
    }

    func artistStats(_ artistID: String) async throws -> (Int, [ArtistTrackStats]) {
        let wrap: StatsWrap = try await send("/artists/\(artistID)/stats", method: "GET", body: nil, authed: true)
        return (wrap.follows, wrap.tracks)
    }

    func submitClip(
        fields: [String: String],
        clip: Data,
        cover: Data?,
        profilePhoto: Data?
    ) async throws {
        var request = URLRequest(url: URL(string: "/submissions", relativeTo: APIConfig.baseURL)!)
        request.httpMethod = "POST"
        let boundary = "undug-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Timezone")
        if let token = APIClient.memoryToken ?? KeychainStore.loadToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        var body = Data()
        for (key, value) in fields {
            body.append("--\(boundary)\r\n")
            body.append("Content-Disposition: form-data; name=\"\(key)\"\r\n\r\n")
            body.append("\(value)\r\n")
        }
        func file(_ name: String, filename: String, type: String, data: Data) {
            body.append("--\(boundary)\r\n")
            body.append("Content-Disposition: form-data; name=\"\(name)\"; filename=\"\(filename)\"\r\n")
            body.append("Content-Type: \(type)\r\n\r\n")
            body.append(data)
            body.append("\r\n")
        }
        file("clip", filename: "clip.m4a", type: "audio/mp4", data: clip)
        if let cover { file("cover", filename: "cover.jpg", type: "image/jpeg", data: cover) }
        if let profilePhoto { file("profilePhoto", filename: "profile.jpg", type: "image/jpeg", data: profilePhoto) }
        body.append("--\(boundary)--\r\n")
        request.httpBody = body
        let (data, response) = try await session.data(for: request)
        try throwIfNeeded(data: data, response: response)
    }

    func download(_ urlString: String, to destination: URL) async throws {
        guard let url = URL(string: urlString) else { throw APIError.offline }
        let (temp, response) = try await session.download(from: url)
        try throwIfNeeded(data: Data(), response: response)
        do { try FileManager.default.moveItem(at: temp, to: destination) }
        catch {
            // Preloading and tapping Play can finish the same immutable asset concurrently.
            if !FileManager.default.fileExists(atPath: destination.path) { throw error }
        }
    }

    private struct OKResponse: Codable { var ok: Bool? }
    private struct IDResponse: Codable { var id: String }
    private struct ProfileWrap: Codable { var profile: APIProfile }
    private struct HistoryWrap: Codable { var history: [CrateHistoryEntry] }
    private struct DugWrap: Codable { var saved: [SavedRecord] }
    private struct FollowWrap: Codable { var follows: [String] }
    private struct BlockWrap: Codable { var blocks: [String] }
    private struct InviteWrap: Codable { var artistId: String }
    private struct StatsWrap: Codable {
        var follows: Int
        var tracks: [ArtistTrackStats]
    }
    private struct SubmissionWrap: Codable { var submissions: [Submission] }
    private struct ReviewReportWrap: Codable { var reports: [AdminReportDTO] }

    private func uploadPhoto(path: String, data: Data) async throws {
        guard let url = URL(string: path, relativeTo: APIConfig.baseURL) else { throw APIError.offline }
        var request = URLRequest(url: url)
        request.httpMethod = "POST"
        let boundary = "undug-\(UUID().uuidString)"
        request.setValue("multipart/form-data; boundary=\(boundary)", forHTTPHeaderField: "Content-Type")
        request.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Timezone")
        if let token = APIClient.memoryToken ?? KeychainStore.loadToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        var body = Data()
        body.append("--\(boundary)\r\n")
        body.append("Content-Disposition: form-data; name=\"photo\"; filename=\"photo.jpg\"\r\n")
        body.append("Content-Type: image/jpeg\r\n\r\n")
        body.append(data)
        body.append("\r\n--\(boundary)--\r\n")
        request.httpBody = body
        let (responseData, response) = try await session.data(for: request)
        try throwIfNeeded(data: responseData, response: response)
    }

    private func send<T: Decodable>(_ path: String, method: String, body: [String: Any]?, authed: Bool) async throws -> T {
        guard let url = URL(string: path, relativeTo: APIConfig.baseURL) else { throw APIError.offline }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue(TimeZone.current.identifier, forHTTPHeaderField: "X-Timezone")
        if authed, let token = APIClient.memoryToken ?? KeychainStore.loadToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, response) = try await session.data(for: request)
            try throwIfNeeded(data: data, response: response)
            if T.self == OKResponse.self, data.isEmpty {
                return OKResponse(ok: true) as! T
            }
            return try decoder.decode(T.self, from: data)
        } catch let error as APIError {
            throw error
        } catch {
            throw APIError.offline
        }
    }

    private func throwIfNeeded(data: Data, response: URLResponse) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.offline }
        guard (200..<300).contains(http.statusCode) else {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let message = object["error"] as? String {
                if http.statusCode == 401 && message == "Sign in required" { throw APIError.unauthorized }
                if http.statusCode == 409 { throw APIError.conflict(message) }
                throw APIError.message(message)
            }
            throw APIError.message("Request failed")
        }
    }
}

private extension Data {
    mutating func append(_ string: String) {
        if let data = string.data(using: .utf8) {
            append(data)
        }
    }
}

extension ArtistTrackStats: Codable {
    enum CodingKeys: String, CodingKey {
        case trackID, title, digs, skips, starts
    }

    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        trackID = try container.decode(String.self, forKey: .trackID)
        title = try container.decode(String.self, forKey: .title)
        digs = try container.decode(Int.self, forKey: .digs)
        skips = try container.decode(Int.self, forKey: .skips)
        starts = try container.decode(Int.self, forKey: .starts)
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(trackID, forKey: .trackID)
        try container.encode(title, forKey: .title)
        try container.encode(digs, forKey: .digs)
        try container.encode(skips, forKey: .skips)
        try container.encode(starts, forKey: .starts)
    }
}
