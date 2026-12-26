import CoreLocation
import UserNotifications
import XCTest
@testable import IOS_RunSmart_app

/// Permission is asked for when the runner asks for something that needs it, and a refusal is
/// never a dead end.
@MainActor
final class PermissionPromptTests: XCTestCase {
    private var savedAnalytics: (any AnalyticsTracking)!
    private var tracker: EventTracker!
    private var directory: URL!

    override func setUp() async throws {
        savedAnalytics = Analytics.shared
        tracker = EventTracker()
        Analytics.shared = tracker
        directory = FileManager.default.temporaryDirectory
            .appendingPathComponent("permission-prompt-tests-\(UUID().uuidString)", isDirectory: true)
    }

    override func tearDown() async throws {
        Analytics.shared = savedAnalytics
        RunCheckpointStore.flush()
        try? FileManager.default.removeItem(at: directory)
    }

    // MARK: Notifications

    func testRefreshingRemindersNeverAsksForPermission() async {
        let phone = FakePhone(status: .notDetermined)

        let scheduled = await refresh(phone)

        XCTAssertEqual(phone.promptCount, 0)
        XCTAssertTrue(scheduled.isEmpty)
        XCTAssertTrue(phone.pending.isEmpty)
    }

    func testRefreshingRemindersStillSchedulesWhenAllowed() async {
        let phone = FakePhone(status: .authorized)

        let scheduled = await refresh(phone)

        XCTAssertEqual(phone.promptCount, 0)
        XCTAssertFalse(scheduled.isEmpty)
        XCTAssertEqual(Set(phone.pending.map(\.identifier)), Set(scheduled.map(\.identifier)))
    }

    func testRemindMeAsksAndSetsTheReminder() async {
        let phone = FakePhone(status: .notDetermined, answer: true)

        let result = await phone.service.scheduleFirstRunReminder(workout: workout)

        XCTAssertEqual(phone.promptCount, 1)
        XCTAssertEqual(result, .scheduled)
        XCTAssertEqual(phone.pending.map(\.identifier), ["runsmart.reminder.firstRun"])
    }

    func testRemindMeReportsARefusal() async {
        let phone = FakePhone(status: .notDetermined, answer: false)

        let result = await phone.service.scheduleFirstRunReminder(workout: workout)

        XCTAssertEqual(result, .notAllowed)
        XCTAssertTrue(phone.pending.isEmpty)
    }

    func testRemindMeReportsAReminderIOSDidNotAccept() async {
        let phone = FakePhone(status: .authorized)
        phone.addFails = true

        let result = await phone.service.scheduleFirstRunReminder(workout: workout)

        XCTAssertEqual(result, .failed)
    }

    func testRefreshKeepsTheFirstRunReminderAndDoesNotRemindTwice() async {
        let phone = FakePhone(status: .authorized)
        _ = await phone.service.scheduleFirstRunReminder(workout: workout)

        _ = await refresh(phone)

        let ids = phone.pending.map(\.identifier)
        XCTAssertTrue(ids.contains("runsmart.reminder.firstRun"))
        XCTAssertFalse(ids.contains { $0.contains("workoutDue") }, "One morning, one reminder")
    }

    func testRefreshDropsTheFirstRunReminderAfterARun() async {
        let phone = FakePhone(status: .authorized)
        _ = await phone.service.scheduleFirstRunReminder(workout: workout)

        _ = await refresh(phone, runs: [run(startedAt: Date())])

        XCTAssertFalse(phone.pending.map(\.identifier).contains("runsmart.reminder.firstRun"))
    }

    func testOldImportedRunsDoNotDropTheFirstRunReminder() async {
        let phone = FakePhone(status: .authorized)
        _ = await phone.service.scheduleFirstRunReminder(workout: workout)

        _ = await refresh(phone, runs: [run(startedAt: Date().addingTimeInterval(-10 * 86_400))])

        XCTAssertTrue(phone.pending.map(\.identifier).contains("runsmart.reminder.firstRun"))
    }

    func testReadingThePermissionNeverAsks() async {
        for (status, allowed, neverAsked) in [
            (UNAuthorizationStatus.notDetermined, false, true), (.denied, false, false), (.authorized, true, false)
        ] {
            let phone = FakePhone(status: status)
            let isAllowed = await phone.service.isAllowed()
            let wasNeverAsked = await phone.service.wasNeverAsked()
            XCTAssertEqual(isAllowed, allowed)
            XCTAssertEqual(wasNeverAsked, neverAsked)
            XCTAssertEqual(phone.promptCount, 0)
        }
    }

    // MARK: First-run sheet

    func testSheetStaysOpenUntilTheReminderIsSet() async {
        var closed = 0
        var closedWhileAsking = false
        let model = FirstRunActivationModel(
            schedule: { closedWhileAsking = closed > 0; return .scheduled },
            isAllowed: { true }, onScheduled: { closed += 1 }, onNotNow: {}
        )

        await model.remindMe()

        XCTAssertFalse(closedWhileAsking)
        XCTAssertEqual(closed, 1)
        XCTAssertNil(model.problem)
    }

    func testSheetSaysSoWhenTheReminderCouldNotBeSet() async {
        for result in [FirstRunReminderResult.notAllowed, .failed] {
            var closed = 0
            let model = FirstRunActivationModel(
                schedule: { result }, isAllowed: { false }, onScheduled: { closed += 1 }, onNotNow: {}
            )

            await model.remindMe()

            XCTAssertEqual(model.problem, result)
            XCTAssertEqual(closed, 0)
            XCTAssertFalse(model.isAsking)
        }
    }

    func testNotNowClosesWithoutAskingForAnything() {
        var asked = 0
        var skipped = 0
        let model = FirstRunActivationModel(
            schedule: { asked += 1; return .scheduled },
            isAllowed: { false }, onScheduled: {}, onNotNow: { skipped += 1 }
        )

        model.notNow()

        XCTAssertEqual(skipped, 1)
        XCTAssertEqual(asked, 0)
    }

    func testTheRefusalMessageGoesAwayOnceSettingsAllowNotifications() async {
        var allowed = false
        let model = FirstRunActivationModel(
            schedule: { .notAllowed }, isAllowed: { allowed }, onScheduled: {}, onNotNow: {}
        )
        await model.remindMe()

        await model.returnedToApp()
        XCTAssertEqual(model.problem, .notAllowed)

        allowed = true
        await model.returnedToApp()
        XCTAssertNil(model.problem)
    }

    // MARK: Location

    func testAllowGPSAfterARefusalOpensSettingsAndIsNotARun() {
        let recorder = makeRecorder(status: .denied)
        var tracking = RunStartTracking()
        var settingsOpened = 0

        tracking.start(recorder, source: "free") { settingsOpened += 1 }
        XCTAssertEqual(recorder.phase, .denied)
        settingsOpened = 0

        tracking.start(recorder, source: "free") { settingsOpened += 1 }

        XCTAssertEqual(settingsOpened, 1)
        XCTAssertEqual(runStartedCount, 0)
    }

    func testStartWithLocationAllowedIsOneRun() {
        let recorder = makeRecorder(status: .authorizedWhenInUse)
        var tracking = RunStartTracking()

        tracking.start(recorder, source: "planned") { XCTFail("Settings must not open") }
        tracking.phaseChanged(to: .acquiringLocation)
        tracking.phaseChanged(to: .recording)

        XCTAssertEqual(recorder.phase, .acquiringLocation)
        XCTAssertEqual(tracker.events.filter { $0.name == "run_started" }.map(\.source), ["planned"])
        recorder.cancelAcquiring()
    }

    func testAPhoneThatNowAllowsLocationStartsInsteadOfOpeningSettings() {
        let recorder = makeRecorder(status: .denied)
        var tracking = RunStartTracking()
        tracking.start(recorder, source: "free") {}
        recorder.authorizationStatusProvider = { .authorizedWhenInUse }

        tracking.start(recorder, source: "free") { XCTFail("Settings must not open") }

        XCTAssertEqual(recorder.phase, .acquiringLocation)
        XCTAssertEqual(runStartedCount, 1)
        recorder.cancelAcquiring()
    }

    func testFirstStartCountsOnlyIfThePromptIsAllowed() {
        var refused = RunStartTracking()
        refused.finishStart(before: .idle, after: .requestingPermission, source: "free") { XCTFail("Prompt is open") }
        XCTAssertEqual(runStartedCount, 0, "Nothing started while iOS is asking")
        refused.phaseChanged(to: .denied)
        refused.phaseChanged(to: .acquiringLocation)
        XCTAssertEqual(runStartedCount, 0)

        var allowed = RunStartTracking()
        allowed.finishStart(before: .idle, after: .requestingPermission, source: "planned") { XCTFail("Prompt is open") }
        allowed.phaseChanged(to: .requestingPermission)
        allowed.phaseChanged(to: .acquiringLocation)
        allowed.phaseChanged(to: .recording)
        XCTAssertEqual(tracker.events.filter { $0.name == "run_started" }.map(\.source), ["planned"])
    }

    // MARK: Helpers

    private var runStartedCount: Int { tracker.events.filter { $0.name == "run_started" }.count }

    private var workout: WorkoutSummary {
        let tomorrow = Calendar.current.date(byAdding: .day, value: 1, to: Date())!
        return WorkoutSummary(
            id: UUID(uuidString: "00000000-0000-0000-0000-000000006B02")!, scheduledDate: tomorrow, planID: nil,
            weekday: "", date: "", kind: .easy, title: "Easy 3K", distance: "3.0 km", detail: "", isToday: false,
            isComplete: false, durationMinutes: nil, targetPaceSecondsPerKm: nil, intensity: nil, trainingPhase: nil,
            workoutStructure: nil
        )
    }

    private func run(startedAt: Date) -> RecordedRun {
        RecordedRun(
            id: UUID(), providerActivityID: nil, source: .runSmart, startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(1_200), distanceMeters: 3_000, movingTimeSeconds: 1_200,
            averagePaceSecondsPerKm: 400, averageHeartRateBPM: nil, routePoints: [], syncedAt: nil
        )
    }

    private func refresh(_ phone: FakePhone, runs: [RecordedRun] = []) async -> [RunSmartReminderRequest] {
        await phone.service.scheduleReturnLoopReminders(
            profile: .empty, workouts: [workout], recentRuns: runs, recovery: .loading
        )
    }

    private func makeRecorder(status: CLAuthorizationStatus) -> RunRecorder {
        let recorder = RunRecorder(store: .shared, checkpointStore: RunCheckpointStore(directoryURL: directory))
        recorder.authorizationStatusProvider = { status }
        return recorder
    }
}

/// iOS notification permission and the pending list, without the real ones.
@MainActor
private final class FakePhone {
    var status: UNAuthorizationStatus
    var addFails = false
    private(set) var promptCount = 0
    private(set) var pending: [UNNotificationRequest] = []
    private let answer: Bool
    private(set) var service: PushService!

    init(status: UNAuthorizationStatus, answer: Bool = true) {
        self.status = status
        self.answer = answer
        service = PushService(
            authorizationStatusProvider: { [unowned self] in self.status },
            authorizationRequester: { [unowned self] _ in
                if self.status == .notDetermined {
                    promptCount += 1
                    self.status = self.answer ? .authorized : .denied
                }
                return self.status == .authorized
            },
            queue: ReminderQueue(
                pending: { [unowned self] in pending },
                add: { [unowned self] request in
                    if addFails { throw NSError(domain: "test", code: 1) }
                    pending.removeAll { $0.identifier == request.identifier }
                    pending.append(request)
                },
                remove: { [unowned self] ids in pending.removeAll { ids.contains($0.identifier) } }
            )
        )
    }
}

private nonisolated final class EventTracker: AnalyticsTracking, @unchecked Sendable {
    private(set) var events: [(name: String, source: String?)] = []
    func track(_ event: String, properties: [String: Any]) {
        events.append((event, properties["source"] as? String))
    }
    func identify(userId: String, traits: [String: Any]) {}
    func register(properties: [String: Any]) {}
    func reset() {}
}
