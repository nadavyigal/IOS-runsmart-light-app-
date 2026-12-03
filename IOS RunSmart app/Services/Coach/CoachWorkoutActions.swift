import Foundation
import Observation

// "Coach" here means a HUMAN coach (Coach Mode), not the AI coach.
//
// C8.4 (UX spec §B.6, plan v1.3 C8.4 AC2-AC4): move, delete, replace and swap are held on this
// phone for 5 s behind an "… · Undo" toast. Undo inside the window sends nothing, so nothing is
// queued for the athlete's bundled push either. After the window the RPCs go out. There is no
// server undo: after 5 s the coach changes it again by hand.
//
// Replace and swap are two RPCs each (the server keeps one row per day and has no swap RPC), so
// the second can fail after the first landed. That case reports `.partlySaved` and the screen
// reloads, so the coach sees both days as the server has them.

/// Gate for "Swap days" (B6). Founder decision 2026-12-03: C8.4 ships Replace only. Swap stays
/// built but off; turning it on is a new founder decision (it is two updates that can fail halfway).
nonisolated enum CoachWorkoutMovePolicy {
    static let offersSwap = false
    static let undoWindow: Duration = .seconds(5)
}

extension CoachWorkoutSummary: Identifiable {}

/// One change the coach asked for, before it is sent.
nonisolated enum CoachWorkoutChange: Equatable, Sendable {
    /// To a free day.
    case move(CoachWorkoutSummary, toISO: String)
    /// The day becomes a coach rest row ("Rest (from {Coach})").
    case delete(CoachWorkoutSummary)
    /// `mover`'s workout goes onto `occupant`'s day (the occupant's row takes its fields), and
    /// `mover`'s own day becomes a rest row. Also used to move onto a rest day.
    case replace(mover: CoachWorkoutSummary, occupant: CoachWorkoutSummary)
    /// The two rows exchange their planned fields.
    case swap(CoachWorkoutSummary, CoachWorkoutSummary)

    var athleteID: UUID {
        switch self {
        case .move(let workout, _), .delete(let workout): workout.athleteID
        case .replace(let mover, _): mover.athleteID
        case .swap(let first, _): first.athleteID
        }
    }

    /// The rows this change touches: an edit opened on one of them while it is held would race it.
    var workoutIDs: Set<UUID> {
        switch self {
        case .move(let workout, _), .delete(let workout): [workout.id]
        case .replace(let mover, let occupant): [mover.id, occupant.id]
        case .swap(let first, let second): [first.id, second.id]
        }
    }

    /// What the coach screens show while the change is held: the rows as they will be.
    func applied(to workouts: [CoachWorkoutSummary]) -> [CoachWorkoutSummary] {
        workouts.map { row in
            switch self {
            case .move(let workout, let iso):
                return row.id == workout.id ? row.with(scheduledDate: iso, source: .some("coach"), locked: true) : row
            case .delete(let workout):
                return row.id == workout.id ? Self.rest(row) : row
            case .replace(let mover, let occupant):
                if row.id == occupant.id { return Self.copy(mover, onto: row) }
                if row.id == mover.id { return Self.rest(row) }
                return row
            case .swap(let first, let second):
                if row.id == first.id { return Self.copy(second, onto: row) }
                if row.id == second.id { return Self.copy(first, onto: row) }
                return row
            }
        }
    }

    private static func rest(_ row: CoachWorkoutSummary) -> CoachWorkoutSummary {
        row.with(type: "rest", plannedDistance: 0, plannedDurationMinutes: .some(nil), targetPace: .some(nil),
                 notes: .some(nil), source: .some("coach"), locked: true, coachEdited: false)
    }

    private static func copy(_ source: CoachWorkoutSummary, onto row: CoachWorkoutSummary) -> CoachWorkoutSummary {
        row.with(type: source.type, plannedDistance: source.plannedDistance,
                 plannedDurationMinutes: .some(source.plannedDurationMinutes), targetPace: .some(source.targetPace),
                 notes: .some(source.notes), source: .some("coach"), locked: true,
                 coachEdited: row.coachEdited || row.source != "coach")
    }
}

nonisolated enum CoachWorkoutChangeOutcome: Equatable, Sendable {
    case saved
    case undone
    /// Nothing changed on the server.
    case failed(CoachWorkoutError)
    /// Replace or swap: the first RPC landed, the second didn't.
    case partlySaved
}

/// Sends one change. Pure apart from the service, so the tests drive it directly.
nonisolated enum CoachWorkoutChangeSender {
    static func send(_ change: CoachWorkoutChange, using service: any CoachWorkoutServing) async -> CoachWorkoutChangeOutcome {
        do {
            switch change {
            case .move(let workout, let iso):
                guard let revision = workout.coachRevision else { return .failed(.rejected) }
                _ = try await service.move(CoachMoveWorkoutParams(p_id: workout.id, p_new_date: iso, p_revision: revision))
                return .saved
            case .delete(let workout):
                guard let revision = workout.coachRevision else { return .failed(.rejected) }
                _ = try await service.delete(CoachDeleteWorkoutParams(p_id: workout.id, p_revision: revision))
                return .saved
            case .replace(let mover, let occupant):
                guard let first = CoachUpdateWorkoutParams.copying(mover, onto: occupant),
                      let moverRevision = mover.coachRevision else { return .failed(.rejected) }
                _ = try await service.update(first)
                do {
                    _ = try await service.delete(CoachDeleteWorkoutParams(p_id: mover.id, p_revision: moverRevision))
                } catch {
                    return .partlySaved
                }
                return .saved
            case .swap(let first, let second):
                guard let one = CoachUpdateWorkoutParams.copying(second, onto: first),
                      let two = CoachUpdateWorkoutParams.copying(first, onto: second) else { return .failed(.rejected) }
                _ = try await service.update(one)
                do {
                    _ = try await service.update(two)
                } catch {
                    return .partlySaved
                }
                return .saved
            }
        } catch {
            return .failed(CoachWorkoutError.map(error).forExistingWorkout())
        }
    }
}

/// A change waiting out its undo window.
struct HeldCoachWorkoutChange: Identifiable, Equatable {
    let id: UUID
    let change: CoachWorkoutChange
    /// "Moved to Wednesday", "Deleted": the toast adds " · Undo".
    let toast: String
}

/// The undo window. Shared, so leaving the screen inside the 5 s still sends the change.
@MainActor
@Observable
final class CoachWorkoutChangeQueue {
    static let shared = CoachWorkoutChangeQueue()

    private(set) var held: [HeldCoachWorkoutChange] = []
    /// The last result per athlete, for the screen to show and reload on. Cleared by `consume`.
    private(set) var results: [UUID: CoachWorkoutChangeOutcome] = [:]

    @ObservationIgnored private let service: any CoachWorkoutServing
    @ObservationIgnored private let window: Duration
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    @ObservationIgnored private var timers: [UUID: Task<Void, Never>] = [:]

    init(service: any CoachWorkoutServing = SupabaseCoachWorkoutService(),
         window: Duration = CoachWorkoutMovePolicy.undoWindow,
         tracker: (any AnalyticsTracking)? = nil) {
        self.service = service
        self.window = window
        self.tracker = tracker
    }

    nonisolated deinit {}

    func held(for athleteID: UUID) -> [HeldCoachWorkoutChange] {
        held.filter { $0.change.athleteID == athleteID }
    }

    /// True while a held change touches this row.
    func isHeld(_ workoutID: UUID) -> Bool {
        held.contains { $0.change.workoutIDs.contains(workoutID) }
    }

    /// Starts the window. Returns the id the toast's Undo passes back.
    @discardableResult
    func hold(_ change: CoachWorkoutChange, toast: String) -> UUID {
        let item = HeldCoachWorkoutChange(id: UUID(), change: change, toast: toast)
        held.append(item)
        timers[item.id] = Task { [weak self, window] in
            try? await Task.sleep(for: window)
            guard !Task.isCancelled else { return }
            await self?.fire(item.id)
        }
        return item.id
    }

    /// Undo: the change is dropped before anything is sent.
    func undo(_ id: UUID) {
        guard let item = held.first(where: { $0.id == id }) else { return }
        timers[id]?.cancel()
        timers[id] = nil
        held.removeAll { $0.id == id }
        results[item.change.athleteID] = .undone
    }

    /// Sends now (tests, or a screen that must not wait).
    func fire(_ id: UUID) async {
        guard let item = held.first(where: { $0.id == id }) else { return }
        timers[id] = nil
        // Out of the undo window before the RPC leaves: the toast's Undo goes away and can't
        // claim to stop a change that is already on its way. The screen keeps showing the change
        // until it reloads on the result.
        held.removeAll { $0.id == id }
        let outcome = await CoachWorkoutChangeSender.send(item.change, using: service)
        if outcome == .saved || outcome == .partlySaved { track(item.change) }
        results[item.change.athleteID] = outcome
    }

    func consume(_ athleteID: UUID) -> CoachWorkoutChangeOutcome? {
        results.removeValue(forKey: athleteID)
    }

    /// v1.3 §3.8 `coach_workout_saved`. Never the athlete, date or note.
    private func track(_ change: CoachWorkoutChange) {
        let (action, source): (String, String?) = switch change {
        case .move(let workout, _): ("move", workout.source)
        case .delete(let workout): ("delete", workout.source)
        case .replace(let mover, _): ("move", mover.source)
        case .swap(let first, _): ("move", first.source)
        }
        CoachV2Analytics.track(.coachWorkoutSaved(action: action, sourceBefore: source ?? "ai", hasSteps: false),
                               to: tracker ?? Analytics.shared)
    }
}

/// What the B5 move picker should do with a chosen day.
nonisolated enum CoachMoveTarget: Equatable, Sendable {
    /// The same day: nothing to do.
    case unchanged
    case free
    /// A rest row (RunSmart or coach): the workout takes it over, no question asked.
    case rest(CoachWorkoutSummary)
    /// B6: Swap / Replace / Cancel.
    case occupied(CoachWorkoutSummary)
    /// A past day, a completed occupant, or one this screen can't change: not offered (B6).
    case blocked

    /// `rows` are the athlete's loaded rows from today on, rest rows included.
    static func resolve(moving workout: CoachWorkoutSummary, toISO iso: String, todayISO: String,
                        rows: [CoachWorkoutSummary]) -> CoachMoveTarget {
        if iso == workout.scheduledDate { return .unchanged }
        if iso < todayISO { return .blocked }
        guard let occupant = rows.first(where: { $0.scheduledDate == iso && $0.id != workout.id }) else { return .free }
        guard !occupant.completed, occupant.coachRevision != nil else { return .blocked }
        return WorkoutAdherence.counts(occupant) ? .occupied(occupant) : .rest(occupant)
    }
}
