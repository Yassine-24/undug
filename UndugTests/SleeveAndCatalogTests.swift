import XCTest
@testable import undug

final class SleeveAndCatalogTests: XCTestCase {
    func testPlaceholderSeedIsStableAndDistinct() {
        let first = StableSeed.hash("Nia Rowe|nia-rowe-first-take")
        let again = StableSeed.hash("Nia Rowe|nia-rowe-first-take")
        let other = StableSeed.hash("Rio Paloma|rio-paloma-brushed-snare")
        XCTAssertEqual(first, again)
        XCTAssertNotEqual(first, other)
    }

    func testTrackDecodesMissingExcerptStart() throws {
        let json = """
        {
          "id": "t1",
          "artistId": "a1",
          "title": "Song",
          "primaryGenre": "rap",
          "descriptors": [],
          "explicit": false,
          "unreleased": true,
          "clip": "t1.m4a",
          "durationSeconds": 30,
          "status": "approved",
          "territories": ["US"]
        }
        """.data(using: .utf8)!
        let track = try JSONDecoder().decode(Track.self, from: json)
        XCTAssertEqual(track.excerptStartSeconds, 0)
        XCTAssertNil(track.coverArt)
    }

    func testTrackDecodesExcerptStart() throws {
        let json = """
        {
          "id": "t1",
          "artistId": "a1",
          "title": "Song",
          "primaryGenre": "rap",
          "descriptors": [],
          "explicit": false,
          "unreleased": true,
          "clip": "t1.m4a",
          "durationSeconds": 30,
          "status": "approved",
          "territories": ["US"],
          "excerptStartSeconds": 4.5
        }
        """.data(using: .utf8)!
        let track = try JSONDecoder().decode(Track.self, from: json)
        XCTAssertEqual(track.excerptStartSeconds, 4.5)
    }
}
