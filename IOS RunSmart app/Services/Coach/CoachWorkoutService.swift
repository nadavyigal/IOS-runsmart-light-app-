import Foundation
import Observation
import Supabase

// C8.2: a human coach adds one simple workout to an athlete's plan (UX spec §B.4, B2 editor).
// The server RPC is `coach_create_workout` (M6a, supabase/migrations/20261127100000_coach_workout_locks.sql).
// The row it writes is `source = 'coach'`, `locked = true`, so the AI and the athlete can't change it.

nonisolated enum CoachWorkoutRPC {
    static let create = "coach_create_workout"
}

/// The B2 type menu. `dbType` is the `workouts.type` value the RPC accepts.
nonisolated enum CoachWorkoutKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case easy, long, tempo, intervals, recovery, race, rest

    var id: String { rawValue }

    var label: String {
        switch self {
        case .easy: "Easy"
        case .long: "Long"
        case .tempo: "Tempo"
        case .intervals: "Intervals"
        case .recovery: "Recovery"
        case .race: "Race"
        case .rest: "Rest"
        }
    }

    /// The database has no plain "race" type. Race pace is the closest one the AI plans also use.
    var dbType: String {
        switch self {
        case .race: "race-pace"
        default: rawValue
        }
    }

    /// The athlete-facing title, the same words `CoachMetricFormat.workoutTitle` uses on the coach screens.
    var title: String {
        switch self {
        case .easy: "Easy run"
        case .long: "Long run"
        case .tempo: "Tempo run"
        case .intervals: "Intervals"
        case .recovery: "Recovery run"
        case .race: "Race pace run"
        case .rest: "Rest day"
        }
    }
}

nonisolated enum CoachWorkoutTarget: String, CaseIterable, Codable, Identifiable, Sendable {
    case distance, time

    var id: String { rawValue }
    var label: String { self == .distance ? "Distance" : "Time" }
}

/// Exact strings from UX spec §B.4, plus the server outcomes the editor shows.
nonisolated enum CoachWorkoutCopy {
    static let pickLaterDay = "Pick today or a later day"
    static let distanceRange = "Enter a distance between 0.5 and 50 km"
    static let timeRange = "Enter a time between 5 minutes and 5 hours"
    static let paceOrder = "The faster pace should come first"
    static let noteTooLong = "Keep notes under 500 characters"
    static let anyPace = "Any pace"
    /// Same words as `CoachLockCopy.dateTaken` (C8.15 AC7).
    static let dateTaken = "That day already has a workout."
    static let couldNotSave = "Couldn't save. Try again"
    static let waitingToSync = "Waiting to sync"
    static let addWorkout = "Add workout"
    static let discard = "Discard"
    static let discardChanges = "Discard changes?"
    static let keepEditing = "Keep editing"

    static func header(athlete: String) -> String {
        BidiText.fill("New workout for {Athlete}", ["Athlete": athlete])
    }

    static func noteLabel(athlete: String) -> String {
        BidiText.fill("Note to {Athlete}", ["Athlete": athlete])
    }

    static func savedOffline(athlete: String) -> String {
        BidiText.fill("Saved on this phone. It'll reach {Athlete} when you're online.", ["Athlete": athlete])
    }

    static func todayWarning(athlete: String) -> String {
        BidiText.fill("{Athlete} may already be out running. Changes show on their next refresh.", ["Athlete": athlete])
    }

    static func linkEnded(athlete: String) -> String {
        BidiText.fill("{Athlete} is no longer linked. This change wasn't saved.", ["Athlete": athlete])
    }

    @MainActor
    static func needsLatestApp(athlete: String) -> String {
        BidiText.fill("{Athlete} needs the latest {App}", ["Athlete": athlete, "App": RunSmartBrand.appName])
    }

    static func noPlan(athlete: String) -> String {
        BidiText.fill("{Athlete} doesn't have a plan yet.", ["Athlete": athlete])
    }

    static func added(athlete: String) -> String {
        BidiText.fill("Added to {Athlete}'s plan", ["Athlete": athlete])
    }

    /// Athlete side, carry-over rule 2: a workout the coach created.
    static func fromCoach(_ coach: String) -> String {
        BidiText.fill("From {Coach}", ["Coach": coach])
    }
}

/// What the coach filled in. Pure value: validation and the RPC parameters come from it.
nonisolated struct CoachWorkoutDraft: Equatable, Codable, Sendable {
    static let noteLimit = 500
    static let noteCounterFrom = 450
    static let distanceRange: ClosedRange<Double> = 0.5...50
    static let minutesRange: ClosedRange<Int> = 5...300
    /// The date picker's reach: today through today + 27 (§B.4).
    static let maxDaysAhead = 27

    var date: Date
    var kind: CoachWorkoutKind = .easy
    var target: CoachWorkoutTarget = .distance
    /// Text as typed, so "5," or an empty field shows the range message instead of a silent 0.
    var distanceText = "5"
    var minutesText = "30"
    var usesPace = false
    /// Seconds per km. `paceFrom` is the faster end.
    var paceFrom = 300
    var paceTo = 330
    var note = ""

    var distanceKm: Double? {
        let text = distanceText.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: ",", with: ".")
        return Double(text)
    }

    var minutes: Int? { Int(minutesText.trimmingCharacters(in: .whitespaces)) }

    var trimmedNote: String { note.trimmingCharacters(in: .whitespacesAndNewlines) }

    var showsTarget: Bool { kind != .rest }

    /// Field errors in display order. Empty means Save is allowed.
    func errors(today: Date, calendar: Calendar) -> [CoachWorkoutField: String] {
        var result: [CoachWorkoutField: String] = [:]
        if calendar.startOfDay(for: date) < calendar.startOfDay(for: today) {
            result[.date] = CoachWorkoutCopy.pickLaterDay
        }
        if showsTarget {
            switch target {
            case .distance:
                if distanceKm.map({ !Self.distanceRange.contains($0) }) ?? true {
                    result[.target] = CoachWorkoutCopy.distanceRange
                }
            case .time:
                if minutes.map({ !Self.minutesRange.contains($0) }) ?? true {
                    result[.target] = CoachWorkoutCopy.timeRange
                }
            }
            if usesPace, paceFrom > paceTo {
                result[.pace] = CoachWorkoutCopy.paceOrder
            }
        }
        if note.count > Self.noteLimit {
            result[.note] = CoachWorkoutCopy.noteTooLong
        }
        return result
    }

    /// Text summary written first in `notes`, so 1.2.6 and text-parsing paths can read the workout (G4).
    var summary: String {
        guard showsTarget else { return kind.title }
        var parts = [kind.title]
        switch target {
        case .distance: parts.append("\(CoachWorkoutFormat.distance(distanceKm ?? 0)) km")
        case .time: parts.append("\(minutes ?? 0) min")
        }
        if usesPace {
            parts.append("\(CoachWorkoutFormat.pace(paceFrom))–\(CoachWorkoutFormat.pace(paceTo)) /km")
        }
        return parts.joined(separator: " · ")
    }

    /// What goes into `workouts.notes`: the summary, then the coach's own words, unchanged.
    var notesText: String {
        trimmedNote.isEmpty ? summary : "\(summary)\n\n\(trimmedNote)"
    }

    /// The RPC parameters. Distance target: km and no duration. Time target: 0 km and minutes.
    /// Rest: 0 km, no duration, no pace. The table has one pace column: the middle of the range
    /// (the live-run guide uses one target); the summary carries the full range.
    func params(athleteID: UUID, workoutID: UUID, calendar: Calendar) -> CoachCreateWorkoutParams {
        var distance = 0.0
        var duration: Int?
        var pace: Int?
        if showsTarget {
            switch target {
            case .distance: distance = (distanceKm ?? 0).rounded(toPlaces: 2)
            case .time: duration = minutes
            }
            if usesPace { pace = (paceFrom + paceTo) / 2 }
        }
        return CoachCreateWorkoutParams(
            p_athlete: athleteID, p_id: workoutID, p_date: CoachReadDay.iso(date, calendar: calendar),
            p_type: kind.dbType, p_distance: distance, p_duration: duration, p_pace: pace,
            p_notes: notesText, p_workout_structure: nil, p_intensity: nil
        )
    }
}

nonisolated enum CoachWorkoutField: String, Hashable, Sendable {
    case date, target, pace, note
}

nonisolated enum CoachWorkoutFormat {
    /// "5", "5.5", "21.1": no trailing zeros.
    static func distance(_ km: Double) -> String {
        let rounded = km.rounded(toPlaces: 2)
        if rounded == rounded.rounded() { return String(Int(rounded)) }
        var text = String(format: "%.2f", rounded)
        while text.hasSuffix("0") { text.removeLast() }
        return text
    }

    /// 330 → "5:30".
    static func pace(_ secondsPerKm: Int) -> String {
        String(format: "%d:%02d", secondsPerKm / 60, secondsPerKm % 60)
    }

    /// VoiceOver: "5 minutes 30 seconds per kilometer".
    static func spokenPace(_ secondsPerKm: Int) -> String {
        let minutes = secondsPerKm / 60
        let seconds = secondsPerKm % 60
        return seconds == 0
            ? "\(minutes) minutes per kilometer"
            : "\(minutes) minutes \(seconds) seconds per kilometer"
    }

    /// The pace wheel values: 2:30 to 12:00 per km, every 5 seconds.
    static let paceOptions: [Int] = Array(stride(from: 150, through: 720, by: 5))
}

nonisolated private extension Double {
    func rounded(toPlaces places: Int) -> Double {
        let factor = pow(10.0, Double(places))
        return (self * factor).rounded() / factor
    }
}

/// Every key is always sent (nulls included) so PostgREST picks the 10-argument function.
nonisolated struct CoachCreateWorkoutParams: Codable, Equatable, Sendable {
    let p_athlete: UUID
    let p_id: UUID
    /// `yyyy-MM-dd`.
    let p_date: String
    let p_type: String
    let p_distance: Double
    let p_duration: Int?
    let p_pace: Int?
    let p_notes: String
    /// Always nil in C8.2 (sent as JSON null). C8.3 replaces this with the step structure.
    let p_workout_structure: String?
    let p_intensity: String?

    enum CodingKeys: String, CodingKey {
        case p_athlete, p_id, p_date, p_type, p_distance, p_duration, p_pace, p_notes, p_workout_structure, p_intensity
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_athlete, forKey: .p_athlete)
        try c.encode(p_id, forKey: .p_id)
        try c.encode(p_date, forKey: .p_date)
        try c.encode(p_type, forKey: .p_type)
        try c.encode(p_distance, forKey: .p_distance)
        try c.encode(p_duration, forKey: .p_duration)
        try c.encode(p_pace, forKey: .p_pace)
        try c.encode(p_notes, forKey: .p_notes)
        // C8.3 adds steps. A simple workout sends JSON null, never a string.
        try c.encodeNil(forKey: .p_workout_structure)
        try c.encode(p_intensity, forKey: .p_intensity)
    }
}

/// Why a save didn't reach the athlete's plan.
nonisolated enum CoachWorkoutError: Error, Equatable, Sendable {
    /// Network or server trouble. The workout waits on the phone and is sent again.
    case notSent
    /// `not_coach` / `link_inactive`: the athlete is no longer linked. Never retried.
    case linkEnded
    /// `v2_unavailable`: the athlete's app is too old, or the kill switch is on.
    case needsLatestApp
    case dateTaken
    /// `workout_not_editable` (a past day) or `invalid_workout` with detail `date`.
    case pastDay
    case noActivePlan
    /// Bad input or any other permanent refusal. Not retried.
    case rejected
    /// PGRST202: the RPC is not deployed on this server.
    case unavailable

    static func map(_ error: Error) -> CoachWorkoutError {
        if let known = error as? CoachWorkoutError { return known }
        guard let postgrest = error as? PostgrestError else { return .notSent }
        // PGRST202: the RPC isn't on this server (same test as CoachLockError.isMissingFunction).
        if postgrest.code == "PGRST202" || postgrest.message.contains("Could not find the function") {
            return .unavailable
        }
        switch postgrest.message {
        case "not_coach", "link_inactive": return .linkEnded
        case "v2_unavailable": return .needsLatestApp
        case "date_taken": return .dateTaken
        case "workout_not_editable": return .pastDay
        case "no_active_plan": return .noActivePlan
        case "invalid_workout":
            return postgrest.detail == "date" ? .pastDay : .rejected
        case "invalid_structure", "bad_workout_id": return .rejected
        // The session dropped mid-save: keep it for the coach to send once signed in again.
        case "not authenticated": return .notSent
        default:
            if let code = postgrest.code, ["22023", "22P02", "P0001", "P0002", "23505", "23514", "42501"].contains(code) {
                return .rejected
            }
            return .notSent
        }
    }

    /// The editor's inline message for a refused save. Nil: no inline message (queued or link ended).
    @MainActor
    func message(athlete: String) -> String? {
        switch self {
        case .notSent, .linkEnded: nil
        case .needsLatestApp: CoachWorkoutCopy.needsLatestApp(athlete: athlete)
        case .dateTaken: CoachWorkoutCopy.dateTaken
        case .pastDay: CoachWorkoutCopy.pickLaterDay
        case .noActivePlan: CoachWorkoutCopy.noPlan(athlete: athlete)
        case .rejected, .unavailable: CoachWorkoutCopy.couldNotSave
        }
    }
}

nonisolated protocol CoachWorkoutServing: Sendable {
    /// Returns the row's coach revision (1). A retry with the same `p_id` returns it again, never a second row.
    func create(_ params: CoachCreateWorkoutParams) async throws -> Int
}

nonisolated struct SupabaseCoachWorkoutService: CoachWorkoutServing {
    func create(_ params: CoachCreateWorkoutParams) async throws -> Int {
        try await SupabaseManager.client
            .rpc(CoachWorkoutRPC.create, params: params)
            .execute()
            .value
    }
}

/// In-memory stand-in for tests and previews. Behaves like the RPC's retry rule.
nonisolated final class MockCoachWorkoutService: CoachWorkoutServing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var created: [UUID: CoachCreateWorkoutParams] = [:]
    private(set) var calls = 0
    var failure: Error?
    /// Tests: runs during the request (for example, another account signs in).
    var onCreate: (@MainActor () -> Void)?

    init(failure: Error? = nil) { self.failure = failure }

    func create(_ params: CoachCreateWorkoutParams) async throws -> Int {
        if let onCreate { await onCreate() }
        return try lock.withLock {
            calls += 1
            if let failure { throw failure }
            if created[params.p_id] != nil { return 1 }
            if created.values.contains(where: { $0.p_athlete == params.p_athlete && $0.p_date == params.p_date }) {
                throw CoachWorkoutError.dateTaken
            }
            created[params.p_id] = params
            return 1
        }
    }
}

/// A workout saved on this phone that hasn't reached the server.
nonisolated struct PendingCoachWorkout: Codable, Equatable, Identifiable, Sendable {
    enum Status: String, Codable, Sendable {
        /// Queued. The chip says "Waiting to sync".
        case waiting
        /// The link ended before it synced (AC6). Stays until the coach taps Discard.
        case linkEnded
        /// The server refused it on sync (for example the day was taken meanwhile). Stays until Discard.
        case failed
    }

    let id: UUID
    let coachID: UUID
    let athleteID: UUID
    let params: CoachCreateWorkoutParams
    /// The type title and summary, for the pending row. No network needed to draw it.
    let title: String
    let summary: String
    let createdAt: Date
    var status: Status = .waiting
    var failure: CoachWorkoutError?

    var dateISO: String { params.p_date }
}

extension CoachWorkoutError: Codable {}

/// What happened to one save.
nonisolated enum CoachWorkoutSendOutcome: Equatable, Sendable {
    case saved
    /// Network trouble: kept on the phone. The editor shows the offline toast.
    case queued
    case failed(CoachWorkoutError)
    /// Another coach is signed in now. Nothing sent.
    case skipped
}

/// The coach-workout queue (AC3). It lives in UserDefaults so it survives a relaunch, and every
/// send reuses the workout's own id, so a send that reached the server before the connection
/// dropped returns the same row instead of making a second one.
@MainActor
@Observable
final class CoachWorkoutOutbox {
    static let shared = CoachWorkoutOutbox()
    static let maxAge: TimeInterval = 14 * 24 * 3600

    @ObservationIgnored private let defaults: UserDefaults
    @ObservationIgnored private let key: String
    @ObservationIgnored private let sessionCoachID: @MainActor () -> UUID?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var flushing = false

    private(set) var pending: [PendingCoachWorkout] = []

    init(defaults: UserDefaults = .standard,
         key: String = "coachWorkout.outbox.v1",
         sessionCoachID: @escaping @MainActor () -> UUID? = CoachFeedbackSession.currentCoachID,
         now: @escaping () -> Date = Date.init) {
        self.defaults = defaults
        self.key = key
        self.sessionCoachID = sessionCoachID
        self.now = now
        if let data = defaults.data(forKey: key),
           let items = try? JSONDecoder().decode([PendingCoachWorkout].self, from: data) {
            pending = items
        }
    }

    nonisolated deinit {}

    func pending(coachID: UUID, athleteID: UUID) -> [PendingCoachWorkout] {
        pending.filter { $0.coachID == coachID && $0.athleteID == athleteID }
    }

    /// Dates (`yyyy-MM-dd`) that already hold a queued workout for this athlete.
    func pendingDates(coachID: UUID, athleteID: UUID) -> Set<String> {
        Set(pending(coachID: coachID, athleteID: athleteID).map(\.dateISO))
    }

    func discard(id: UUID) { save(pending.filter { $0.id != id }) }

    /// The editor's Save. A network failure queues the workout; anything else is answered now.
    func send(_ item: PendingCoachWorkout, using service: any CoachWorkoutServing) async -> CoachWorkoutSendOutcome {
        guard sessionCoachID() == item.coachID else { return .skipped }
        do {
            _ = try await service.create(item.params)
            discard(id: item.id)
            return .saved
        } catch {
            var failure = CoachWorkoutError.map(error)
            // Another account signed in during the request: keep it queued for this coach.
            if sessionCoachID() != item.coachID { failure = .notSent }
            if failure == .notSent {
                upsert(item)
                return .queued
            }
            discard(id: item.id)
            return .failed(failure)
        }
    }

    /// Sends this coach's waiting workouts once, in order. Returns how many reached the server.
    /// A link that ended, or a refusal, stays visible with its reason until the coach discards it.
    @discardableResult
    func flush(using service: any CoachWorkoutServing, coachID: UUID) async -> Int {
        guard !flushing else { return 0 }
        flushing = true
        defer { flushing = false }
        let cutoff = now().addingTimeInterval(-Self.maxAge)
        // Refused rows also expire, so one for an athlete the coach can no longer open doesn't stay forever.
        save(pending.filter { $0.createdAt >= cutoff })

        var saved = 0
        for item in pending where item.coachID == coachID && item.status == .waiting {
            guard sessionCoachID() == coachID else { break }
            // Discarded while an earlier item was sending.
            guard pending.contains(where: { $0.id == item.id && $0.status == .waiting }) else { continue }
            do {
                _ = try await service.create(item.params)
                discard(id: item.id)
                saved += 1
            } catch {
                if error is CancellationError { break }
                let failure = CoachWorkoutError.map(error)
                // The shared client may have sent this as another account that signed in meanwhile.
                // Its refusal says nothing about this coach's link: keep the item for this coach.
                guard sessionCoachID() == coachID else { break }
                switch failure {
                case .notSent, .unavailable, .needsLatestApp:
                    // Offline, not deployed yet, or the kill switch: try again on the next flush.
                    continue
                case .linkEnded:
                    mark(item.id, status: .linkEnded, failure: failure)
                default:
                    mark(item.id, status: .failed, failure: failure)
                }
            }
        }
        return saved
    }

    private func upsert(_ item: PendingCoachWorkout) {
        var items = pending.filter { $0.id != item.id }
        items.append(item)
        save(items)
    }

    private func mark(_ id: UUID, status: PendingCoachWorkout.Status, failure: CoachWorkoutError) {
        save(pending.map { item in
            guard item.id == id else { return item }
            var changed = item
            changed.status = status
            changed.failure = failure
            return changed
        })
    }

    private func save(_ items: [PendingCoachWorkout]) {
        pending = items
        if items.isEmpty {
            defaults.removeObject(forKey: key)
        } else if let data = try? JSONEncoder().encode(items) {
            defaults.set(data, forKey: key)
        }
    }
}
