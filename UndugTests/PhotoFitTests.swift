import XCTest
@testable import undug

final class PhotoFitTests: XCTestCase {
    func testSquarePhotoKeepsTheFullFrameOnASquareCard() {
        let window = PhotoFit.cropWindow(imageSize: CGSize(width: 1024, height: 1024))
        XCTAssertEqual(window.height, 1, accuracy: 0.001)
        XCTAssertEqual(window.width, 1, accuracy: 0.001)
        XCTAssertEqual(window.minX, 0, accuracy: 0.001)
        XCTAssertEqual(window.minY, 0, accuracy: 0.001)
        XCTAssertFalse(PhotoFit.usesCoverFallback(pixelSize: CGSize(width: 1024, height: 1024)))
    }

    func testTallPortraitAnchorsTowardTheUpperThird() {
        let window = PhotoFit.cropWindow(imageSize: CGSize(width: 720, height: 1280))
        XCTAssertEqual(window.width, 1, accuracy: 0.001)
        XCTAssertEqual(window.height, 0.5625, accuracy: 0.001)
        XCTAssertEqual(window.minY, (1.0 / 3.0) - 0.28125, accuracy: 0.001)
        XCTAssertLessThan(window.midY, 0.5)
        XCTAssertFalse(PhotoFit.usesCoverFallback(pixelSize: CGSize(width: 720, height: 1280)))
    }

    func testWideLandscapeFallsBackToTheCoverLayout() {
        XCTAssertTrue(PhotoFit.usesCoverFallback(pixelSize: CGSize(width: 1280, height: 720)))
    }

    func testOffCenterSubjectStillUsesTheTopAnchoredCrop() {
        let size = CGSize(width: 864, height: 1152)
        XCTAssertFalse(PhotoFit.usesCoverFallback(pixelSize: size))
        let window = PhotoFit.cropWindow(imageSize: size)
        XCTAssertEqual(window, CGRect(x: 0, y: 0, width: 1, height: 0.75))
    }

    func testTinyLowResPhotoFallsBackToTheCoverLayout() {
        XCTAssertTrue(PhotoFit.usesCoverFallback(pixelSize: CGSize(width: 72, height: 72)))
    }

    func testCropWindowStaysInsideTheImage() {
        let sizes = [
            CGSize(width: 900, height: 1400),
            CGSize(width: 1000, height: 1000),
            CGSize(width: 800, height: 1000)
        ]
        for size in sizes {
            let window = PhotoFit.cropWindow(imageSize: size)
            XCTAssertGreaterThanOrEqual(window.minX, -0.0001)
            XCTAssertGreaterThanOrEqual(window.minY, -0.0001)
            XCTAssertLessThanOrEqual(window.maxX, 1.0001)
            XCTAssertLessThanOrEqual(window.maxY, 1.0001)
        }
    }

    func testReleaseLabels() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = ReleaseLabel.parse("2026-12-30", calendar: calendar)!
        XCTAssertNil(ReleaseLabel.text(for: nil, now: now, calendar: calendar))
        XCTAssertEqual(ReleaseLabel.text(for: "2026-12-20", now: now, calendar: calendar), "Out now")
        XCTAssertEqual(ReleaseLabel.text(for: "2027-01-12", now: now, calendar: calendar), "Out Jan 12")
        XCTAssertEqual(ReleaseLabel.text(for: "2024-03-08", now: now, calendar: calendar), "2024")
    }

    func testSleeveFallsBackFromCoverToProfileThenPlaceholder() {
        let cover = SleeveChoice.art(
            coverName: "cover.jpg",
            coverAvailable: true,
            profileName: "profile.jpg",
            profileAvailable: true,
            seed: "track",
            monogram: "NV"
        )
        XCTAssertEqual(cover.imageName, "cover.jpg")
        XCTAssertFalse(cover.profileStyled)

        let profile = SleeveChoice.art(
            coverName: nil,
            coverAvailable: false,
            profileName: "profile.jpg",
            profileAvailable: true,
            seed: "track",
            monogram: "NV"
        )
        XCTAssertEqual(profile.imageName, "profile.jpg")
        XCTAssertTrue(profile.profileStyled)

        let placeholder = SleeveChoice.art(
            coverName: "",
            coverAvailable: false,
            profileName: "",
            profileAvailable: false,
            seed: "track",
            monogram: "NV"
        )
        XCTAssertNil(placeholder.imageName)
    }
}
