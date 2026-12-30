import XCTest
@testable import undug

final class APIConfigTests: XCTestCase {
    private var suiteName = ""
    private var defaults: UserDefaults!
    private let live = "https://undug-api.onrender.com"
    private let local = "http://localhost:8787"

    override func setUp() {
        super.setUp()
        suiteName = "APIConfigTests.\(UUID().uuidString)"
        defaults = UserDefaults(suiteName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    private func resolved(allowsOverride: Bool = true) -> String {
        APIConfig.baseURL(in: defaults, allowsOverride: allowsOverride).absoluteString
    }

    func testDefaultsToLiveAPI() {
        XCTAssertEqual(resolved(), live)
        XCTAssertEqual(resolved(allowsOverride: false), live)
    }

    func testRequestPathsResolveAgainstLiveAPI() {
        let url = URL(string: "/health", relativeTo: APIConfig.defaultBaseURL)
        XCTAssertEqual(url?.absoluteString, "https://undug-api.onrender.com/health")
    }

    func testStaleLocalOverrideIsDropped() {
        let stale = [local, "http://localhost:8787/", "http://127.0.0.1:8787", "http://[::1]:8787",
                     "https://localhost:8787", "http://192.168.1.20:8787", "not a url", ""]
        for value in stale {
            defaults.removePersistentDomain(forName: suiteName)
            defaults.set(value, forKey: APIConfig.defaultsKey)
            XCTAssertEqual(resolved(), live, value)
            XCTAssertNil(defaults.string(forKey: APIConfig.defaultsKey), value)
        }
    }

    func testLegacyRemoteOverrideIsKept() {
        defaults.set("https://staging.example.com", forKey: APIConfig.defaultsKey)
        XCTAssertEqual(resolved(), "https://staging.example.com")
    }

    func testLocalOverrideSavedAfterMigrationPersists() {
        defaults.set(local, forKey: APIConfig.defaultsKey)
        XCTAssertEqual(resolved(), live)

        XCTAssertTrue(APIConfig.setBaseURL(local, in: defaults))
        XCTAssertEqual(resolved(), local)
        APIConfig.migrateLegacyOverride(in: defaults)
        XCTAssertEqual(resolved(), local)
    }

    func testOverrideSavedBeforeFirstReadPersists() {
        XCTAssertTrue(APIConfig.setBaseURL("  \(local)/ ", in: defaults))
        XCTAssertEqual(resolved(), local)
    }

    func testEmptyOrDefaultValueClearsOverride() {
        APIConfig.setBaseURL(local, in: defaults)
        XCTAssertTrue(APIConfig.setBaseURL("", in: defaults))
        XCTAssertEqual(resolved(), live)

        APIConfig.setBaseURL(local, in: defaults)
        XCTAssertTrue(APIConfig.setBaseURL(live + "/", in: defaults))
        XCTAssertNil(defaults.string(forKey: APIConfig.defaultsKey))
        XCTAssertEqual(resolved(), live)
    }

    func testInvalidValueKeepsCurrentOverride() {
        APIConfig.setBaseURL(local, in: defaults)
        for value in ["localhost:8787", "undug", "ftp://example.com", "http://"] {
            XCTAssertFalse(APIConfig.setBaseURL(value, in: defaults), value)
            XCTAssertEqual(resolved(), local, value)
        }
    }

    func testReleaseBuildsIgnoreOverride() {
        APIConfig.setBaseURL(local, in: defaults)
        XCTAssertEqual(resolved(allowsOverride: false), live)
    }
}
