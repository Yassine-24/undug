import Foundation

struct RankingInput {
    var artists: [Artist]
    var tracks: [Track]
    var profile: ListenerProfile
    var saved: [SavedRecord]
    var follows: Set<String>
    var blocked: Set<String>
    var skipCounts: [String: Int]
    var heard: [String: Date]
    var excludedTrackIDs: Set<String>
    var excludedArtistIDs: Set<String>
    var count: Int
    var now: Date
}

enum RankingEngine {
    static func dailyCount(availableArtists: Int) -> Int {
        if availableArtists >= 10 { return 8 }
        if availableArtists >= 5 { return min(8, availableArtists) }
        return availableArtists
    }

    static func extraCount(availableArtists: Int) -> Int {
        min(5, availableArtists)
    }

    static func build(_ input: RankingInput) -> [Track] {
        let eligible = eligibleTracks(input)
        guard !eligible.isEmpty else { return [] }

        let count = min(input.count, eligible.count)
        let reservedTarget = count >= 8 ? 2 : 1
        let nearbyTarget = count >= 8 ? 1 : (count >= 5 ? 1 : 0)
        let closeTarget = max(0, count - reservedTarget - nearbyTarget)

        var chosen: [Track] = []
        var usedArtists = input.excludedArtistIDs

        let reserved = reservedCandidates(eligible, input: input)
        append(reserved, into: &chosen, usedArtists: &usedArtists, limit: reservedTarget)

        let close = closeCandidates(eligible, input: input)
        append(close, into: &chosen, usedArtists: &usedArtists, limit: closeTarget)

        let nearby = nearbyCandidates(eligible, input: input)
        append(nearby, into: &chosen, usedArtists: &usedArtists, limit: nearbyTarget)

        if chosen.count < count {
            // Fill remaining slots only from taste-suitable tracks. A shortage of rap
            // should shorten the crate rather than introduce unrelated EDM.
            append(close + nearby + reserved, into: &chosen, usedArtists: &usedArtists, limit: count - chosen.count)
        }

        return Array(mix(chosen, seed: DayKey.make(input.now)).prefix(count))
    }

    static func eligibleTracks(_ input: RankingInput) -> [Track] {
        let recentCutoff = input.now.addingTimeInterval(-3 * 24 * 60 * 60)
        let artistByID = Dictionary(uniqueKeysWithValues: input.artists.map { ($0.id, $0) })

        let playable = input.tracks.filter { track in
            guard track.status == .approved else { return false }
            guard !input.blocked.contains(track.artistId) else { return false }
            guard !input.excludedTrackIDs.contains(track.id) else { return false }
            guard !input.excludedArtistIDs.contains(track.artistId) else { return false }
            guard artistByID[track.artistId] != nil else { return false }
            return true
        }

        let fresh = playable.filter { track in
            guard let heardAt = input.heard[track.id] else { return true }
            return heardAt < recentCutoff
        }

        let pool = fresh.isEmpty ? playable : fresh
        return oneTrackPerArtist(pool, input: input)
    }

    static func suitableTracks(_ input: RankingInput) -> [Track] {
        let eligible = eligibleTracks(input)
        if input.profile.favoriteGenres.isEmpty { return eligible }
        return eligible.filter { matchesTaste($0, input: input, nearby: true) }
    }

    private static func oneTrackPerArtist(_ tracks: [Track], input: RankingInput) -> [Track] {
        var best: [String: Track] = [:]
        for track in tracks {
            if let current = best[track.artistId] {
                let nextScore = score(track, input: input)
                let currentScore = score(current, input: input)
                if nextScore > currentScore || (nextScore == currentScore && track.id < current.id) {
                    best[track.artistId] = track
                }
            } else {
                best[track.artistId] = track
            }
        }
        return best.values.sorted { $0.id < $1.id }
    }

    private static func reservedCandidates(_ tracks: [Track], input: RankingInput) -> [Track] {
        let relevant = tracks.filter { matchesTaste($0, input: input, nearby: false) || input.profile.favoriteGenres.isEmpty }
        let grouped = Dictionary(grouping: relevant) { $0.primaryGenre }
        var picked: [Track] = []
        for genre in grouped.keys.sorted() {
            let group = grouped[genre] ?? []
            let sorted = group.sorted { lhs, rhs in
                let left = exposure(lhs, input: input)
                let right = exposure(rhs, input: input)
                if left != right { return left < right }
                return lhs.id < rhs.id
            }
            let quartileCount = max(1, Int(ceil(Double(sorted.count) / 4.0)))
            picked.append(contentsOf: sorted.prefix(quartileCount))
        }
        return picked.sorted { lhs, rhs in
            let left = exposure(lhs, input: input)
            let right = exposure(rhs, input: input)
            if left != right { return left < right }
            return lhs.id < rhs.id
        }
    }

    private static func closeCandidates(_ tracks: [Track], input: RankingInput) -> [Track] {
        tracks
            .filter { matchesTaste($0, input: input, nearby: false) || input.profile.favoriteGenres.isEmpty }
            .sorted { lhs, rhs in
                let left = score(lhs, input: input)
                let right = score(rhs, input: input)
                if left != right { return left > right }
                return lhs.id < rhs.id
            }
    }

    private static func nearbyCandidates(_ tracks: [Track], input: RankingInput) -> [Track] {
        tracks
            .filter { matchesTaste($0, input: input, nearby: true) && !matchesTaste($0, input: input, nearby: false) }
            .sorted { lhs, rhs in
                let left = score(lhs, input: input)
                let right = score(rhs, input: input)
                if left != right { return left > right }
                return lhs.id < rhs.id
            }
    }

    static func matchesTaste(_ track: Track, input: RankingInput, nearby: Bool) -> Bool {
        let favorites = input.profile.favoriteGenres
        if favorites.isEmpty { return true }
        let trackGenres = Set(track.genres)
        if !trackGenres.isDisjoint(with: Set(favorites)) { return true }
        if nearby {
            let nearbyGenres = Set(favorites.flatMap(\.nearby))
            return !trackGenres.isDisjoint(with: nearbyGenres)
        }
        return false
    }

    static func score(_ track: Track, input: RankingInput) -> Double {
        var value = 1.0
        let favorites = Set(input.profile.favoriteGenres)
        if !Set(track.genres).isDisjoint(with: favorites) { value += 4 }
        if input.profile.favoriteArtistIDs.contains(track.artistId) { value += 3 }
        if input.follows.contains(track.artistId) { value += 2 }

        if input.profile.canUseBehavioralSignals {
            let savedIDs = Set(input.saved.map(\.trackID))
            if savedIDs.contains(track.id) { value += 1.5 }
            let savedTracks = input.tracks.filter { savedIDs.contains($0.id) }
            let savedTags = Set(savedTracks.flatMap { $0.descriptors + [$0.primaryGenre] + ($0.secondaryGenre.map { [$0] } ?? []) })
            let trackTags = Set(track.descriptors + [track.primaryGenre] + (track.secondaryGenre.map { [$0] } ?? []))
            value += Double(savedTags.intersection(trackTags).count) * 0.6

            let revisited = input.saved.contains { $0.trackID == track.id && $0.lastRevisitedAt != nil }
            if revisited { value += 0.8 }

            if let skips = input.skipCounts[track.primaryGenre], skips >= 3 {
                value -= 0.7
            }
        }

        // Lower exposure gets a small lift so reserved logic is not the only path.
        value += max(0, 2.0 - Double(exposure(track, input: input)) / 50.0)
        return value
    }

    private static func exposure(_ track: Track, input: RankingInput) -> Int {
        input.artists.first(where: { $0.id == track.artistId })?.weeklyListeners ?? 0
    }

    private static func append(_ candidates: [Track], into chosen: inout [Track], usedArtists: inout Set<String>, limit: Int) {
        var added = 0
        for track in candidates where added < limit {
            if usedArtists.contains(track.artistId) { continue }
            if chosen.contains(where: { $0.id == track.id }) { continue }
            chosen.append(track)
            usedArtists.insert(track.artistId)
            added += 1
        }
    }

    private static func mix(_ tracks: [Track], seed: String) -> [Track] {
        var items = tracks
        var generator = SeededGenerator(seed: seed)
        items.shuffle(using: &generator)
        return items
    }
}

struct SeededGenerator: RandomNumberGenerator {
    private var state: UInt64

    init(seed: String) {
        var hash: UInt64 = 5381
        for byte in seed.utf8 {
            hash = ((hash << 5) &+ hash) &+ UInt64(byte)
        }
        state = hash == 0 ? 0x9E3779B97F4A7C15 : hash
    }

    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133111EB
        return z ^ (z >> 31)
    }
}
