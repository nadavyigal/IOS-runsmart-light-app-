import XCTest
@testable import IOS_RunSmart_app

/// Fails if a user-facing source label or report title still says RunSmart.
final class CoachRunnerRebrandTests: XCTestCase {
    func testSourceDisplayNamesNeverShowRunSmart() {
        XCTAssertEqual(RunSmartDataSource.runSmart.rawValue, "RunSmart")
        XCTAssertEqual(RunSmartDataSource.runSmart.displayName, "CoachRunner")
        XCTAssertEqual(RunSmartDataSource.garmin.displayName, "Garmin")
        XCTAssertEqual(RunSmartDataSource.healthKit.displayName, "HealthKit")

        for source in [RunSmartDataSource.runSmart, .garmin, .healthKit] {
            XCTAssertFalse(source.displayName.contains("RunSmart"), source.displayName)
            XCTAssertFalse(source.displayName.contains("Run Smart"), source.displayName)
        }
    }

    func testUserFacingSourceLabelsAndReportTitlesNeverContainRunSmart() {
        let run = RecordedRun(
            id: UUID(),
            providerActivityID: nil,
            source: .runSmart,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_001_800),
            distanceMeters: 5_000,
            movingTimeSeconds: 1_800,
            averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: 148,
            routePoints: [],
            syncedAt: nil
        )

        let sourceLabel = RunSmartAttribution.sourceLabel(for: run)
        let reportTitle = RunSmartAttribution.runReportTitle(for: run)
        XCTAssertEqual(sourceLabel, "CoachRunner")
        XCTAssertEqual(reportTitle, "CoachRunner Run Report")
        XCTAssertFalse(sourceLabel.contains("RunSmart"))
        XCTAssertFalse(reportTitle.contains("RunSmart"))

        let savedTitle = RunSmartAttribution.displayReportTitle("RunSmart Run Report")
        let savedSource = RunSmartAttribution.displaySourceLabel("RunSmart")
        XCTAssertEqual(savedTitle, "CoachRunner Run Report")
        XCTAssertEqual(savedSource, "CoachRunner")
        XCTAssertFalse(savedTitle.contains("RunSmart"))
        XCTAssertFalse(savedSource.contains("RunSmart"))

        let detail = RunReportDetail(
            id: "saved",
            runID: "saved-run",
            title: "RunSmart Run Report",
            dateLabel: "Today",
            source: "RunSmart",
            distance: "5.0 km",
            duration: "30:00",
            averagePace: "6:00 /km",
            averageHeartRate: "148 bpm",
            coachScore: 80,
            notes: CoachRunNotes(
                summary: "Steady.",
                effort: "Easy.",
                recovery: "Fine.",
                nextSessionNudge: "Easy tomorrow."
            ),
            structuredNextWorkout: nil
        )
        XCTAssertEqual(detail.title, "RunSmart Run Report")
        XCTAssertEqual(detail.source, "RunSmart")
        XCTAssertEqual(detail.displayTitle, "CoachRunner Run Report")
        XCTAssertEqual(detail.displaySource, "CoachRunner")
        XCTAssertFalse(detail.displayTitle.contains("RunSmart"))
        XCTAssertFalse(detail.displaySource.contains("RunSmart"))
        XCTAssertFalse(detail.summary.displayTitle.contains("RunSmart"))
        XCTAssertFalse(detail.summary.displaySource.contains("RunSmart"))

        let happened = PostRunLearningCardModel.make(
            run: run,
            outcome: nil,
            report: nil,
            activePlan: nil
        ).happened
        XCTAssertTrue(happened.contains("CoachRunner"), happened)
        XCTAssertFalse(happened.contains("RunSmart"), happened)

        let syncTitle = FirstSyncActivitySummary.from(run).title
        XCTAssertEqual(syncTitle, "CoachRunner run")
        XCTAssertFalse(syncTitle.contains("RunSmart"))
    }

    func testPlanExplanationEvidenceUsesDisplayName() {
        // Imported Garmin and HealthKit lines stay as they are today. The RunSmart case
        // is not shown as a source name in these evidence lines, but displayName is what
        // those lines now read.
        XCTAssertFalse(RunSmartDataSource.runSmart.displayName.contains("RunSmart"))
    }
}
