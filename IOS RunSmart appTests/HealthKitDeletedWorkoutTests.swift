import XCTest
@testable import IOS_RunSmart_app

@MainActor
final class HealthKitDeletedWorkoutTests: XCTestCase {
    private func healthRun(providerID: String, source: RunSmartDataSource = .healthKit) -> RecordedRun {
        RecordedRun(
            id: HealthKitRecordedRunMapper.stableUUID(for: providerID + source.rawValue),
            providerActivityID: providerID,
            source: source,
            startedAt: Date(timeIntervalSince1970: 1_780_000_000),
            endedAt: Date(timeIntervalSince1970: 1_780_001_800),
            distanceMeters: 5_000,
            movingTimeSeconds: 1_800,
            averagePaceSecondsPerKm: 360,
            averageHeartRateBPM: 150,
            routePoints: [],
            syncedAt: nil
        )
    }

    func testDeletedHealthWorkoutHidesTheMatchingLocalRunOnce() {
        let store = RunSmartLocalStore.shared
        let providerID = "HK-DELETED-\(UUID().uuidString)"
        let run = healthRun(providerID: providerID)
        store.saveRun(run)
        defer { store.removeRun(run) }

        XCTAssertTrue(store.hideDeletedHealthWorkout(providerActivityID: providerID))
        XCTAssertTrue(store.isRunHidden(run))
        XCTAssertFalse(store.hideDeletedHealthWorkout(providerActivityID: providerID), "already hidden")
    }

    func testDeletionOnlyTouchesHealthKitRuns() {
        let store = RunSmartLocalStore.shared
        let providerID = "SHARED-ID-\(UUID().uuidString)"
        let garminRun = healthRun(providerID: providerID, source: .garmin)
        store.saveRun(garminRun)
        defer { store.removeRun(garminRun) }

        XCTAssertFalse(store.hideDeletedHealthWorkout(providerActivityID: providerID))
        XCTAssertFalse(store.isRunHidden(garminRun))
    }

    func testUnknownDeletedWorkoutChangesNothing() {
        XCTAssertFalse(RunSmartLocalStore.shared.hideDeletedHealthWorkout(providerActivityID: "HK-NEVER-IMPORTED-\(UUID().uuidString)"))
    }

    func testAnchorRoundTripsPerAccountAndClears() {
        let store = RunSmartLocalStore.shared
        let accountA = "test-account-\(UUID().uuidString)"
        let accountB = "test-account-\(UUID().uuidString)"
        defer {
            store.setWorkoutAnchorData(nil, accountKey: accountA)
            store.setWorkoutAnchorData(nil, accountKey: accountB)
        }

        store.setWorkoutAnchorData(Data([1, 2, 3]), accountKey: accountA)

        XCTAssertEqual(store.workoutAnchorData(accountKey: accountA), Data([1, 2, 3]))
        XCTAssertNil(store.workoutAnchorData(accountKey: accountB))
        store.setWorkoutAnchorData(nil, accountKey: accountA)
        XCTAssertNil(store.workoutAnchorData(accountKey: accountA))
    }

    func testMapperKeepsTheSourceLocallyAndClassifiesIt() {
        let snapshot = HealthKitWorkoutSnapshot(
            uuid: UUID(),
            startedAt: Date(timeIntervalSince1970: 1_780_000_000),
            endedAt: Date(timeIntervalSince1970: 1_780_001_800),
            duration: 1_800,
            distanceMeters: 5_000,
            averageHeartRateBPM: nil,
            routePoints: [],
            sourceBundleID: "com.garmin.connect.mobile"
        )

        let run = HealthKitRecordedRunMapper.recordedRun(from: snapshot)

        XCTAssertEqual(run.source, .healthKit)
        XCTAssertEqual(run.healthSourceBundleID, "com.garmin.connect.mobile")
        XCTAssertEqual(run.healthSourceApp, .garminConnect)
        // Attribution rule (2026-06-22): a HealthKit row never carries a Garmin device label.
        XCTAssertNil(run.sourceDeviceName)
    }
}
