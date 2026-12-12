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
        XCTAssertEqual(sourceLabel, "RunSmart")
        XCTAssertEqual(reportTitle, "RunSmart Run Report")

        let displayLabel = RunSmartAttribution.displaySourceLabel(for: run)
        XCTAssertEqual(displayLabel, "CoachRunner")
        XCTAssertFalse(displayLabel.contains("RunSmart"))
        XCTAssertFalse(RunSmartAttribution.displayReportTitle(reportTitle).contains("RunSmart"))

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

    func testGeneratedRunSmartReportStoresRawSourceAndShowsCoachRunnerTitle() {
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
        let report = SupabaseRunSmartServices.fallbackRunReport(for: run, recentRuns: [], upcomingWorkouts: [])
        XCTAssertEqual(report.source, "RunSmart")
        XCTAssertEqual(report.title, "RunSmart Run Report")
        XCTAssertEqual(report.displayTitle, "CoachRunner Run Report")
        XCTAssertEqual(report.displaySource, "CoachRunner")
        XCTAssertFalse(report.displayTitle.contains("RunSmart"))
        XCTAssertFalse(report.displaySource.contains("RunSmart"))
    }

    func testPlanExplanationEvidenceUsesDisplayName() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        let now = Date(timeIntervalSince1970: 1_778_144_400)
        let workout = WorkoutSummary(
            id: UUID(),
            scheduledDate: now,
            planID: nil,
            weekday: "",
            date: "",
            kind: .easy,
            title: "Easy Run",
            distance: "5.0 km",
            detail: "",
            isToday: true,
            isComplete: false
        )
        let plan = TrainingPlanSnapshot(
            id: UUID(),
            title: "10K Build",
            startDate: now.addingTimeInterval(-7 * 86_400),
            endDate: now.addingTimeInterval(30 * 86_400),
            totalWeeks: 8,
            planType: "10K"
        )
        let recovery = RecoverySnapshot(readiness: 74, bodyBattery: 70, sleep: "7h", hrv: "Stable", stress: "Low", recommendation: "Ready.")
        let recommendation = TodayRecommendation(readiness: 74, readinessLabel: "Ready", workoutTitle: "Easy Run", distance: "5.0 km", pace: "6:00 /km", elevation: "--", coachMessage: "")

        func explanation(for run: RecordedRun) -> PlanExplanation {
            PlanExplanation.make(
                activePlan: plan,
                todayWorkout: workout,
                weekWorkouts: [workout],
                nextWorkouts: [workout],
                recentRuns: [run],
                recovery: recovery,
                recommendation: recommendation,
                now: now,
                calendar: calendar
            )
        }

        let garmin = RecordedRun(
            id: UUID(),
            providerActivityID: "garmin-1",
            source: .garmin,
            startedAt: now.addingTimeInterval(-3_600),
            endedAt: now.addingTimeInterval(-1_800),
            distanceMeters: 6_400,
            movingTimeSeconds: 2_200,
            averagePaceSecondsPerKm: 344,
            averageHeartRateBPM: 150,
            routePoints: [],
            syncedAt: nil
        )
        let healthKit = RecordedRun(
            id: UUID(),
            providerActivityID: "hk-1",
            source: .healthKit,
            startedAt: now.addingTimeInterval(-86_400),
            endedAt: now.addingTimeInterval(-84_600),
            distanceMeters: 5_000,
            movingTimeSeconds: 1_800,
            averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: 140,
            routePoints: [],
            syncedAt: nil
        )
        let native = RecordedRun(
            id: UUID(),
            providerActivityID: nil,
            source: .runSmart,
            startedAt: now.addingTimeInterval(-3_600),
            endedAt: now.addingTimeInterval(-1_800),
            distanceMeters: 5_000,
            movingTimeSeconds: 1_800,
            averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: 148,
            routePoints: [],
            syncedAt: nil
        )

        let garminEvidence = explanation(for: garmin).evidence
        let healthEvidence = explanation(for: healthKit).evidence
        let nativeEvidence = explanation(for: native).evidence
        XCTAssertTrue(garminEvidence.contains(RunSmartDataSource.garmin.displayName), garminEvidence)
        XCTAssertTrue(healthEvidence.contains(RunSmartDataSource.healthKit.displayName), healthEvidence)
        XCTAssertFalse(garminEvidence.contains("RunSmart"), garminEvidence)
        XCTAssertFalse(healthEvidence.contains("RunSmart"), healthEvidence)
        XCTAssertFalse(nativeEvidence.contains("RunSmart"), nativeEvidence)
        XCTAssertFalse(garminEvidence.contains("CoachRunner"), garminEvidence)
    }
}
