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

    // MARK: group plan and runs per week (AC 1, AC 4)

    func testGroupPlanAthleteIsWarnedEvenWithZeroLockedWorkouts() async {
        var shown: [Int] = []
        let accepted = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 0 },
            confirm: { shown.append($0); return true },
            notifyOffline: {},
            isGroupPlan: { true }
        )
        XCTAssertEqual(accepted, .proceed(acknowledgedCount: 0))
        XCTAssertEqual(shown, [0])

        let cancelled = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 0 },
            confirm: { _ in false },
            notifyOffline: {},
            isGroupPlan: { true }
        )
        XCTAssertEqual(cancelled, .cancelled)
    }

    func testGroupPlanRunsPerWeekOnlyStaysWithoutWarning() async {
        var confirms = 0
        let result = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 0 },
            confirm: { _ in confirms += 1; return true },
            notifyOffline: {},
            isGroupPlan: { true },
            runsPerWeekOnly: true
        )
        XCTAssertEqual(result, .proceed(acknowledgedCount: 0))
        XCTAssertEqual(confirms, 0)
    }

    func testRunsPerWeekOnlyStillWarnsWhenCoachWorkoutsWouldBeReplaced() async {
        for group in [true, false] {
            var shown: [Int] = []
            let result = await GoalChangeFlow.preflight(
                linked: true,
                isOnline: { true },
                lockedCount: { 2 },
                confirm: { shown.append($0); return true },
                notifyOffline: {},
                isGroupPlan: { group },
                runsPerWeekOnly: true
            )
            XCTAssertEqual(result, .proceed(acknowledgedCount: 2), "group=\(group)")
            XCTAssertEqual(shown, [2], "group=\(group)")
        }
    }

    func testIndividualPlanSkipsGroupLookupWhenWorkoutsAreLocked() async {
        var groupReads = 0
        _ = await GoalChangeFlow.preflight(
            linked: true,
            isOnline: { true },
            lockedCount: { 1 },
            confirm: { _ in true },
            notifyOffline: {},
            isGroupPlan: { groupReads += 1; return false }
        )
        XCTAssertEqual(groupReads, 0)
    }

    func testRunsPerWeekOnlyDetection() {
        let saved = GoalSnapshot(
            name: "Yoni", goal: "10K Improvement", experience: "intermediate",
            age: nil, averageWeeklyDistanceKm: nil, trainingDataSource: nil,
            trainingDataUpdatedAt: nil, preferredTimes: ["Mon", "Wed", "Sat"],
            daysPerWeek: 3, coachingStyle: "motivating"
        )
        XCTAssertTrue(GoalChangeFlow.isRunsPerWeekOnly(previous: saved, goal: "10K Improvement", weeklyRunDays: 4))
        XCTAssertTrue(GoalChangeFlow.isRunsPerWeekOnly(previous: saved, goal: " 10k improvement ", weeklyRunDays: 5))
        XCTAssertFalse(GoalChangeFlow.isRunsPerWeekOnly(previous: saved, goal: "Half Marathon", weeklyRunDays: 4))
        XCTAssertFalse(GoalChangeFlow.isRunsPerWeekOnly(previous: saved, goal: "10K Improvement", weeklyRunDays: 3))
        XCTAssertFalse(GoalChangeFlow.isRunsPerWeekOnly(previous: nil, goal: "10K Improvement", weeklyRunDays: 4))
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

    func testCancelOnRewarnRestoresTheOldGoal() async {
        var declined = 0
        let failure = await GoalChangeFlow.persist(
            acknowledgedCount: 2,
            write: { _ in .countChanged(4) },
            confirm: { _ in false },
            onDeclined: { declined += 1 }
        )
        XCTAssertEqual(failure, .cancelled)
        XCTAssertEqual(declined, 1)
    }

    func testAcceptedRewarnOrOtherFailureKeepsTheNewGoal() async {
        var declined = 0
        var writes = 0
        let saved = await GoalChangeFlow.persist(
            acknowledgedCount: 2,
            write: { _ in writes += 1; return writes == 1 ? .countChanged(4) : .saved },
            confirm: { _ in true },
            onDeclined: { declined += 1 }
        )
        XCTAssertNil(saved)

        let failed = await GoalChangeFlow.persist(
            acknowledgedCount: 0,
            write: { _ in .failed(.persistFailed) },
            confirm: { _ in true },
            onDeclined: { declined += 1 }
        )
        XCTAssertEqual(failed, .persistFailed)
        XCTAssertEqual(declined, 0)
    }

    // MARK: no double event (AC 2)

    /// The C7.2 client hook in the app shell is gone; the RPC logs "Changed goal" itself.
    /// The hook lives in a SwiftUI view, so this guards the source instead.
    func testAppShellNoLongerLogsGoalChangeFromTheClient() throws {
        let shell = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent()
            .deletingLastPathComponent()
            .appendingPathComponent("IOS RunSmart app/App/RunSmartLiteAppShell.swift")
        try XCTSkipUnless(FileManager.default.fileExists(atPath: shell.path), "app source not reachable from the test host")
        let source = try String(contentsOf: shell, encoding: .utf8)
        XCTAssertFalse(source.contains(".logGoalChange("), "the app shell must not call athlete_log_goal_change")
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
