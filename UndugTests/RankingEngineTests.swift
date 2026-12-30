import XCTest
@testable import undug

final class RankingEngineTests: XCTestCase {
    func testOneTrackPerArtistAndReservedLowExposure() {
        let artists = [
            Artist(id: "low", name: "Low", city: "A", bio: "", genres: ["rap"], weeklyListeners: 1, verified: true, artwork: "low.png"),
            Artist(id: "mid", name: "Mid", city: "A", bio: "", genres: ["rap"], weeklyListeners: 20, verified: true, artwork: "mid.png"),
            Artist(id: "high", name: "High", city: "A", bio: "", genres: ["rap"], weeklyListeners: 90, verified: true, artwork: "high.png"),
            Artist(id: "rnb", name: "Rnb", city: "A", bio: "", genres: ["R&B"], weeklyListeners: 4, verified: true, artwork: "rnb.png"),
            Artist(id: "edm", name: "Edm", city: "A", bio: "", genres: ["EDM"], weeklyListeners: 2, verified: true, artwork: "edm.png")
        ]
        let tracks = artists.flatMap { artist in
            [
                track(id: "\(artist.id)-1", artist: artist.id, genre: artist.genres[0]),
                track(id: "\(artist.id)-2", artist: artist.id, genre: artist.genres[0])
            ]
        }
        var profile = ListenerProfile.empty
        profile.ageBand = .adult
        profile.favoriteGenres = [.rap]
        profile.behavioralPersonalizationEnabled = true
        profile.onboardingComplete = true

        let picks = RankingEngine.build(
            RankingInput(
                artists: artists,
                tracks: tracks,
                profile: profile,
                saved: [],
                follows: [],
                blocked: [],
                skipCounts: [:],
                heard: [:],
                excludedTrackIDs: [],
                excludedArtistIDs: [],
                count: 5,
                now: Date()
            )
        )

        XCTAssertEqual(Set(picks.map(\.artistId)).count, picks.count)
        XCTAssertFalse(picks.contains(where: { $0.artistId == "edm" }), "A rap listener should not be filled with unrelated EDM")
        XCTAssertTrue(picks.contains(where: { $0.artistId == "low" }), "Low-exposure matching artists should be able to appear")

        let again = RankingEngine.build(
            RankingInput(
                artists: artists,
                tracks: tracks,
                profile: profile,
                saved: [],
                follows: [],
                blocked: [],
                skipCounts: [:],
                heard: [:],
                excludedTrackIDs: [],
                excludedArtistIDs: [],
                count: 5,
                now: Date()
            )
        )
        XCTAssertEqual(picks.map(\.id), again.map(\.id), "The same day's crate should stay stable")
    }

    func testTeenPersonalizationOffIgnoresSaves() {
        var teen = ListenerProfile.empty
        teen.ageBand = .teen
        teen.behavioralPersonalizationEnabled = false
        XCTAssertFalse(teen.canUseBehavioralSignals)

        var optedIn = teen
        optedIn.behavioralPersonalizationEnabled = true
        XCTAssertTrue(optedIn.canUseBehavioralSignals)
    }

    private func track(id: String, artist: String, genre: String) -> Track {
        Track(
            id: id,
            artistId: artist,
            title: id,
            primaryGenre: genre,
            secondaryGenre: nil,
            descriptors: ["melodic"],
            explicit: false,
            unreleased: false,
            plannedReleaseDate: nil,
            releaseURL: nil,
            clip: "\(id).m4a",
            durationSeconds: 30,
            status: .approved,
            territories: ["US"]
        )
    }
}
