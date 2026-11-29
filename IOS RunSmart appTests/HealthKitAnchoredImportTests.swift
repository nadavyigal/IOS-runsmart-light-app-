import XCTest
@testable import IOS_RunSmart_app

final class HealthKitAnchoredImportTests: XCTestCase {
    private final class MemoryAnchors: HealthKitAnchorStoring {
        var values: [String: Data] = [:]
        var log: [String]
        init(log: [String] = []) { self.log = log }
        func workoutAnchorData(accountKey: String) -> Data? { values[accountKey] }
        func setWorkoutAnchorData(_ data: Data?, accountKey: String) {
            log.append("save-anchor")
            values[accountKey] = data
        }
    }

    private struct FakeWorkout: Equatable { var id: String; var start: Date }

    func testAnchorIsSavedOnlyAfterStagingAndHiding() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("old".utf8)

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            fetch: { previous in
                XCTAssertEqual(previous, Data("old".utf8))
                return HealthKitAnchoredChanges(workouts: [FakeWorkout(id: "w1", start: Date())], deletedWorkoutIDs: ["gone"], newAnchorData: Data("new".utf8))
            },
            stage: { workouts, isFirst in
                anchors.log.append("stage")
                XCTAssertFalse(isFirst)
                return workouts.count
            },
            hideDeleted: { ids in
                anchors.log.append("hide")
                return ids.count
            }
        )

        XCTAssertEqual(anchors.log, ["stage", "hide", "save-anchor"])
        XCTAssertEqual(anchors.values["user-a"], Data("new".utf8))
        XCTAssertEqual(outcome, .init(stagedCount: 1, hiddenCount: 1, anchorSaved: true, readFailed: false, wasFirstImport: false))
    }

    func testFailedReadKeepsTheOldAnchor() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("old".utf8)
        var staged = false

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            fetch: { (_: Data?) -> HealthKitAnchoredChanges<FakeWorkout>? in nil },
            stage: { _, _ in staged = true; return 0 },
            hideDeleted: { _ in 0 }
        )

        XCTAssertTrue(outcome.readFailed)
        XCTAssertFalse(staged)
        XCTAssertEqual(anchors.values["user-a"], Data("old".utf8))
        XCTAssertFalse(anchors.log.contains("save-anchor"))
    }

    func testAnchorsArePerAccount() async {
        let anchors = MemoryAnchors()
        anchors.values["user-a"] = Data("a-anchor".utf8)
        var seenPrevious: Data?? = .none

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-b",
            anchors: anchors,
            fetch: { previous in
                seenPrevious = .some(previous)
                return HealthKitAnchoredChanges<FakeWorkout>(workouts: [], deletedWorkoutIDs: [], newAnchorData: Data("b-anchor".utf8))
            },
            stage: { _, _ in 0 },
            hideDeleted: { _ in 0 }
        )

        XCTAssertEqual(seenPrevious, .some(nil))
        XCTAssertTrue(outcome.wasFirstImport)
        XCTAssertEqual(anchors.values["user-a"], Data("a-anchor".utf8))
        XCTAssertEqual(anchors.values["user-b"], Data("b-anchor".utf8))
    }

    func testDeletionsAreIgnoredOnTheFirstImport() async {
        let anchors = MemoryAnchors()
        var hideCalled = false

        let outcome = await HealthKitAnchoredImport.run(
            accountKey: "user-a",
            anchors: anchors,
            fetch: { _ in HealthKitAnchoredChanges<FakeWorkout>(workouts: [], deletedWorkoutIDs: ["old-delete"], newAnchorData: Data("a".utf8)) },
            stage: { _, isFirst in XCTAssertTrue(isFirst); return 0 },
            hideDeleted: { _ in hideCalled = true; return 1 }
        )

        XCTAssertFalse(hideCalled)
        XCTAssertEqual(outcome.hiddenCount, 0)
    }

    func testAccountKeyIsLowercasedUUIDOrGuest() {
        let id = UUID(uuidString: "6F9619FF-8B86-D011-B42D-00C04FC964FF")!
        XCTAssertEqual(HealthKitAnchoredImport.accountKey(for: id), "6f9619ff-8b86-d011-b42d-00c04fc964ff")
        XCTAssertEqual(HealthKitAnchoredImport.accountKey(for: nil), "guest")
    }

    func testFirstImportKeepsTheNewest100From180Days() {
        let now = Date(timeIntervalSince1970: 1_780_000_000)
        let day: TimeInterval = 86_400
        var workouts = (0..<150).map { FakeWorkout(id: "recent-\($0)", start: now.addingTimeInterval(-Double($0) * day / 2)) }
        workouts.append(FakeWorkout(id: "too-old", start: now.addingTimeInterval(-200 * day)))

        let selected = HealthKitAnchoredImport.firstImportSelection(
            workouts.shuffled(), startDate: \.start, now: now, lookbackDays: 180, limit: 100
        )

        XCTAssertEqual(selected.count, 100)
        XCTAssertEqual(selected.first?.id, "recent-0")
        XCTAssertFalse(selected.contains { $0.id == "too-old" })
        XCTAssertEqual(selected, selected.sorted { $0.start > $1.start })
    }

    func testBackgroundWakeOnlySavesASuccessfulStatus() {
        let failed = ConnectedDeviceStatus(provider: "HealthKit", state: .error, lastSuccessfulSync: nil, permissions: [], message: "Apple Health could not be read.")
        let waiting = ConnectedDeviceStatus(provider: "HealthKit", state: .connected, lastSuccessfulSync: nil, permissions: [], message: "Open the app once.")
        let synced = ConnectedDeviceStatus(provider: "HealthKit", state: .connected, lastSuccessfulSync: Date(), permissions: [], message: "Imported 1")

        XCTAssertFalse(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .background, status: failed))
        XCTAssertFalse(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .background, status: waiting))
        XCTAssertTrue(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .background, status: synced))
        XCTAssertTrue(HealthKitBackgroundStatusPolicy.shouldSaveDeviceStatus(trigger: .manual, status: failed))
    }
}
