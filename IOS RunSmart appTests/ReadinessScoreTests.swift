import XCTest
@testable import IOS_RunSmart_app

@MainActor
final class ReadinessScoreTests: XCTestCase {
    private func snapshot(sleepHours: Double? = nil, hrv: Double? = nil, restingHR: Int? = nil, steps: Int? = 9000) -> HealthKitDailySnapshot {
        HealthKitDailySnapshot(
            date: Date(timeIntervalSince1970: 1_780_000_000),
            steps: steps,
            restingHeartRateBPM: restingHR,
            hrvMilliseconds: hrv,
            sleepSeconds: sleepHours.map { $0 * 3600 },
            activeEnergyKilocalories: 400
        )
    }

    func testNoRecoveryInputsMeansNoScore() {
        // Steps and energy alone say nothing about recovery.
        XCTAssertEqual(ReadinessScore.fromHealth(snapshot()), 0)
    }

    func testHealthScoreUsesOnlyRealInputs() {
        // 65 + 15 (7h+ sleep) + 10 (HRV 50+) + 6 (resting <= 55) = 96, capped at 95.
        XCTAssertEqual(ReadinessScore.fromHealth(snapshot(sleepHours: 7.5, hrv: 60, restingHR: 50)), 95)
        // 65 - 8 (short sleep) = 57.
        XCTAssertEqual(ReadinessScore.fromHealth(snapshot(sleepHours: 5)), 57)
    }

    func testTodayPrefersGarminBodyBattery() {
        let today = ReadinessScore.today(bodyBattery: 82, health: snapshot(sleepHours: 5))
        XCTAssertEqual(today.score, 82)
        XCTAssertEqual(today.label, "Ready to train")
    }

    func testTodayFallsBackToHealthSignals() {
        let today = ReadinessScore.today(bodyBattery: nil, health: snapshot(sleepHours: 5))
        XCTAssertEqual(today.score, 57)
        XCTAssertEqual(today.label, "Low recovery signals")
    }

    func testTodayShowsNoScoreWithoutRecoveryData() {
        // Before this fix: 72 + weekly km, with no health input at all.
        let withoutHealth = ReadinessScore.today(bodyBattery: nil, health: nil)
        XCTAssertEqual(withoutHealth.score, 0)
        XCTAssertEqual(withoutHealth.label, ReadinessScore.noDataLabel)

        let withEmptyHealth = ReadinessScore.today(bodyBattery: nil, health: snapshot())
        XCTAssertEqual(withEmptyHealth.score, 0)
        XCTAssertEqual(withEmptyHealth.label, ReadinessScore.noDataLabel)
    }

    func testRecoveryDashboardShowsNoDataInsteadOfZero() {
        XCTAssertEqual(RecoveryDashboardView.readinessDisplay(0).value, "--")
        XCTAssertEqual(RecoveryDashboardView.readinessDisplay(0).label, "NOT ENOUGH DATA")
        XCTAssertEqual(RecoveryDashboardView.readinessDisplay(82).value, "82")
        XCTAssertEqual(RecoveryDashboardView.readinessDisplay(82).label, "READY TO TRAIN")
        XCTAssertEqual(RecoveryDashboardView.readinessDisplay(40).label, "RECOVERY FIRST")
    }
}
