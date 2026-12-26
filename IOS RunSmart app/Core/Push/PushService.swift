import Foundation
@preconcurrency import UserNotifications
import UIKit

enum RunSmartReminderType: String, CaseIterable, Codable, Hashable {
    case workoutDue
    case missedWorkoutRecovery
    case restDayRecovery
    case weeklyRecap

    var categoryIdentifier: String {
        "runsmart.\(rawValue)"
    }

    var defaultDestination: RunSmartNotificationDestination {
        switch self {
        case .workoutDue, .restDayRecovery:
            return .today
        case .missedWorkoutRecovery:
            return .plan
        case .weeklyRecap:
            return .report
        }
    }
}

enum RunSmartNotificationDestination: String, Codable, Hashable {
    case today
    case plan
    case report
}

struct RunSmartReminderContent: Hashable {
    var title: String
    var body: String

    static func content(for type: RunSmartReminderType, workoutTitle: String? = nil) -> RunSmartReminderContent {
        switch type {
        case .workoutDue:
            return RunSmartReminderContent(
                title: "Today's run is ready",
                body: "\(workoutTitle ?? "Your workout") is waiting when your day has room."
            )
        case .missedWorkoutRecovery:
            return RunSmartReminderContent(
                title: "Want to re-plan this run?",
                body: "Life moved. Open Plan to move the session or choose an easier next step."
            )
        case .restDayRecovery:
            return RunSmartReminderContent(
                title: "Recovery counts too",
                body: "Today is a good day to absorb the work. Check your plan when you are ready."
            )
        case .weeklyRecap:
            return RunSmartReminderContent(
                title: "Your weekly recap is ready",
                body: "Review the week, recent runs, and the next calm step."
            )
        }
    }
}

struct RunSmartReminderRequest: Hashable {
    var identifier: String
    var type: RunSmartReminderType
    var fireDate: Date
    var workoutID: UUID?
    var destination: RunSmartNotificationDestination
    var content: RunSmartReminderContent

    static func identifier(for type: RunSmartReminderType, workoutID: UUID? = nil) -> String {
        if let workoutID {
            return "runsmart.reminder.\(type.rawValue).\(workoutID.uuidString)"
        }
        return "runsmart.reminder.\(type.rawValue)"
    }
}

struct RunSmartReminderPlan: Hashable {
    var requests: [RunSmartReminderRequest]
    var shouldCancelExisting: Bool

    static func make(
        profile: OnboardingProfile,
        workouts: [WorkoutSummary],
        recentRuns: [RecordedRun],
        recovery: RecoverySnapshot,
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> RunSmartReminderPlan {
        guard profile.notificationsEnabled else {
            return RunSmartReminderPlan(requests: [], shouldCancelExisting: true)
        }

        let incomplete = workouts.filter { !$0.isComplete }.sorted { $0.scheduledDate < $1.scheduledDate }
        var requests: [RunSmartReminderRequest] = []

        if let dueWorkout = incomplete.first(where: { calendar.isDate($0.scheduledDate, inSameDayAs: now) || isTomorrow($0.scheduledDate, now: now, calendar: calendar) }) {
            let fireDate = reminderDate(for: dueWorkout.scheduledDate, hour: 8, minute: 0, calendar: calendar)
            if fireDate > now {
                requests.append(
                    request(
                        type: .workoutDue,
                        fireDate: fireDate,
                        workout: dueWorkout
                    )
                )
            }
        }

        if let missed = incomplete.first(where: { calendar.startOfDay(for: $0.scheduledDate) < calendar.startOfDay(for: now) }) {
            let fireDate = nextDate(from: now, hour: 18, minute: 30, calendar: calendar)
            requests.append(
                request(
                    type: .missedWorkoutRecovery,
                    fireDate: fireDate,
                    workout: missed,
                    destination: .plan
                )
            )
        }

        if shouldScheduleRecoveryReminder(workouts: workouts, now: now, calendar: calendar) {
            requests.append(
                request(
                    type: .restDayRecovery,
                    fireDate: nextDate(from: now, hour: 10, minute: 30, calendar: calendar),
                    workout: nil
                )
            )
        }

        requests.append(
            request(
                type: .weeklyRecap,
                fireDate: nextWeeklyRecapDate(after: now, calendar: calendar),
                workout: nil,
                destination: .report
            )
        )

        return RunSmartReminderPlan(requests: requests.uniqueByIdentifier(), shouldCancelExisting: false)
    }

    private static func request(
        type: RunSmartReminderType,
        fireDate: Date,
        workout: WorkoutSummary?,
        destination: RunSmartNotificationDestination? = nil
    ) -> RunSmartReminderRequest {
        RunSmartReminderRequest(
            identifier: RunSmartReminderRequest.identifier(for: type, workoutID: workout?.id),
            type: type,
            fireDate: fireDate,
            workoutID: workout?.id,
            destination: destination ?? type.defaultDestination,
            content: RunSmartReminderContent.content(for: type, workoutTitle: workout?.title)
        )
    }

    private static func isTomorrow(_ date: Date, now: Date, calendar: Calendar) -> Bool {
        guard let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) else { return false }
        return calendar.isDate(date, inSameDayAs: tomorrow)
    }

    private static func reminderDate(for date: Date, hour: Int, minute: Int, calendar: Calendar) -> Date {
        let start = calendar.startOfDay(for: date)
        return calendar.date(bySettingHour: hour, minute: minute, second: 0, of: start) ?? date
    }

    private static func nextDate(from now: Date, hour: Int, minute: Int, calendar: Calendar) -> Date {
        let today = calendar.date(bySettingHour: hour, minute: minute, second: 0, of: now) ?? now
        if today > now { return today }
        return calendar.date(byAdding: .day, value: 1, to: today) ?? now.addingTimeInterval(86_400)
    }

    private static func nextWeeklyRecapDate(after now: Date, calendar: Calendar) -> Date {
        var components = DateComponents()
        components.weekday = 1
        components.hour = 18
        components.minute = 0
        return calendar.nextDate(after: now, matching: components, matchingPolicy: .nextTime) ?? now.addingTimeInterval(7 * 86_400)
    }

    private static func shouldScheduleRecoveryReminder(workouts: [WorkoutSummary], now: Date, calendar: Calendar) -> Bool {
        let today = workouts.filter { calendar.isDate($0.scheduledDate, inSameDayAs: now) }
        if today.isEmpty { return true }
        return today.allSatisfy { $0.kind == .recovery || $0.kind == .strength }
    }
}

/// What happened after the runner asked for the first-run reminder.
enum FirstRunReminderResult: Equatable {
    case scheduled
    /// iOS does not let CoachRunner send notifications.
    case notAllowed
    case failed
}

/// Who asked for the first-run reminder, when, and the morning it is for.
private struct FirstRunReminderRecord: Codable {
    var owner: UUID?
    var setAt: Date
    var fireDate: Date
}

extension Notification.Name {
    /// The runner switched reminders on in Profile, so they need to be scheduled now.
    static let runSmartRemindersTurnedOn = Notification.Name("RunSmartRemindersTurnedOn")
}

/// The pending local notifications. Tests replace it, so they never touch the simulator's own list.
@MainActor
struct ReminderQueue {
    var pending: () async -> [UNNotificationRequest]
    var add: (UNNotificationRequest) async throws -> Void
    var remove: ([String]) -> Void

    static func system(_ center: UNUserNotificationCenter) -> ReminderQueue {
        ReminderQueue(
            pending: { await center.pendingNotificationRequests() },
            add: { try await center.add($0) },
            remove: { center.removePendingNotificationRequests(withIdentifiers: $0) }
        )
    }
}

@MainActor
final class PushService: NSObject, UNUserNotificationCenterDelegate {
    static let shared = PushService()

    private let center: UNUserNotificationCenter
    private let authorizationStatusProvider: @MainActor () async -> UNAuthorizationStatus
    private let authorizationRequester: @MainActor (UNAuthorizationOptions) async throws -> Bool
    private let queue: ReminderQueue
    private let defaults: UserDefaults
    private var authorizationTask: Task<Bool, Error>?
    private var navigationHandler: ((RunSmartNotificationDestination) -> Void)?
    /// C7.10: remote coach pushes ("rs" payload). The app delegate sets this object as the
    /// notification delegate at launch, so a cold-launch tap can arrive before the shell has
    /// configured its handlers: it waits here until they are set.
    private var remoteTapHandler: ((RemotePushPayload) -> Void)?
    private var pendingRemoteTap: RemotePushPayload?
    private var pendingDestination: RunSmartNotificationDestination?

    init(
        center: UNUserNotificationCenter = .current(),
        authorizationStatusProvider: (@MainActor () async -> UNAuthorizationStatus)? = nil,
        authorizationRequester: (@MainActor (UNAuthorizationOptions) async throws -> Bool)? = nil,
        queue: ReminderQueue? = nil,
        defaults: UserDefaults = .standard
    ) {
        self.center = center
        self.queue = queue ?? .system(center)
        self.defaults = defaults
        self.authorizationStatusProvider = authorizationStatusProvider ?? {
            await center.notificationSettings().authorizationStatus
        }
        self.authorizationRequester = authorizationRequester ?? { options in
            try await center.requestAuthorization(options: options)
        }
        super.init()
    }

    func configureNavigation(_ handler: @escaping (RunSmartNotificationDestination) -> Void) {
        navigationHandler = handler
        center.delegate = self
        if let destination = pendingDestination {
            pendingDestination = nil
            handler(destination)
        }
    }

    /// C7.10 AC8: taps on remote pushes go here instead of the local destination handler.
    func configureRemoteTaps(_ handler: @escaping (RemotePushPayload) -> Void) {
        remoteTapHandler = handler
        center.delegate = self
        if let payload = pendingRemoteTap {
            pendingRemoteTap = nil
            handler(payload)
        }
    }

    func requestAuthorization() async throws -> Bool {
        if let authorizationTask {
            return try await authorizationTask.value
        }

        let task = Task { @MainActor in
            try await self.performAuthorizationRequest()
        }
        authorizationTask = task
        do {
            let granted = try await task.value
            authorizationTask = nil
            return granted
        } catch {
            authorizationTask = nil
            throw error
        }
    }

    private func performAuthorizationRequest() async throws -> Bool {
        // WP-45: request + outcome were both invisible for notifications.
        // Only report the prompt's resolution when iOS will actually show one
        // (not on re-requests that resolve instantly from a prior choice).
        let isFirstPrompt = await authorizationStatusProvider() == .notDetermined
        if isFirstPrompt {
            Analytics.trackPermissionRequested(kind: "notifications")
        }
        do {
            let granted = try await authorizationRequester([.alert, .badge, .sound])
            if isFirstPrompt {
                Analytics.trackPermissionOutcome(
                    kind: "notifications",
                    outcome: granted ? .granted : .denied
                )
            }
            return granted
        } catch {
            // An API failure is not a user denial. Close the request as failed
            // so the funnel resolves without misclassifying user intent.
            if isFirstPrompt {
                Analytics.trackPermissionOutcome(kind: "notifications", outcome: .failed)
            }
            throw error
        }
    }

    private static let firstRunReminderID = "runsmart.reminder.firstRun"

    /// Reads the current answer. Never shows the system prompt.
    func isAllowed() async -> Bool {
        switch await authorizationStatusProvider() {
        case .authorized, .provisional, .ephemeral: true
        default: false
        }
    }

    func wasNeverAsked() async -> Bool {
        await authorizationStatusProvider() == .notDetermined
    }

    @discardableResult
    func scheduleFirstRunReminder(
        workout: WorkoutSummary, owner: UUID?, now: Date = Date(), calendar: Calendar = .current
    ) async -> FirstRunReminderResult {
        let granted: Bool
        do {
            granted = try await requestAuthorization()
        } catch {
            return .failed
        }
        guard granted else { return .notAllowed }

        let tomorrow = calendar.date(byAdding: .day, value: 1, to: now) ?? now.addingTimeInterval(86_400)
        let start = calendar.startOfDay(for: tomorrow)
        let fireDate = calendar.date(bySettingHour: 7, minute: 0, second: 0, of: start) ?? tomorrow
        guard fireDate > now else { return .failed }

        let request = RunSmartReminderRequest(
            identifier: Self.firstRunReminderID,
            type: .workoutDue,
            fireDate: fireDate,
            workoutID: workout.id,
            destination: .today,
            content: RunSmartReminderContent(
                title: "Time for your first CoachRunner run",
                body: "\(workout.title) is ready when you are."
            )
        )
        do {
            try await queue.add(request.notificationRequest)
        } catch {
            return .failed
        }
        let record = FirstRunReminderRecord(owner: owner, setAt: now, fireDate: fireDate)
        defaults.set(try? JSONEncoder().encode(record), forKey: Self.firstRunReminderID)
        return .scheduled
    }

    /// Runs after setup, plan changes and runs, so it must never ask for permission. Only a tap
    /// on a reminder control asks.
    @discardableResult
    func scheduleReturnLoopReminders(
        profile: OnboardingProfile,
        workouts: [WorkoutSummary],
        recentRuns: [RecordedRun],
        recovery: RecoverySnapshot,
        owner: UUID?,
        now: Date = Date()
    ) async -> [RunSmartReminderRequest] {
        let plan = RunSmartReminderPlan.make(profile: profile, workouts: workouts, recentRuns: recentRuns, recovery: recovery, now: now)
        if plan.shouldCancelExisting {
            await removeReminders()
            return []
        }

        guard await isAllowed() else { return [] }

        let firstRun = firstRunReminder(for: owner, runs: recentRuns)
        await removeReminders(keeping: firstRun == nil ? [] : [Self.firstRunReminderID])
        // One reminder that morning: no workout or rest-day reminder on top of the first-run one.
        let requests = plan.requests.filter { request in
            guard let firstRun, request.type == .workoutDue || request.type == .restDayRecovery else { return true }
            return !Calendar.current.isDate(request.fireDate, inSameDayAs: firstRun.fireDate)
        }
        for request in requests {
            try? await queue.add(request.notificationRequest)
        }
        return requests
    }

    /// The first-run reminder this runner asked for, or nil once they have run since then.
    /// Kept after it fires, so the same morning does not bring a second reminder.
    private func firstRunReminder(for owner: UUID?, runs: [RecordedRun]) -> FirstRunReminderRecord? {
        guard let data = defaults.data(forKey: Self.firstRunReminderID),
              let record = try? JSONDecoder().decode(FirstRunReminderRecord.self, from: data),
              record.owner == owner, !runs.contains(where: { $0.startedAt >= record.setAt })
        else {
            defaults.removeObject(forKey: Self.firstRunReminderID)
            return nil
        }
        return record
    }

    private func removeReminders(keeping kept: Set<String> = []) async {
        let ids = await queue.pending().map(\.identifier).filter { Self.isRunSmartReminder($0) && !kept.contains($0) }
        queue.remove(ids)
    }

    private nonisolated static func isRunSmartReminder(_ identifier: String) -> Bool {
        identifier.hasPrefix("runsmart.reminder.") || identifier.hasPrefix("runsmart.flexWeek.")
    }

    func cancelWorkoutReminder(workoutID: UUID) {
        let identifiers = RunSmartReminderType.allCases.map {
            RunSmartReminderRequest.identifier(for: $0, workoutID: workoutID)
        }
        center.removePendingNotificationRequests(withIdentifiers: identifiers)
    }

    func cancelAllRunSmartReminders() {
        center.getPendingNotificationRequests { [center] requests in
            let ids = requests
                .map(\.identifier)
                .filter(Self.isRunSmartReminder)
            center.removePendingNotificationRequests(withIdentifiers: ids)
        }
    }

    func schedulePlanAdjustmentConfirmation(
        workout: WorkoutSummary?,
        notificationsEnabled: Bool,
        planAdjustmentConfirmationsEnabled: Bool
    ) async {
        guard notificationsEnabled, planAdjustmentConfirmationsEnabled else { return }
        guard UIApplication.shared.applicationState != .active else { return }

        guard await isAllowed() else { return }

        let content = UNMutableNotificationContent()
        content.title = "Your week is updated"
        if let workout, PlanPresentationModels.isWorkout(workout) {
            content.body = "Tomorrow: \(workout.title.lowercased()) · \(workout.distance) — tap to see your plan."
        } else if workout != nil {
            content.body = "Tomorrow: rest day — tap to see your updated week."
        } else {
            content.body = "Tap to see tomorrow's updated workout."
        }
        content.sound = .default
        content.userInfo = [
            "type": "plan_adjustment_confirmation",
            "destination": RunSmartNotificationDestination.plan.rawValue
        ]

        let fireDate = Date().addingTimeInterval(30)
        let triggerDate = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute, .second], from: fireDate)
        let request = UNNotificationRequest(
            identifier: "runsmart.flexWeek.confirmation",
            content: content,
            trigger: UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        )
        try? await queue.add(request)
    }

    func cancelPlanAdjustmentConfirmation() {
        center.removePendingNotificationRequests(withIdentifiers: ["runsmart.flexWeek.confirmation"])
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping @Sendable () -> Void
    ) {
        handleNotificationTap(
            userInfo: response.notification.request.content.userInfo, completionHandler: completionHandler
        )
    }

    nonisolated func handleNotificationTap(
        userInfo: [AnyHashable: Any], completionHandler: @escaping @Sendable () -> Void
    ) {
        let payload = RemotePushPayload(userInfo: userInfo)
        let destination = (userInfo["destination"] as? String)
            .flatMap(RunSmartNotificationDestination.init(rawValue:)) ?? .today

        Task { @MainActor in
            // UIKit can update its snapshot synchronously when this callback completes.
            defer { completionHandler() }
            if let payload {
                if let remoteTapHandler {
                    remoteTapHandler(payload)
                } else {
                    pendingRemoteTap = payload
                }
            } else if let navigationHandler {
                navigationHandler(destination)
            } else {
                pendingDestination = destination
            }
        }
    }

    /// C7.10: a remote coach push that arrives while the app is open still shows as a banner.
    /// Local reminders keep their behavior (not shown in the foreground).
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification
    ) async -> UNNotificationPresentationOptions {
        RemotePushPayload(userInfo: notification.request.content.userInfo) == nil ? [] : [.banner, .list, .sound]
    }
}

private extension RunSmartReminderRequest {
    var notificationRequest: UNNotificationRequest {
        let notificationContent = UNMutableNotificationContent()
        notificationContent.title = content.title
        notificationContent.body = content.body
        notificationContent.sound = .default
        notificationContent.categoryIdentifier = type.categoryIdentifier
        notificationContent.userInfo = [
            "type": type.rawValue,
            "destination": destination.rawValue,
            "workoutID": workoutID?.uuidString ?? ""
        ]

        let triggerDate = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: fireDate)
        return UNNotificationRequest(
            identifier: identifier,
            content: notificationContent,
            trigger: UNCalendarNotificationTrigger(dateMatching: triggerDate, repeats: false)
        )
    }
}

private extension Array where Element == RunSmartReminderRequest {
    func uniqueByIdentifier() -> [RunSmartReminderRequest] {
        var seen = Set<String>()
        return filter { request in
            guard !seen.contains(request.identifier) else { return false }
            seen.insert(request.identifier)
            return true
        }
    }
}
