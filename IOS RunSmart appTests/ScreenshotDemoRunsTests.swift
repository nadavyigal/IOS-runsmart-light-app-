import XCTest
@testable import IOS_RunSmart_app

/// App Store screenshot fixtures: no Garmin or HealthKit sources, nothing
/// today, and three runs on the Park Loop saved route for the comparison card.
final class ScreenshotDemoRunsTests: XCTestCase {
    func testScreenshotRunsAreAllRecordedInCoachRunner() {
        let runs = RunSmartDemoData.screenshotRecordedRuns
        XCTAssertEqual(runs.count, 8)
        XCTAssertTrue(runs.allSatisfy { $0.source == .runSmart })
        XCTAssertTrue(runs.allSatisfy { $0.providerActivityID == nil })
    }

    func testNoScreenshotRunIsToday() {
        let calendar = Calendar.current
        XCTAssertFalse(RunSmartDemoData.screenshotRecordedRuns.contains { calendar.isDateInToday($0.startedAt) })
    }

    func testThreeScreenshotRunsFollowTheSavedRoute() {
        let onRoute = RunSmartDemoData.screenshotRecordedRuns.filter { !$0.routePoints.isEmpty }
        XCTAssertEqual(onRoute.count, 3)
        for run in onRoute {
            XCTAssertEqual(run.distanceMeters, 5_200, accuracy: 0.5)
            XCTAssertEqual(run.routePoints.first?.timestamp, run.startedAt)
            XCTAssertEqual(run.routePoints.last?.timestamp.timeIntervalSince1970 ?? 0,
                           run.endedAt.timeIntervalSince1970, accuracy: 0.5)
        }
    }

    func testScreenshotModeIsOffInTests() {
        XCTAssertFalse(RunSmartDemoMode.isScreenshotMode)
    }
}
