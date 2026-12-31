import XCTest
@testable import undug

final class CrateRecapTests: XCTestCase {
    func testBarelyHeardSkipsSurfaceFirst() {
        let decisions = [
            CrateDecision(trackID: "heard", dug: false, listenSeconds: 8, extras: false),
            CrateDecision(trackID: "dug", dug: true, listenSeconds: 1, extras: false),
            CrateDecision(trackID: "brief", dug: false, listenSeconds: 1.4, extras: false),
            CrateDecision(trackID: "extra-skip", dug: false, listenSeconds: 0.5, extras: true)
        ]
        let skipped = CrateRecapLogic.skipped(decisions, extras: false)
        XCTAssertEqual(skipped.map(\.trackID), ["brief", "heard"])
        XCTAssertTrue(skipped[0].barelyHeard)
        XCTAssertFalse(skipped[1].barelyHeard)
        XCTAssertEqual(CrateRecapLogic.dug(decisions, extras: false).map(\.trackID), ["dug"])
    }

    func testSearchMatchesTitleOrArtist() {
        XCTAssertTrue(CrateRecapLogic.matches("porch", title: "Porch Light Cipher", artistName: "Mira Vale"))
        XCTAssertTrue(CrateRecapLogic.matches("mira", title: "Porch Light Cipher", artistName: "Mira Vale"))
        XCTAssertFalse(CrateRecapLogic.matches("copper", title: "Porch Light Cipher", artistName: "Mira Vale"))
        XCTAssertTrue(CrateRecapLogic.matches("  ", title: "Porch Light Cipher", artistName: "Mira Vale"))
    }
}

extension CrateRecapTests {
    func testTasteDirectory() {
        let matches = TasteDirectory.matches([.rnb,.trap], search: "", selected: [])
        XCTAssertEqual(matches.count,60)
        XCTAssertEqual(Set(matches.map(\.id)).count,60)
        XCTAssertTrue(matches.prefix(3).contains { $0.name == "Don Toliver" })
        XCTAssertEqual(TasteDirectory.matches([.rock], search: "marias", selected: []).first?.name, "The Marías")
        XCTAssertEqual(TasteDirectory.matches([.rock], search: "", selected: ["ref-drake"]).first?.id,"ref-drake")
    }

    func testReviewerFields() throws {
        let json = #"""
        {"id":"track","artistID":"artist","title":"Night Window","primaryGenre":"rap","secondaryGenre":"House","descriptors":["warm","night"],"explicit":true,"unreleased":false,"releaseURL":"https://example.com/song","plannedReleaseDate":"2030-01-02","bio":"About","rightsAttested":true,"contributors":"Poster","sampleDisclosure":"None","clipFileName":"clip.m4a","status":"pending","createdAt":"2026-12-30T19:30:22Z","artistProfile":{"id":"artist","name":"Poster","city":"Orlando","genres":["rap"],"bio":"About","weeklyListeners":0,"verified":true,"artwork":"art.jpg","links":"https://example.com"}}
        """#
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        let item = try decoder.decode(Submission.self, from: Data(json.utf8))
        XCTAssertEqual(item.artistProfile?.artist.city,"Orlando")
        XCTAssertEqual(item.secondaryGenre,.house)
        XCTAssertEqual(item.releaseURL,"https://example.com/song")
        XCTAssertEqual(item.artistProfile?.artist.links,"https://example.com")
    }
}
