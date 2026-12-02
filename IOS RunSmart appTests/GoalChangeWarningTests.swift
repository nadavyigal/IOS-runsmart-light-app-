import XCTest
import Supabase
@testable import IOS_RunSmart_app

/// C7.9: counted goal-change warning (k = 0, count_changed, offline).
final class GoalChangeWarningTests: XCTestCase {

    // MARK: preflight

    func testSoloAthleteProceedsWithoutCountOrWarning() async {
        var countReads = 0
        var confirms = 0
        let result = await GoalChangeFlow.preflight(
            linked: false,
            isOnline: { false },
            lockedCount: { countReads += 1; return 4 },
            confirm: { _ in confirms += 1; return true },
            notifyOffline: { XCTFail("solo path must not show the offline line") }
        )
        XCTAssertEqual(result, .proceed(acknowledgedCount: nil))
        XCTAssertEqual(countReads, 0)
        XCTAssertEqual(confirms, 0)
    }

    func testLinkedWithZeroLockedWorkoutsSkipsWarningAndSendsZero() async {
        var confirms = 0
        let result = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 0 },
            confirm: { _ in confirms += 1; return true },
            notifyOffline: { XCTFail("online path must not show the offline line") }
        )
        XCTAssertEqual(result, .proceed(acknowledgedCount: 0))
        XCTAssertEqual(confirms, 0)
    }

    func testLinkedWithLockedWorkoutsWarnsWithCount() async {
        var shown: [Int] = []
        let accepted = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 3 },
            confirm: { shown.append($0); return true },
            notifyOffline: {}
        )
        XCTAssertEqual(accepted, .proceed(acknowledgedCount: 3))
        XCTAssertEqual(shown, [3])

        let cancelled = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 3 },
            confirm: { _ in false },
            notifyOffline: {}
        )
        XCTAssertEqual(cancelled, .cancelled)
    }

    func testLinkedOfflineShowsConnectionLineAndReadsNothing() async {
        var countReads = 0
        var offlineShown = 0
        let result = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { false },
            lockedCount: { countReads += 1; return 2 },
            confirm: { _ in XCTFail("no warning while offline"); return true },
            notifyOffline: { offlineShown += 1 }
        )
        XCTAssertEqual(result, .offline)
        XCTAssertEqual(countReads, 0)
        XCTAssertEqual(offlineShown, 1)
    }

    // MARK: persist (count_changed)

    func testCountChangedRewarnsAndRetriesWithServerCount() async {
        var sent: [Int?] = []
        var shown: [Int] = []
        let failure = await GoalChangeFlow.persist(
            acknowledgedCount: 2,
            write: { count in
                sent.append(count)
                return sent.count == 1 ? .countChanged(5) : .saved
            },
            confirm: { shown.append($0); return true }
        )
        XCTAssertNil(failure)
        XCTAssertEqual(sent, [2, 5])
        XCTAssertEqual(shown, [5])
    }

    func testCountChangedThenCancelStops() async {
        var writes = 0
        let failure = await GoalChangeFlow.persist(
            acknowledgedCount: 2,
            write: { _ in writes += 1; return .countChanged(4) },
            confirm: { _ in false }
        )
        XCTAssertEqual(failure, .cancelled)
        XCTAssertEqual(writes, 1)
    }

    func testCountChangedLoopGivesUpAfterMaxAttempts() async {
        var writes = 0
        let failure = await GoalChangeFlow.persist(
            acknowledgedCount: 1,
            maxAttempts: 3,
            write: { _ in writes += 1; return .countChanged(writes + 1) },
            confirm: { _ in true }
        )
        XCTAssertEqual(failure, .coachWorkoutsPresent)
        XCTAssertEqual(writes, 3)
    }

    func testOtherFailuresPassThroughWithoutWarning() async {
        let failure = await GoalChangeFlow.persist(
            acknowledgedCount: 0,
            write: { _ in .failed(.planLockedByCoach) },
            confirm: { _ in XCTFail("no warning for other failures"); return true }
        )
        XCTAssertEqual(failure, .planLockedByCoach)
    }

    func testCurrentCountReadsDetailOfCountChanged() {
        let error = PostgrestError(detail: "3", code: "P0001", message: "count_changed")
        XCTAssertEqual(GoalChangeFlow.currentCount(from: error), 3)

        let other = PostgrestError(detail: "3", code: "P0001", message: "plan_locked_by_coach")
        XCTAssertNil(GoalChangeFlow.currentCount(from: other))
    }

    // MARK: copy

    func testCopyMatchesSpec() {
        XCTAssertEqual(GoalChangeCopy.title, "Change your goal?")
        XCTAssertEqual(GoalChangeCopy.changeAnyway, "Change anyway")
        XCTAssertEqual(GoalChangeCopy.needsConnection, "Changing your plan needs a connection.")
        let body = GoalChangeCopy.body(coach: "Dana", count: 4)
        XCTAssertTrue(body.contains("replaces 4 workouts"))
        XCTAssertTrue(body.contains("Dana"))
        XCTAssertFalse(body.contains("{"))
        XCTAssertFalse(GoalChangeCopy.groupBody(coach: "Dana").contains("{"))
    }

    // MARK: center

    @MainActor
    func testCenterResolvesAndMarksCancel() async {
        let center = GoalChangeWarningCenter(timeout: 60)
        let answer = Task { await center.confirm(count: 2, isGroupPlan: false) }
        while center.pending == nil { await Task.yield() }
        XCTAssertEqual(center.pending?.count, 2)
        XCTAssertFalse(center.handledRecently())
        center.resolve(false)
        let accepted = await answer.value
        XCTAssertFalse(accepted)
        XCTAssertNil(center.pending)
        XCTAssertTrue(center.handledRecently())
        XCTAssertFalse(center.handledRecently(now: Date().addingTimeInterval(60)))
    }

    @MainActor
    func testCenterAcceptDoesNotMarkHandled() async {
        let center = GoalChangeWarningCenter(timeout: 60)
        let answer = Task { await center.confirm(count: 1, isGroupPlan: true) }
        while center.pending == nil { await Task.yield() }
        center.resolve(true)
        let accepted = await answer.value
        XCTAssertTrue(accepted)
        XCTAssertFalse(center.handledRecently())
    }

    @MainActor
    func testCenterTimeoutCancels() async {
        let center = GoalChangeWarningCenter(timeout: 0.05)
        let accepted = await center.confirm(count: 1, isGroupPlan: false)
        XCTAssertFalse(accepted)
        XCTAssertNil(center.pending)
    }

    @MainActor
    func testOfflineNoticeMarksHandled() {
        let center = GoalChangeWarningCenter()
        center.notifyOffline()
        XCTAssertTrue(center.showsOfflineNotice)
        XCTAssertTrue(center.handledRecently())
        center.dismissOfflineNotice()
        XCTAssertFalse(center.showsOfflineNotice)
    }
}
