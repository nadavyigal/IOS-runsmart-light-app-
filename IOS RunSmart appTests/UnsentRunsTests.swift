import XCTest
@testable import IOS_RunSmart_app

/// 1.3.3 review: the app now opens without a connection, so a run can be recorded there. Its one
/// upload failed and nothing tried again, unless the run matched a planned workout.
@MainActor
final class UnsentRunsTests: XCTestCase {
    private let now = Date(timeIntervalSince1970: 1_798_000_000)

    private func run(_ source: RunSmartDataSource = .runSmart, km: Double = 5, hoursAgo: Double, synced: Bool = false) -> RecordedRun {
        let start = now.addingTimeInterval(-hoursAgo * 3_600)
        return RecordedRun(
            id: UUID(), providerActivityID: source == .runSmart ? nil : UUID().uuidString, source: source, startedAt: start,
            endedAt: start.addingTimeInterval(km * 360), distanceMeters: km * 1_000, movingTimeSeconds: km * 360,
            averagePaceSecondsPerKm: 360, averageHeartRateBPM: nil, routePoints: [], syncedAt: synced ? now : nil
        )
    }

    /// The phone's store and a server that may be out of reach.
    private final class Phone {
        var runs: [RecordedRun]
        var hidden: Set<UUID> = []
        var isOnline = true
        var tried: [UUID] = []
        init(_ runs: [RecordedRun]) { self.runs = runs }

        func upload(_ run: RecordedRun) {
            tried.append(run.id)
            guard isOnline, let index = runs.firstIndex(where: { $0.id == run.id }) else { return }
            runs[index].syncedAt = Date()
        }
    }

    private func sync(_ phone: Phone) async {
        await UnsentRuns.send(
            stored: { phone.runs }, now: now, isHidden: { phone.hidden.contains($0.id) },
            recent: { phone.runs }, upload: { phone.upload($0) }
        )
    }

    func testARunRecordedOfflineIsSentWhenTheConnectionIsBack() async {
        let offline = run(hoursAgo: 1)
        let phone = Phone([run(hoursAgo: 30, synced: true), offline])
        phone.isOnline = false
        await sync(phone)
        XCTAssertNil(phone.runs[1].syncedAt)
        phone.isOnline = true
        await sync(phone)
        XCTAssertNotNil(phone.runs[1].syncedAt)
        XCTAssertEqual(phone.tried, [offline.id, offline.id], "the run that is on the server is not sent again")
        await sync(phone)
        XCTAssertEqual(phone.tried.count, 2, "nothing is left to send")
    }

    func testAFailureStopsTheRest() async {
        let older = run(hoursAgo: 5), newer = run(hoursAgo: 1)
        let phone = Phone([newer, older])
        phone.isOnline = false
        await sync(phone)
        XCTAssertEqual(phone.tried, [older.id])
        phone.isOnline = true
        await sync(phone)
        XCTAssertEqual(phone.tried, [older.id, older.id, newer.id])
    }

    func testRemovedOldAndImportedRunsAreNotSent() async {
        let removed = run(hoursAgo: 1), old = run(hoursAgo: 15 * 24), health = run(.healthKit, hoursAgo: 10)
        let phone = Phone([removed, old, health])
        phone.hidden = [removed.id]
        await sync(phone)
        XCTAssertEqual(phone.tried, [])
    }

    func testARunItsWatchCopyStandsForIsNotSentTwice() async {
        let app = run(hoursAgo: 2)
        var watch = app
        watch.id = UUID()
        watch.source = .garmin
        watch.providerActivityID = "g1"
        watch.averageHeartRateBPM = 150
        watch.syncedAt = now
        let phone = Phone([app, watch])
        await sync(phone)
        XCTAssertEqual(phone.tried, [])
    }
}
