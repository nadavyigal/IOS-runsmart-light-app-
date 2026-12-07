import XCTest
@testable import IOS_RunSmart_app

final class HealthKitSourceAppTests: XCTestCase {
    private let app = "com.runsmart.lite"

    func testAppleWatchAndIPhoneWorkout() {
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.apple.health.81AB6B6E-1C1E-4F2C-9E2A-5B0F6C7D8E9F", appBundleIdentifier: app), .appleWatch)
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.apple.workout", appBundleIdentifier: app), .appleWatch)
    }

    func testManualHealthAppEntryIsOther() {
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.apple.Health", appBundleIdentifier: app), .other)
    }

    func testGarminConnect() {
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.garmin.connect.mobile", appBundleIdentifier: app), .garminConnect)
    }

    func testStrava() {
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.strava.stravaride", appBundleIdentifier: app), .strava)
    }

    func testRunSmartPhoneAndWatchApp() {
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.runsmart.lite", appBundleIdentifier: app), .runsmart)
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.runsmart.lite.watchkitapp", appBundleIdentifier: app), .runsmart)
    }

    func testUnknownMissingAndLookalikeIDsAreOther() {
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.nike.nikeplus-gps", appBundleIdentifier: app), .other)
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: nil, appBundleIdentifier: app), .other)
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "  ", appBundleIdentifier: app), .other)
        // A prefix match must stop at a dot: this is not our app.
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.runsmart.literally", appBundleIdentifier: app), .other)
        XCTAssertEqual(HealthKitSourceApp.classify(bundleIdentifier: "com.garminfake.app", appBundleIdentifier: app), .other)
    }

    func testRawValuesAreTheAnalyticsNames() {
        XCTAssertEqual(HealthKitSourceApp.allCases.map(\.rawValue), ["apple_watch", "garmin_connect", "strava", "runsmart", "other"])
    }
}
