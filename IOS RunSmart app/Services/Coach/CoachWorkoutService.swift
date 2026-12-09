import Foundation
import Observation
import Supabase

// C8.2: a human coach adds one simple workout to an athlete's plan (UX spec §B.4, B2 editor).
// The server RPC is `coach_create_workout` (M6a, supabase/migrations/20261127100000_coach_workout_locks.sql).
// The row it writes is `source = 'coach'`, `locked = true`, so the AI and the athlete can't change it.

nonisolated enum CoachWorkoutRPC {
    static let create = "coach_create_workout"
    /// C8.4. Each takes `p_revision` (the row's `coach_revision` from the v2 read) and returns the new one.
    static let update = "coach_update_workout"
    static let move = "coach_move_workout"
    static let delete = "coach_delete_workout"
}

/// The B2 type menu. `dbType` is the `workouts.type` value the RPC accepts.
nonisolated enum CoachWorkoutKind: String, CaseIterable, Codable, Identifiable, Sendable {
    case easy, long, tempo, intervals, recovery, race, rest
    /// C8.4: types RunSmart plans also use. Not in the add menu; kept when the coach edits such a workout.
    case hill, fartlek, timeTrial = "time-trial"

    var id: String { rawValue }

    /// The B2 type menu (§B.4), with Hills from the P4.6 Add sheet.
    static let menu: [CoachWorkoutKind] = [.easy, .long, .tempo, .intervals, .hill, .recovery, .race, .rest]
    /// P4.6 "Plan a workout" for Me. No Rest; parkrun needs a `workouts.type` the table doesn't allow.
    static let ownMenu: [CoachWorkoutKind] = menu.filter { $0 != .rest }

    /// The menu, plus `current` when it is one of the extra types (editing a RunSmart hill workout).
    static func menu(including current: CoachWorkoutKind) -> [CoachWorkoutKind] {
        menu.contains(current) ? menu : menu + [current]
    }

    /// A `workouts.type` value. Nil for a type the coach editor doesn't know.
    init?(dbType: String) {
        let value = dbType.trimmingCharacters(in: .whitespaces).lowercased()
        if value == "race-pace" { self = .race; return }
        self.init(rawValue: value)
    }

    var label: String {
        switch self {
        case .easy: "Easy"
        case .long: "Long"
        case .tempo: "Tempo"
        case .intervals: "Intervals"
        case .recovery: "Recovery"
        case .race: "Race"
        case .rest: "Rest"
        case .hill: "Hills"
        case .fartlek: "Fartlek"
        case .timeTrial: "Time trial"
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
        case .hill: "Hill repeats"
        case .fartlek: "Fartlek run"
        case .timeTrial: "Time trial"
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

    // C8.4 (UX spec §B.6, plan v1.3 C8.4).
    static let edit = "Edit"
    static let moveTo = "Move to…"
    static let editDetail = "Change the type, distance, pace or note."
    static let moveDetail = "Pick another day in the next 4 weeks."
    static let delete = "Delete"
    static let cancel = "Cancel"
    static let undo = "Undo"
    static let swapDays = "Swap days"
    static let replaceIt = "Replace it"
    static let loadLatest = "Load latest"
    static let keepMine = "Keep mine"
    static let setByYou = "Set by you"
    static let changedElsewhere = "This workout changed on another phone."
    static let partlySaved = "Only part of the change saved. Check both days."
    static let deletedToast = "Deleted"
    static let saved = "Saved"

    static func editHeader(weekday: String) -> String {
        BidiText.fill("Edit {Weekday}'s workout", ["Weekday": weekday])
    }

    /// AC1: shown in the editor when the row is a RunSmart (AI) workout.
    @MainActor
    static var takesOverAI: String {
        BidiText.fill("Saving makes this your workout. {App} won't change it.", ["App": RunSmartBrand.appName])
    }

    static func alreadyRan(athlete: String) -> String {
        BidiText.fill("{Athlete} already ran this workout, so it can't be changed.", ["Athlete": athlete])
    }

    static func movedTo(weekday: String) -> String {
        BidiText.fill("Moved to {Weekday}", ["Weekday": weekday])
    }

    static func swapped(weekday: String) -> String {
        BidiText.fill("Swapped with {Weekday}", ["Weekday": weekday])
    }

    static func replaced(weekday: String) -> String {
        BidiText.fill("Replaced {Weekday}'s workout", ["Weekday": weekday])
    }

    static func moveTitle(type: String) -> String {
        BidiText.fill("Move {Type} to", ["Type": type])
    }

    /// B6 title: "{Weekday} already has {type} {metric}".
    static func occupied(weekday: String, type: String, metric: String?) -> String {
        guard let metric, !metric.isEmpty else {
            return BidiText.fill("{Weekday} already has {Type}", ["Weekday": weekday, "Type": type])
        }
        return BidiText.fill("{Weekday} already has {Type} {Metric}", ["Weekday": weekday, "Type": type, "Metric": metric])
    }

    static func replaceYour(type: String) -> String {
        BidiText.fill("Replace your {Type}", ["Type": type])
    }

    /// B7.
    static func deleteTitle(weekday: String, type: String, athlete: String) -> String {
        BidiText.fill("Delete {Weekday}'s {Type} for {Athlete}?", ["Weekday": weekday, "Type": type, "Athlete": athlete])
    }

    static func deleteBody(athlete: String) -> String {
        BidiText.fill("{Athlete} will see a rest day.", ["Athlete": athlete])
    }

    static func onlyThisAthlete(athlete: String) -> String {
        BidiText.fill("Only {Athlete}'s plan changes.", ["Athlete": athlete])
    }

    /// Athlete side, G7 tags.
    static func editedBy(_ coach: String) -> String {
        BidiText.fill("Edited by {Coach}", ["Coach": coach])
    }

    static func restFrom(_ coach: String) -> String {
        BidiText.fill("Rest (from {Coach})", ["Coach": coach])
    }

    static let updatedPill = "Updated"

    static func toastWithUndo(_ text: String) -> String { "\(text) · \(undo)" }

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
    /// `coach_workout_fields_check` rejects notes over 2,000 characters (`char_length`, so scalars).
    static let notesLimit = 2_000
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

    /// C8.4: set by `init(workout:)`. Steps and intensity carried over from the row while the type
    /// and target stay as they were; any change to those drops them (the simple editor has no steps).
    var keptStructure: String?
    var keptIntensity: String?
    /// The planned fields as loaded, to tell whether `keptStructure` still describes the workout.
    var loadedPlan: CoachWorkoutPlanKey?
    /// C8.3: the B3 steps. When set they define the workout: the target and pace fields are hidden,
    /// and Save writes `workout_structure` plus the text summary.
    var steps: CoachWorkoutSteps?

    init(date: Date) {
        self.date = date
    }

    /// C8.4 edit: the editor opens on the row as it is. C8.2 wrote "summary\n\nnote" into notes, so a
    /// leading summary that matches the fields is not shown as the coach's note.
    init(workout: CoachWorkoutSummary, calendar: Calendar) {
        self.init(date: CoachWorkoutDraft.date(workout.scheduledDate, calendar: calendar) ?? calendar.startOfDay(for: .now))
        kind = CoachWorkoutKind(dbType: workout.type) ?? .easy
        if workout.plannedDistance > 0 {
            target = .distance
            distanceText = CoachWorkoutFormat.distance(workout.plannedDistance)
        } else if let minutes = workout.plannedDurationMinutes, minutes > 0 {
            target = .time
            minutesText = String(minutes)
        }
        let paragraphs = (workout.notes ?? "").components(separatedBy: "\n\n")
        let head = paragraphs.first ?? ""
        if let pace = workout.targetPace, pace > 0 {
            usesPace = true
            let range = CoachWorkoutDraft.paceRange(in: head)
            let rounded = CoachWorkoutDraft.nearestOption(pace)
            paceFrom = range?.from ?? rounded
            paceTo = range?.to ?? rounded
        }
        if head == summary || (kind == .rest && head == kind.title) {
            note = paragraphs.dropFirst().joined(separator: "\n\n")
        } else {
            note = workout.notes ?? ""
        }
        keptStructure = workout.workoutStructure
        keptIntensity = workout.intensity
        steps = workout.workoutStructure.flatMap(CoachWorkoutSteps.init(wireJSON:))
        if steps != nil, head == summary {
            note = paragraphs.dropFirst().joined(separator: "\n\n")
        }
        loadedPlan = planKey
    }

    /// C8.3: a structure this editor can't read (an AI or older shape). B3 shows its text read-only
    /// with "Rebuild as steps".
    var hasUnreadableStructure: Bool {
        steps == nil && !(keptStructure ?? "").isEmpty && loadedPlan != nil && loadedPlan == planKey
    }

    /// What decides whether the loaded steps still fit: type, target and pace.
    var planKey: CoachWorkoutPlanKey {
        CoachWorkoutPlanKey(kind: kind, target: showsTarget ? target : nil,
                            distance: showsTarget && target == .distance ? distanceKm : nil,
                            minutes: showsTarget && target == .time ? minutes : nil,
                            pace: showsTarget && usesPace ? (paceFrom + paceTo) / 2 : nil)
    }

    static func date(_ iso: String, calendar: Calendar) -> Date? {
        let parser = DateFormatter()
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        return parser.date(from: iso).map { calendar.startOfDay(for: $0) }
    }

    /// "4:50–5:10 /km" in a C8.2 summary.
    static func paceRange(in text: String) -> (from: Int, to: Int)? {
        guard let match = text.firstMatch(of: /(\d{1,2}):(\d{2})–(\d{1,2}):(\d{2}) \/km/),
              let m1 = Int(match.1), let s1 = Int(match.2), let m2 = Int(match.3), let s2 = Int(match.4) else { return nil }
        return (m1 * 60 + s1, m2 * 60 + s2)
    }

    static func nearestOption(_ seconds: Int) -> Int {
        CoachWorkoutFormat.paceOptions.min { abs($0 - seconds) < abs($1 - seconds) } ?? seconds
    }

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
        if let steps, showsTarget {
            if let first = steps.errors.first { result[.steps] = first }
        } else if showsTarget {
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
        } else if result[.steps] == nil, steps != nil, showsTarget,
                  notesText.unicodeScalars.count > Self.notesLimit {
            // Long step lists make a summary the server rejects; say so before Save, not after.
            result[.steps] = CoachStepsCopy.summaryTooLong
        }
        return result
    }

    /// Text summary written first in `notes`, so 1.2.6 and text-parsing paths can read the workout (G4).
    var summary: String {
        guard showsTarget else { return kind.title }
        if let steps, !steps.items.isEmpty { return "\(kind.title) · \(steps.summary)" }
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
        var structure: String?
        if showsTarget, let steps {
            // The table keeps one distance and one duration: the step estimate, or the set distance
            // alone when a time step has no pace (the server allows 0–200 km and no duration).
            let estimate = steps.estimate()
            distance = (estimate.km ?? estimate.knownKm).rounded(toPlaces: 2)
            duration = estimate.minutes
            structure = steps.wireJSON
        } else if showsTarget {
            switch target {
            case .distance: distance = (distanceKm ?? 0).rounded(toPlaces: 2)
            case .time: duration = minutes
            }
            if usesPace { pace = (paceFrom + paceTo) / 2 }
        }
        return CoachCreateWorkoutParams(
            p_athlete: athleteID, p_id: workoutID, p_date: CoachReadDay.iso(date, calendar: calendar),
            p_type: kind.dbType, p_distance: distance, p_duration: duration, p_pace: pace,
            p_notes: notesText, p_workout_structure: structure, p_intensity: nil
        )
    }
}

nonisolated extension CoachWorkoutDraft {
    /// C8.4: `coach_update_workout` for the loaded row, with the same field rules as create.
    func updateParams(workoutID: UUID, revision: Int, calendar: Calendar) -> CoachUpdateWorkoutParams {
        let create = params(athleteID: workoutID, workoutID: workoutID, calendar: calendar)
        let keeps = loadedPlan != nil && loadedPlan == planKey
        return CoachUpdateWorkoutParams(
            p_id: workoutID, p_revision: revision, p_type: create.p_type, p_distance: create.p_distance,
            p_duration: create.p_duration, p_pace: create.p_pace, p_notes: create.p_notes,
            p_workout_structure: create.p_workout_structure ?? (keeps ? keptStructure : nil),
            p_intensity: keeps ? keptIntensity : nil
        )
    }
}

nonisolated struct CoachWorkoutPlanKey: Equatable, Codable, Sendable {
    let kind: CoachWorkoutKind
    let target: CoachWorkoutTarget?
    let distance: Double?
    let minutes: Int?
    let pace: Int?
}

nonisolated enum CoachWorkoutField: String, Hashable, Sendable {
    case date, target, pace, note, steps, name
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
    /// C8.3: the steps as JSON text, sent as a JSON object. Nil for a simple workout (JSON null).
    let p_workout_structure: String?
    let p_intensity: String?

    enum CodingKeys: String, CodingKey {
        case p_athlete, p_id, p_date, p_type, p_distance, p_duration, p_pace, p_notes, p_workout_structure, p_intensity
    }

    init(p_athlete: UUID, p_id: UUID, p_date: String, p_type: String, p_distance: Double, p_duration: Int?,
         p_pace: Int?, p_notes: String, p_workout_structure: String?, p_intensity: String?) {
        self.p_athlete = p_athlete
        self.p_id = p_id
        self.p_date = p_date
        self.p_type = p_type
        self.p_distance = p_distance
        self.p_duration = p_duration
        self.p_pace = p_pace
        self.p_notes = p_notes
        self.p_workout_structure = p_workout_structure
        self.p_intensity = p_intensity
    }

    /// The outbox stores these with `encode(to:)`, which writes steps as a JSON object; a queue saved
    /// before C8.3 has null there. Both read back, so a queued workout is never dropped.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        p_athlete = try c.decode(UUID.self, forKey: .p_athlete)
        p_id = try c.decode(UUID.self, forKey: .p_id)
        p_date = try c.decode(String.self, forKey: .p_date)
        p_type = try c.decode(String.self, forKey: .p_type)
        p_distance = try c.decode(Double.self, forKey: .p_distance)
        p_duration = try c.decodeIfPresent(Int.self, forKey: .p_duration)
        p_pace = try c.decodeIfPresent(Int.self, forKey: .p_pace)
        p_notes = try c.decode(String.self, forKey: .p_notes)
        if let text = try? c.decodeIfPresent(String.self, forKey: .p_workout_structure) {
            p_workout_structure = text
        } else if let json = try? c.decodeIfPresent(AnyJSON.self, forKey: .p_workout_structure), json != .null {
            p_workout_structure = String(decoding: try JSONEncoder().encode(json), as: UTF8.self)
        } else {
            p_workout_structure = nil
        }
        p_intensity = try c.decodeIfPresent(String.self, forKey: .p_intensity)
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
        // A simple workout sends JSON null, never a string; steps go as a JSON object.
        if let raw = p_workout_structure?.data(using: .utf8),
           let json = try? JSONDecoder().decode(AnyJSON.self, from: raw), json != .null {
            try c.encode(json, forKey: .p_workout_structure)
        } else {
            try c.encodeNil(forKey: .p_workout_structure)
        }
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
    /// C8.4 `edit_conflict`: the row changed since the coach loaded it (B11).
    case editConflict
    /// C8.4: `workout_not_editable` on an existing workout: the athlete ran it meanwhile (AC6),
    /// or its day has passed. The editor maps `.pastDay` to this for edit, move and delete.
    case alreadyRan
    /// `workout_not_found`: deleted, or its plan was replaced.
    case notFound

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
        case "edit_conflict": return .editConflict
        case "workout_not_found": return .notFound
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
        case .rejected, .unavailable, .notFound: CoachWorkoutCopy.couldNotSave
        case .editConflict: CoachWorkoutCopy.changedElsewhere
        case .alreadyRan: CoachWorkoutCopy.alreadyRan(athlete: athlete)
        }
    }

    /// C8.4: a write on an existing row. A past-or-completed refusal means the athlete ran it
    /// (the coach only gets these actions on today-or-later rows), unless the new date itself is past.
    func forExistingWorkout(newDateIsPast: Bool = false) -> CoachWorkoutError {
        self == .pastDay && !newDateIsPast ? .alreadyRan : self
    }
}

nonisolated protocol CoachWorkoutServing: Sendable {
    /// Returns the row's coach revision (1). A retry with the same `p_id` returns it again, never a second row.
    func create(_ params: CoachCreateWorkoutParams) async throws -> Int
    /// C8.4. Each returns the row's new `coach_revision`.
    func update(_ params: CoachUpdateWorkoutParams) async throws -> Int
    func move(_ params: CoachMoveWorkoutParams) async throws -> Int
    func delete(_ params: CoachDeleteWorkoutParams) async throws -> Int
}

nonisolated struct SupabaseCoachWorkoutService: CoachWorkoutServing {
    func create(_ params: CoachCreateWorkoutParams) async throws -> Int {
        try await SupabaseManager.client
            .rpc(CoachWorkoutRPC.create, params: params)
            .execute()
            .value
    }

    func update(_ params: CoachUpdateWorkoutParams) async throws -> Int {
        try await SupabaseManager.client.rpc(CoachWorkoutRPC.update, params: params).execute().value
    }

    func move(_ params: CoachMoveWorkoutParams) async throws -> Int {
        try await SupabaseManager.client.rpc(CoachWorkoutRPC.move, params: params).execute().value
    }

    func delete(_ params: CoachDeleteWorkoutParams) async throws -> Int {
        try await SupabaseManager.client.rpc(CoachWorkoutRPC.delete, params: params).execute().value
    }
}

/// `coach_update_workout`: every planned field is sent, nulls included (the RPC replaces them all).
nonisolated struct CoachUpdateWorkoutParams: Encodable, Equatable, Sendable {
    let p_id: UUID
    let p_revision: Int
    let p_type: String
    let p_distance: Double
    let p_duration: Int?
    let p_pace: Int?
    let p_notes: String?
    /// Raw JSON text of the steps to keep, or nil for none. Sent as a JSON object, never a string.
    let p_workout_structure: String?
    let p_intensity: String?

    enum CodingKeys: String, CodingKey {
        case p_id, p_revision, p_type, p_distance, p_duration, p_pace, p_notes, p_workout_structure, p_intensity
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id)
        try c.encode(p_revision, forKey: .p_revision)
        try c.encode(p_type, forKey: .p_type)
        try c.encode(p_distance, forKey: .p_distance)
        try c.encode(p_duration, forKey: .p_duration)
        try c.encode(p_pace, forKey: .p_pace)
        try c.encode(p_notes, forKey: .p_notes)
        if let raw = p_workout_structure?.data(using: .utf8),
           let json = try? JSONDecoder().decode(AnyJSON.self, from: raw), json != .null {
            try c.encode(json, forKey: .p_workout_structure)
        } else {
            try c.encodeNil(forKey: .p_workout_structure)
        }
        try c.encode(p_intensity, forKey: .p_intensity)
    }

    /// The same fields with another revision: "Keep mine" re-saves against the latest one (B11).
    func with(revision: Int) -> CoachUpdateWorkoutParams {
        CoachUpdateWorkoutParams(p_id: p_id, p_revision: revision, p_type: p_type, p_distance: p_distance,
                                 p_duration: p_duration, p_pace: p_pace, p_notes: p_notes,
                                 p_workout_structure: p_workout_structure, p_intensity: p_intensity)
    }

    /// Another row's planned fields on this row: Replace and Swap copy a workout onto the other day.
    static func copying(_ workout: CoachWorkoutSummary, onto target: CoachWorkoutSummary) -> CoachUpdateWorkoutParams? {
        guard let revision = target.coachRevision else { return nil }
        return CoachUpdateWorkoutParams(
            p_id: target.id, p_revision: revision, p_type: workout.type, p_distance: workout.plannedDistance,
            p_duration: workout.plannedDurationMinutes, p_pace: workout.targetPace, p_notes: workout.notes,
            p_workout_structure: workout.workoutStructure, p_intensity: workout.intensity
        )
    }
}

nonisolated struct CoachMoveWorkoutParams: Encodable, Equatable, Sendable {
    let p_id: UUID
    /// `yyyy-MM-dd`.
    let p_new_date: String
    let p_revision: Int
}

nonisolated struct CoachDeleteWorkoutParams: Encodable, Equatable, Sendable {
    let p_id: UUID
    let p_revision: Int
}

/// In-memory stand-in for tests and previews. Behaves like the RPC's retry rule.
nonisolated final class MockCoachWorkoutService: CoachWorkoutServing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var created: [UUID: CoachCreateWorkoutParams] = [:]
    private(set) var updates: [CoachUpdateWorkoutParams] = []
    private(set) var moves: [CoachMoveWorkoutParams] = []
    private(set) var deletes: [CoachDeleteWorkoutParams] = []
    private(set) var calls = 0
    var failure: Error?
    /// Failures for the next C8.4 calls, in order. Empty: they succeed.
    var writeFailures: [Error?] = []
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

    func update(_ params: CoachUpdateWorkoutParams) async throws -> Int {
        try lock.withLock {
            calls += 1
            if let error = nextWriteFailure() { throw error }
            updates.append(params)
            return params.p_revision + 1
        }
    }

    func move(_ params: CoachMoveWorkoutParams) async throws -> Int {
        try lock.withLock {
            calls += 1
            if let error = nextWriteFailure() { throw error }
            moves.append(params)
            return params.p_revision + 1
        }
    }

    func delete(_ params: CoachDeleteWorkoutParams) async throws -> Int {
        try lock.withLock {
            calls += 1
            if let error = nextWriteFailure() { throw error }
            deletes.append(params)
            return params.p_revision + 1
        }
    }

    private func nextWriteFailure() -> Error? {
        if let failure { return failure }
        return writeFailures.isEmpty ? nil : writeFailures.removeFirst()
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
