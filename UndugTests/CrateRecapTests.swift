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
