import Foundation

enum APIConfig {
    static let defaultsKey = "undug.apiBaseURL"
    static let migrationKey = "undug.apiBaseURL.migratedToLive"
    static let defaultBaseURL = URL(string: "https://undug-api.onrender.com")!
    static let localBaseURL = URL(string: "http://localhost:8787")!

    /// Only debug builds have the editor for an override, so only they honor one.
    static var allowsOverride: Bool {
        #if DEBUG
        return true
        #else
        return false
        #endif
    }

    static var baseURL: URL {
        baseURL(in: .standard)
    }

    @discardableResult
    static func setBaseURL(_ value: String) -> Bool {
        setBaseURL(value, in: .standard)
    }

    static func baseURL(in defaults: UserDefaults, allowsOverride: Bool = APIConfig.allowsOverride) -> URL {
        migrateLegacyOverride(in: defaults)
        guard allowsOverride,
              let stored = defaults.string(forKey: defaultsKey),
              let url = parse(stored) else { return defaultBaseURL }
        return url
    }

    /// Saves an override. An empty value, or the default URL, removes the override.
    /// Returns false and keeps the current value when `value` is not an http(s) URL.
    @discardableResult
    static func setBaseURL(_ value: String, in defaults: UserDefaults) -> Bool {
        migrateLegacyOverride(in: defaults)
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            defaults.removeObject(forKey: defaultsKey)
            return true
        }
        guard let url = parse(trimmed) else { return false }
        if url == defaultBaseURL {
            defaults.removeObject(forKey: defaultsKey)
        } else {
            defaults.set(url.absoluteString, forKey: defaultsKey)
        }
        return true
    }

    /// Runs once per install. Drops a local or unusable URL saved while localhost was the
    /// default. Overrides saved after this, including localhost, are kept.
    static func migrateLegacyOverride(in defaults: UserDefaults) {
        guard !defaults.bool(forKey: migrationKey) else { return }
        if let stored = defaults.string(forKey: defaultsKey) {
            if let url = parse(stored), url.scheme?.lowercased() == "https", !isLocal(url), url != defaultBaseURL {
                defaults.set(url.absoluteString, forKey: defaultsKey)
            } else {
                defaults.removeObject(forKey: defaultsKey)
            }
        }
        defaults.set(true, forKey: migrationKey)
    }

    private static func parse(_ value: String) -> URL? {
        var trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        while trimmed.hasSuffix("/") { trimmed.removeLast() }
        guard !trimmed.isEmpty,
              let url = URL(string: trimmed),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, !host.isEmpty else { return nil }
        return url
    }

    private static func isLocal(_ url: URL) -> Bool {
        guard let host = url.host?.lowercased() else { return true }
        return host == "localhost" || host.hasSuffix(".localhost") || host.hasSuffix(".local")
            || host.hasPrefix("127.") || host == "0.0.0.0" || host == "::1" || host == "[::1]"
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

struct CrateResponse: Codable {
    var dateKey: String
    var trackIDs: [String]
    var currentIndex: Int
    var recapSeen: Bool
    var opened: Bool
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
}

struct RemoteCatalogDTO: Codable {
    var artists: [RemoteArtistDTO]
    var tracks: [RemoteTrackDTO]
}

enum APIError: LocalizedError {
    case message(String)
    case unauthorized(String)
    case offline

    var errorDescription: String? {
        switch self {
        case .message(let text), .unauthorized(let text): return text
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
        decoder.dateDecodingStrategy = .iso8601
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

    func signup(email: String, username: String, password: String) async throws -> AuthResponse {
        try await send("/auth/signup", method: "POST", body: [
            "email": email,
            "username": username,
            "password": password,
            "ageConfirmed": true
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

    func updateProfile(_ body: [String: Any]) async throws {
        let _: ProfileWrap = try await send("/profile", method: "PUT", body: body, authed: true)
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

    func dig(trackID: String, listenSeconds: Double) async throws -> CrateResponse {
        try await send("/crate/dig", method: "POST", body: ["trackId": trackID, "listenSeconds": listenSeconds], authed: true)
    }

    func skip(trackID: String, listenSeconds: Double) async throws -> CrateResponse {
        try await send("/crate/skip", method: "POST", body: ["trackId": trackID, "listenSeconds": listenSeconds], authed: true)
    }

    func undo() async throws -> CrateResponse {
        try await send("/crate/undo", method: "POST", body: [:], authed: true)
    }

    func crateHistory() async throws -> [CrateHistoryEntry] {
        let wrap: HistoryWrap = try await send("/crate/history", method: "GET", body: nil, authed: true)
        return wrap.history
    }

    func dug() async throws -> [SavedRecord] {
        let wrap: DugWrap = try await send("/dug", method: "GET", body: nil, authed: true)
        return wrap.saved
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

    func updateArtistProfile(bio: String) async throws {
        let _: OKResponse = try await send("/artist/profile", method: "PUT", body: ["bio": bio], authed: true)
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
        try? FileManager.default.removeItem(at: destination)
        try FileManager.default.moveItem(at: temp, to: destination)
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

    private func send<T: Decodable>(_ path: String, method: String, body: [String: Any]?, authed: Bool) async throws -> T {
        guard let url = URL(string: path, relativeTo: APIConfig.baseURL) else { throw APIError.offline }
        var request = URLRequest(url: url)
        request.httpMethod = method
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if authed, let token = APIClient.memoryToken ?? KeychainStore.loadToken() {
            request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        if let body {
            request.httpBody = try JSONSerialization.data(withJSONObject: body)
        }
        do {
            let (data, response) = try await session.data(for: request)
            try throwIfNeeded(data: data, response: response, authed: authed)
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

    private func throwIfNeeded(data: Data, response: URLResponse, authed: Bool = false) throws {
        guard let http = response as? HTTPURLResponse else { throw APIError.offline }
        guard (200..<300).contains(http.statusCode) else {
            if let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
               let message = object["error"] as? String {
                if authed, http.statusCode == 401 { throw APIError.unauthorized(message) }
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
