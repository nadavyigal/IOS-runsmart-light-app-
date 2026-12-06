import Foundation
import Observation
import Supabase

// C8.15 (plan v1.3 D1, UX spec §C.5 P3, G2): the athlete skips or moves one workout their
// human coach set, after a confirm. "Coach" here means the HUMAN coach; the AI is "AI Coach".
//
// Server: `athlete_change_coach_workout(p_id, p_action, p_new_date, p_request_id)` (M6b,
// supabase/migrations/20261127110000_coach_plan_locks.sql). It keeps the row locked against
// the AI, logs athlete_skip / athlete_move for the coach (in-app marker and digest count, no
// instant push), and answers 'duplicate' when `p_request_id` was already used, so a retry from
// the outbox never changes the row twice.
//
// The RPC takes no revision, and an athlete change does not bump `coach_revision`. So the
// phone checks it, the C8.4 way: the revision and day the athlete saw travel with the change,
// and right before the RPC the row is read again (owner RLS). If the coach changed it in the
// meantime, nothing is sent, the plan reloads, and the open workout screen says so and hides
// its actions. A short window between that read and the
// RPC remains; the server still refuses past, completed, unlocked and taken-day changes.

nonisolated enum AthleteCoachWorkoutRPC {
    static let change = "athlete_change_coach_workout"
}

nonisolated enum AthleteCoachWorkoutAction: String, Codable, Equatable, Sendable {
    case skip
    case move
}

/// Every key is sent, `p_new_date` as JSON null for a skip, so PostgREST picks the one function.
nonisolated struct AthleteChangeCoachWorkoutParams: Codable, Equatable, Sendable {
    let p_id: UUID
    let p_action: String
    /// `yyyy-MM-dd`, nil for a skip.
    let p_new_date: String?
    let p_request_id: UUID

    enum CodingKeys: String, CodingKey {
        case p_id, p_action, p_new_date, p_request_id
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id)
        try c.encode(p_action, forKey: .p_action)
        try c.encode(p_new_date, forKey: .p_new_date)
        try c.encode(p_request_id, forKey: .p_request_id)
    }
}

/// The row as the athlete's phone last saw it. The change is only sent while the server row still
/// matches: same coach revision, same day, not run, still locked.
nonisolated struct AthleteCoachWorkoutSnapshot: Codable, Equatable, Sendable {
    let id: UUID
    let coachRevision: Int
    /// `yyyy-MM-dd`.
    let scheduledDate: String
    var completed = false
    var locked = true

    enum CodingKeys: String, CodingKey {
        case id
        case coachRevision = "coach_revision"
        case scheduledDate = "scheduled_date"
        case completed
        case locked
    }
}

/// One change the athlete confirmed.
nonisolated struct AthleteCoachWorkoutChange: Codable, Equatable, Identifiable, Sendable {
    /// Also `p_request_id`: the same id on every retry.
    let id: UUID
    let ownerID: UUID
    let action: AthleteCoachWorkoutAction
    /// What the athlete saw when they confirmed.
    let seen: AthleteCoachWorkoutSnapshot
    /// `yyyy-MM-dd` for a move.
    let newDateISO: String?
    let createdAt: Date

    var workoutID: UUID { seen.id }

    var params: AthleteChangeCoachWorkoutParams {
        AthleteChangeCoachWorkoutParams(p_id: seen.id, p_action: action.rawValue,
                                        p_new_date: action == .move ? newDateISO : nil, p_request_id: id)
    }
}

nonisolated enum AthleteCoachWorkoutError: Error, Equatable, Sendable {
    /// Network or server trouble. The change waits on the phone and is sent again.
    case notSent
    /// The coach changed, moved or deleted the row since the athlete saw it. Nothing was sent.
    case changedByCoach
    /// `link_inactive`: the coach link ended.
    case linkEnded
    /// `v2_unavailable`: the coach's app is too old, or the kill switch is on.
    case unavailable
    case dateTaken
    /// `workout_not_editable` / `invalid_workout`: a past or completed row, or a bad day.
    case notEditable
    /// `workout_not_locked`: the coach released it; the athlete's own actions apply again.
    case notLocked
    /// `workout_not_found`: deleted, or the plan was replaced.
    case notFound
    /// PGRST202 or any other permanent refusal.
    case rejected

    static func map(_ error: Error) -> AthleteCoachWorkoutError {
        if let known = error as? AthleteCoachWorkoutError { return known }
        guard let postgrest = error as? PostgrestError else { return .notSent }
        if postgrest.code == "PGRST202" || postgrest.message.contains("Could not find the function") {
            return .rejected
        }
        switch postgrest.message {
        case "link_inactive": return .linkEnded
        case "v2_unavailable": return .unavailable
        case "date_taken": return .dateTaken
        case "workout_not_editable", "invalid_workout": return .notEditable
        case "workout_not_locked": return .notLocked
        case "workout_not_found": return .notFound
        case "not authenticated": return .notSent
        default:
            if let code = postgrest.code, ["22023", "22P02", "P0001", "P0002", "42501"].contains(code) {
                return .rejected
            }
            return .notSent
        }
    }

    /// True when the screen should reload the plan: the server row is not what the athlete saw.
    var reloads: Bool {
        switch self {
        case .changedByCoach, .notLocked, .notFound, .notEditable, .dateTaken, .linkEnded: true
        case .notSent, .unavailable, .rejected: false
        }
    }

    func message(coach: String) -> String? {
        switch self {
        case .notSent: nil
        case .changedByCoach, .notFound: AthleteCoachWorkoutCopy.changedByCoach(coach)
        case .linkEnded: AthleteCoachWorkoutCopy.linkEnded(coach)
        case .unavailable: AthleteCoachWorkoutCopy.unavailable(coach)
        case .dateTaken: AthleteCoachWorkoutCopy.dateTaken
        case .notEditable: AthleteCoachWorkoutCopy.notEditable
        case .notLocked: AthleteCoachWorkoutCopy.changedByCoach(coach)
        case .rejected: AthleteCoachWorkoutCopy.couldNotSave
        }
    }
}

nonisolated protocol AthleteCoachWorkoutServing: Sendable {
    /// The row as the server has it now. Nil when it is gone.
    func snapshot(workoutID: UUID) async throws -> AthleteCoachWorkoutSnapshot?
    /// 'changed' or 'duplicate'.
    func change(_ params: AthleteChangeCoachWorkoutParams) async throws -> String
}

nonisolated struct SupabaseAthleteCoachWorkoutService: AthleteCoachWorkoutServing {
    func snapshot(workoutID: UUID) async throws -> AthleteCoachWorkoutSnapshot? {
        let rows: [AthleteCoachWorkoutSnapshot] = try await SupabaseManager.client
            .from("workouts")
            .select("id, coach_revision, scheduled_date, completed, locked")
            .eq("id", value: workoutID.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first
    }

    func change(_ params: AthleteChangeCoachWorkoutParams) async throws -> String {
        try await SupabaseManager.client
            .rpc(AthleteCoachWorkoutRPC.change, params: params)
            .execute()
            .value
    }
}

/// Test double. Records every call.
nonisolated final class MockAthleteCoachWorkoutService: AthleteCoachWorkoutServing, @unchecked Sendable {
    private let lock = NSLock()
    private var _sent: [AthleteChangeCoachWorkoutParams] = []
    private var _snapshots: [UUID: AthleteCoachWorkoutSnapshot] = [:]
    /// Thrown by the next calls, in order.
    var changeFailures: [Error] = []
    var snapshotFailure: Error?
    var answer = "changed"

    var sent: [AthleteChangeCoachWorkoutParams] {
        lock.lock(); defer { lock.unlock() }
        return _sent
    }

    func setSnapshot(_ snapshot: AthleteCoachWorkoutSnapshot?, for id: UUID) {
        lock.lock(); defer { lock.unlock() }
        _snapshots[id] = snapshot
    }

    func snapshot(workoutID: UUID) async throws -> AthleteCoachWorkoutSnapshot? {
        if let snapshotFailure { throw snapshotFailure }
        lock.lock(); defer { lock.unlock() }
        return _snapshots[workoutID]
    }

    func change(_ params: AthleteChangeCoachWorkoutParams) async throws -> String {
        lock.lock()
        _sent.append(params)
        let failure = changeFailures.isEmpty ? nil : changeFailures.removeFirst()
        lock.unlock()
        if let failure { throw failure }
        return answer
    }
}

nonisolated enum AthleteCoachWorkoutOutcome: Equatable, Sendable {
    case saved
    case undone
    /// Network trouble: kept on this phone and sent again later.
    case queued
    case failed(AthleteCoachWorkoutError)
}

/// Sends one change: the revision check, then the RPC. Pure apart from the service.
nonisolated enum AthleteCoachWorkoutSender {
    static func send(_ change: AthleteCoachWorkoutChange,
                     using service: any AthleteCoachWorkoutServing) async -> AthleteCoachWorkoutOutcome {
        do {
            guard let current = try await service.snapshot(workoutID: change.workoutID) else {
                return .failed(.changedByCoach)
            }
            guard current.coachRevision == change.seen.coachRevision,
                  current.scheduledDate == change.seen.scheduledDate else {
                return .failed(.changedByCoach)
            }
            guard current.locked else { return .failed(.notLocked) }
            guard !current.completed else { return .failed(.notEditable) }
            _ = try await service.change(change.params)
            return .saved
        } catch {
            let failure = AthleteCoachWorkoutError.map(error)
            return failure == .notSent ? .queued : .failed(failure)
        }
    }
}

/// Exact copy. Names are bidi-isolated. "Coach" is the human coach's first name, never "your coach".
nonisolated enum AthleteCoachWorkoutCopy {
    // Canvas WorkoutCoach board (2026-12-03).
    static let skipThisOne = "Skip this one"
    static let moveToADay = "Move to a day"

    static func caption(_ coach: String) -> String {
        BidiText.fill("{Coach} sees any change. Distance and pace are {Coach}'s call.", ["Coach": coach])
    }

    static func skipDetail(_ coach: String) -> String {
        BidiText.fill("Leave this one out. {Coach} will see it.", ["Coach": coach])
    }

    static let moveDetail = "Pick a free day in the next 4 weeks."

    // Spec v1.3 C8.15 AC2.
    static let confirmTitle = "Change it anyway?"

    static func confirmBody(_ coach: String) -> String {
        BidiText.fill("{Coach} set this workout. {Coach} will see the change.", ["Coach": coach])
    }

    static let skipIt = "Skip it"

    static func moveTo(weekday: String) -> String {
        BidiText.fill("Move to {Weekday}", ["Weekday": weekday])
    }

    static let keepIt = "Keep it"

    // Canvas AthleteConfirm toast.
    static func skippedToast(_ coach: String) -> String {
        BidiText.fill("Skipped · {Coach} will see it", ["Coach": coach])
    }

    static func movedToast(weekday: String, coach: String) -> String {
        BidiText.fill("Moved to {Weekday} · {Coach} will see it", ["Weekday": weekday, "Coach": coach])
    }

    static let undo = "Undo"

    // Picker.
    static let pickDayTitle = "Move to a day"
    static let noFreeDays = "No free days in the next 4 weeks."
    static let cancel = "Cancel"

    // Tags.
    static let changedByYou = "Changed by you"

    static func changedBy(athlete: String) -> String {
        BidiText.fill("Changed by {Athlete}", ["Athlete": athlete])
    }

    static func movedFrom(weekday: String) -> String {
        BidiText.fill("moved from {Weekday}", ["Weekday": weekday])
    }

    static let skipped = "skipped"

    /// Coach side: "Changed by Yoni · moved from Tue" / "Changed by Yoni · skipped".
    static func coachTag(athlete: String, change: String?, originalWeekday: String?) -> String? {
        guard let change else { return nil }
        let head = changedBy(athlete: athlete)
        switch change {
        case "moved":
            guard let originalWeekday else { return head }
            return "\(head) · \(movedFrom(weekday: originalWeekday))"
        case "skipped":
            return "\(head) · \(skipped)"
        default:
            return head
        }
    }

    // Errors.
    static func changedByCoach(_ coach: String) -> String {
        BidiText.fill("{Coach} just changed this workout. Check the new version.", ["Coach": coach])
    }

    static func linkEnded(_ coach: String) -> String {
        BidiText.fill("You're no longer linked to {Coach}. Nothing changed.", ["Coach": coach])
    }

    static func unavailable(_ coach: String) -> String {
        BidiText.fill("This can't be changed right now. Ask {Coach}.", ["Coach": coach])
    }

    /// Spec C8.15 AC7.
    static let dateTaken = CoachLockCopy.dateTaken
    static let notEditable = "This workout can't be changed anymore."
    static let couldNotSave = "Couldn't save. Try again"
    static let savedOffline = "Saved on this phone. It'll send when you're online."
}

nonisolated enum AthleteCoachWorkoutRules {
    /// How far ahead the picker reaches, as the coach's B5 picker (today to today + 27).
    static let maxDaysAhead = 27

    /// AC1: Skip and Move show on a coach-set row from today on, not run, while v2 is on.
    static func offersChange(_ workout: WorkoutSummary, v2Enabled: Bool, today: Date = .now,
                             calendar: Calendar = .current) -> Bool {
        guard v2Enabled, workout.coachLocked, !workout.coachRest, !workout.isComplete,
              workout.coachRevision != nil else { return false }
        return calendar.startOfDay(for: workout.scheduledDate) >= calendar.startOfDay(for: today)
    }

    /// Skip again does nothing new.
    static func offersSkip(_ workout: WorkoutSummary) -> Bool { workout.athleteChange != "skipped" }

    /// AC7: days from today to today + 27, without the workout's own day or any day that has a
    /// workout from any source (AI or coach, rest rows included: the server keeps one row per day).
    static func freeDays(moving workout: WorkoutSummary, planned: [WorkoutSummary], today: Date = .now,
                         calendar: Calendar = .current) -> [Date] {
        let start = calendar.startOfDay(for: today)
        let taken = Set(planned.map { calendar.startOfDay(for: $0.scheduledDate) })
            .union([calendar.startOfDay(for: workout.scheduledDate)])
        return (0...maxDaysAhead).compactMap { offset in
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { return nil }
            return taken.contains(day) ? nil : day
        }
    }

    static func iso(_ date: Date, calendar: Calendar = .current) -> String {
        let parts = calendar.dateComponents([.year, .month, .day], from: date)
        return String(format: "%04d-%02d-%02d", parts.year ?? 0, parts.month ?? 0, parts.day ?? 0)
    }

    /// `yyyy-MM-dd` as a day in `calendar`.
    static func date(fromISO iso: String, calendar: Calendar = .current) -> Date? {
        let parts = iso.split(separator: "-").compactMap { Int($0) }
        guard parts.count == 3 else { return nil }
        return calendar.date(from: DateComponents(year: parts[0], month: parts[1], day: parts[2]))
    }

    /// C8.15 AC3, coach side: "Changed by {Athlete}", with "moved from {Tue}" or "skipped".
    static func coachTag(for workout: CoachWorkoutSummary, athlete: String, calendar: Calendar = .current,
                         locale: Locale = .current) -> String? {
        let original = workout.originalDate.flatMap { date(fromISO: $0, calendar: calendar) }
        return AthleteCoachWorkoutCopy.coachTag(
            athlete: athlete, change: workout.athleteChange,
            originalWeekday: original.map { weekday($0, short: true, calendar: calendar, locale: locale) })
    }

    static func weekday(_ date: Date, short: Bool, calendar: Calendar = .current,
                        locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        // The day was built in this calendar's zone; read it back in the same zone, not the device's.
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.dateFormat = short ? "EEE" : "EEEE"
        return formatter.string(from: date)
    }

    /// "Wed 9 Dec" style label for the picker.
    static func dayLabel(_ date: Date, calendar: Calendar = .current, locale: Locale = .current) -> String {
        let formatter = DateFormatter()
        formatter.calendar = calendar
        // The day was built in this calendar's zone; read it back in the same zone, not the device's.
        formatter.timeZone = calendar.timeZone
        formatter.locale = locale
        formatter.setLocalizedDateFormatFromTemplate("EEEdMMM")
        return formatter.string(from: date)
    }

    static func snapshot(of workout: WorkoutSummary, calendar: Calendar = .current) -> AthleteCoachWorkoutSnapshot? {
        guard let revision = workout.coachRevision else { return nil }
        return AthleteCoachWorkoutSnapshot(id: workout.id, coachRevision: revision,
                                           scheduledDate: iso(workout.scheduledDate, calendar: calendar),
                                           completed: workout.isComplete, locked: workout.coachLocked)
    }
}

/// A confirmed change waiting out its undo window.
struct HeldAthleteCoachWorkoutChange: Identifiable, Equatable {
    var id: UUID { change.id }
    let change: AthleteCoachWorkoutChange
    let toast: String
}

/// The 5 s undo window, then the send, then (on a network failure) the outbox. Shared, so
/// leaving the screen inside the window still sends the change.
@MainActor
@Observable
final class AthleteCoachWorkoutChanges {
    static let shared = AthleteCoachWorkoutChanges()
    static let undoWindow: Duration = .seconds(5)
    static let maxAge: TimeInterval = 14 * 24 * 3600

    private(set) var held: [HeldAthleteCoachWorkoutChange] = []
    /// Sent later: network trouble on the first try. Same request id on every try.
    private(set) var pending: [AthleteCoachWorkoutChange] = []
    /// The last result per workout, for the screen to show. Cleared by `consume`.
    private(set) var results: [UUID: AthleteCoachWorkoutOutcome] = [:]

    @ObservationIgnored private let service: any AthleteCoachWorkoutServing
    @ObservationIgnored private let window: Duration
    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    @ObservationIgnored private let now: () -> Date
    /// The signed-in account. A change is only sent for the account that made it.
    @ObservationIgnored private let sessionUserID: @MainActor () -> UUID?
    @ObservationIgnored private var timers: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var flushing = false
    /// Called after a change reached the server (reload the plan, Watch export, Today).
    /// The app shell swaps in the Supabase refresh (cache and Watch export too).
    @ObservationIgnored var onSaved: @MainActor () async -> Void = {
        NotificationCenter.default.post(name: .runSmartPlanDidChange, object: nil)
    }

    init(service: any AthleteCoachWorkoutServing = SupabaseAthleteCoachWorkoutService(),
         window: Duration = AthleteCoachWorkoutChanges.undoWindow,
         defaults: UserDefaults = .standard,
         key: String = "athleteCoachWorkout.outbox.v1",
         tracker: (any AnalyticsTracking)? = nil,
         now: @escaping () -> Date = Date.init,
         sessionUserID: @escaping @MainActor () -> UUID? = CoachFeedbackSession.currentCoachID) {
        self.service = service
        self.sessionUserID = sessionUserID
        self.window = window
        self.defaults = defaults
        self.key = key
        self.tracker = tracker
        self.now = now
        if let data = defaults.data(forKey: key),
           let items = try? JSONDecoder().decode([AthleteCoachWorkoutChange].self, from: data) {
            pending = items
        }
    }

    nonisolated deinit {}

    func isHeld(_ workoutID: UUID) -> Bool { held.contains { $0.change.workoutID == workoutID } }

    func isPending(_ workoutID: UUID) -> Bool { pending.contains { $0.workoutID == workoutID } }

    /// Starts the undo window. Nothing is sent until it ends.
    func hold(_ change: AthleteCoachWorkoutChange, toast: String) {
        guard !isHeld(change.workoutID) else { return }
        held.append(HeldAthleteCoachWorkoutChange(change: change, toast: toast))
        timers[change.id] = Task { [weak self, window] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            await self?.fire(change.id)
        }
    }

    /// Undo: dropped before anything is sent.
    func undo(_ id: UUID) {
        guard let item = held.first(where: { $0.id == id }) else { return }
        timers[id]?.cancel()
        timers[id] = nil
        held.removeAll { $0.id == id }
        results[item.change.workoutID] = .undone
    }

    /// Sends now (the timer, or tests).
    func fire(_ id: UUID) async {
        guard let item = held.first(where: { $0.id == id }) else { return }
        timers[id] = nil
        held.removeAll { $0.id == id }
        // The account changed during the undo window: keep it for its owner, send nothing now.
        guard sessionUserID() == item.change.ownerID else {
            await finish(item.change, outcome: .queued)
            return
        }
        let outcome = await AthleteCoachWorkoutSender.send(item.change, using: service)
        await finish(item.change, outcome: outcome)
    }

    /// Sends the waiting changes of this account once, in order. Returns how many reached the server.
    @discardableResult
    func flush(ownerID: UUID) async -> Int {
        guard !flushing else { return 0 }
        flushing = true
        defer { flushing = false }
        let cutoff = now().addingTimeInterval(-Self.maxAge)
        save(pending.filter { $0.createdAt >= cutoff })
        var saved = 0
        for item in pending where item.ownerID == ownerID {
            guard sessionUserID() == ownerID else { break }
            let outcome = await AthleteCoachWorkoutSender.send(item, using: service)
            if outcome == .queued { break }
            if outcome == .saved { saved += 1 }
            await finish(item, outcome: outcome)
        }
        return saved
    }

    func consume(_ workoutID: UUID) -> AthleteCoachWorkoutOutcome? {
        results.removeValue(forKey: workoutID)
    }

    private func finish(_ change: AthleteCoachWorkoutChange, outcome: AthleteCoachWorkoutOutcome) async {
        switch outcome {
        case .queued:
            if !pending.contains(where: { $0.id == change.id }) { save(pending + [change]) }
        case .saved, .failed, .undone:
            save(pending.filter { $0.id != change.id })
        }
        results[change.workoutID] = outcome
        if outcome == .saved {
            CoachV2Analytics.track(.athleteChangedCoachWorkout(action: change.action.rawValue),
                                   to: tracker ?? Analytics.shared)
        }
        if outcome == .saved || (outcome.failure?.reloads ?? false) {
            await onSaved()
        }
    }

    private func save(_ items: [AthleteCoachWorkoutChange]) {
        pending = items
        if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}

extension AthleteCoachWorkoutOutcome {
    var failure: AthleteCoachWorkoutError? {
        if case .failed(let error) = self { return error }
        return nil
    }
}
