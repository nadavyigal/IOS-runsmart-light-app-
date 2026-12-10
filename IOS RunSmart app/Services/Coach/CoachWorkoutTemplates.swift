import Foundation
import Observation
import Supabase

// C8.10: coach workout templates (UX spec §B.7, §B.8 B8 row). Migration M8,
// supabase/migrations/20261209130000_coach_workout_templates.sql: the coach reads
// `coach_workout_templates` (RLS: own rows only) and writes through `coach_save_template` /
// `coach_delete_template`. A template is a copy: editing or deleting it never changes a workout
// already added to an athlete's plan.

nonisolated enum CoachTemplateRPC {
    static let table = "coach_workout_templates"
    static let save = "coach_save_template"
    static let delete = "coach_delete_template"
}

nonisolated enum CoachTemplateFeatures {
    /// The B8 "Assign" swipe action opens B9, which is C8.11. Hidden until then.
    static let assignEnabled = false
}

/// Exact strings from UX spec §B.7 and §B.8 (B8 row).
nonisolated enum CoachTemplateCopy {
    static let title = "Templates"
    static let search = "Search templates"
    static let emptyTitle = "No templates yet"
    static let emptyBody = "Save any workout as a template from its ⋯ menu."
    static let loadFailed = "Couldn't load templates. Try again"
    static let tryAgain = "Try again"
    static let offline = "Templates can be edited when you're online"
    static let editFooter = "Changes apply to workouts you add from now on. Workouts already given to athletes don't change."
    static let saveAsTemplate = "Save as template"
    static let editTemplate = "Edit template"
    static let name = "Name"
    static let nameRange = "Enter a name of up to 80 characters"
    static let savedAsTemplate = "Saved as template"
    static let couldNotSave = "Couldn't save the template. Try again"
    static let needsConnection = "Saving a template needs a connection."
    static let limitReached = "You have 500 templates. Delete one to save another."
    static let assign = "Assign"
    static let delete = "Delete"
    static let cancel = "Cancel"
    static let more = "More"

    static func noResults(_ query: String) -> String {
        BidiText.fill("No templates match '{Query}'.", ["Query": query])
    }

    static func deleteTitle(_ name: String) -> String {
        BidiText.fill("Delete '{Name}'? Workouts you already added stay as they are.", ["Name": name])
    }
}

/// One row of `coach_workout_templates`. The planned fields match `workouts`, so a template turns
/// into the same editor draft as a workout does.
nonisolated struct CoachWorkoutTemplate: Codable, Equatable, Identifiable, Sendable {
    static let nameLimit = 80

    let id: UUID
    var name: String
    var type: String
    var distance: Double
    var duration: Int?
    var pace: Int?
    var notes: String?
    /// Raw JSON text of `workout_structure`, or nil.
    var workoutStructure: String?
    var intensity: String?
    var updatedAt: String?

    enum CodingKeys: String, CodingKey {
        case id, name, type, distance, duration, pace, notes, intensity
        case workoutStructure = "workout_structure"
        case updatedAt = "updated_at"
    }

    init(id: UUID, name: String, type: String, distance: Double, duration: Int? = nil, pace: Int? = nil,
         notes: String? = nil, workoutStructure: String? = nil, intensity: String? = nil, updatedAt: String? = nil) {
        self.id = id
        self.name = name
        self.type = type
        self.distance = distance
        self.duration = duration
        self.pace = pace
        self.notes = notes
        self.workoutStructure = workoutStructure
        self.intensity = intensity
        self.updatedAt = updatedAt
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        name = try c.decode(String.self, forKey: .name)
        type = try c.decode(String.self, forKey: .type)
        distance = try c.decode(Double.self, forKey: .distance)
        duration = try c.decodeIfPresent(Int.self, forKey: .duration)
        pace = try c.decodeIfPresent(Int.self, forKey: .pace)
        notes = try c.decodeIfPresent(String.self, forKey: .notes)
        // The server sends a JSON object; the cache stores it as text. Both read back.
        if let text = try? c.decodeIfPresent(String.self, forKey: .workoutStructure) {
            workoutStructure = text
        } else if let json = try? c.decodeIfPresent(AnyJSON.self, forKey: .workoutStructure), json != .null {
            workoutStructure = String(decoding: try JSONEncoder().encode(json), as: UTF8.self)
        } else {
            workoutStructure = nil
        }
        intensity = try c.decodeIfPresent(String.self, forKey: .intensity)
        updatedAt = try c.decodeIfPresent(String.self, forKey: .updatedAt)
    }

    /// The template as a workout row, so `CoachWorkoutDraft(workout:)` reads it like any workout.
    func asWorkout(on date: Date, calendar: Calendar) -> CoachWorkoutSummary {
        CoachWorkoutSummary(
            id: id, athleteID: id, planID: id, scheduledDate: CoachReadDay.iso(date, calendar: calendar),
            type: type, plannedDistance: distance, plannedDurationMinutes: duration, targetPace: pace,
            notes: notes, source: "coach", locked: true, coachRevision: 0,
            workoutStructure: workoutStructure, intensity: intensity
        )
    }

    /// The row's second line: "6 × 800 m · about 52 min", "5 km · 5:00–5:30 /km", "Rest day".
    var summary: String {
        let draft = CoachWorkoutDraft(workout: asWorkout(on: .now, calendar: .current), calendar: .current)
        guard draft.showsTarget else { return draft.kind.title }
        var parts: [String] = []
        if let steps = draft.steps, !steps.items.isEmpty {
            parts.append(steps.summary)
        } else {
            switch draft.target {
            case .distance: parts.append("\(CoachWorkoutFormat.distance(distance)) km")
            case .time: parts.append("\(duration ?? 0) min")
            }
            if draft.usesPace {
                parts.append(draft.paceFrom == draft.paceTo
                    ? "\(CoachWorkoutFormat.pace(draft.paceFrom)) /km"
                    : "\(CoachWorkoutFormat.pace(draft.paceFrom))–\(CoachWorkoutFormat.pace(draft.paceTo)) /km")
            }
        }
        if let duration, duration > 0, draft.steps != nil || draft.target == .distance {
            parts.append("about \(duration) min")
        }
        return parts.joined(separator: " · ")
    }

    /// Search over the name and the summary, ignoring case and accents.
    func matches(_ query: String) -> Bool {
        let q = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !q.isEmpty else { return true }
        return name.localizedStandardContains(q) || summary.localizedStandardContains(q)
    }
}

/// `coach_save_template`. Every key is sent (nulls included) so PostgREST picks the 9-argument function.
nonisolated struct CoachTemplateSaveParams: Encodable, Equatable, Sendable {
    let p_id: UUID
    let p_name: String
    let p_type: String
    let p_distance: Double
    let p_duration: Int?
    let p_pace: Int?
    let p_notes: String?
    /// Raw JSON text of the steps, sent as a JSON object. Nil for none.
    let p_workout_structure: String?
    let p_intensity: String?

    enum CodingKeys: String, CodingKey {
        case p_id, p_name, p_type, p_distance, p_duration, p_pace, p_notes, p_workout_structure, p_intensity
    }

    /// The editor's draft under a name. The same field rules as a workout save (`updateParams`),
    /// so steps kept from a loaded row stay while the plain fields are unchanged.
    init(id: UUID, name: String, draft: CoachWorkoutDraft, calendar: Calendar) {
        let fields = draft.updateParams(workoutID: id, revision: 0, calendar: calendar)
        p_id = id
        p_name = CoachTemplateSaveParams.trimmedName(name)
        p_type = fields.p_type
        p_distance = fields.p_distance
        p_duration = fields.p_duration
        p_pace = fields.p_pace
        p_notes = fields.p_notes
        p_workout_structure = fields.p_workout_structure
        p_intensity = fields.p_intensity
    }

    static func trimmedName(_ name: String) -> String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 1 to 80 characters after trimming (`char_length`, so Unicode scalars).
    static func isValidName(_ name: String) -> Bool {
        (1...CoachWorkoutTemplate.nameLimit).contains(trimmedName(name).unicodeScalars.count)
    }

    /// The default name is the draft's summary, cut to fit.
    static func defaultName(for draft: CoachWorkoutDraft) -> String {
        let summary = draft.summary
        guard summary.unicodeScalars.count > CoachWorkoutTemplate.nameLimit else { return summary }
        var scalars = String.UnicodeScalarView()
        for scalar in summary.unicodeScalars.prefix(CoachWorkoutTemplate.nameLimit - 1) { scalars.append(scalar) }
        return String(scalars).trimmingCharacters(in: .whitespaces) + "…"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_id, forKey: .p_id)
        try c.encode(p_name, forKey: .p_name)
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
}

nonisolated enum CoachTemplateError: Error, Equatable, Sendable {
    /// Network trouble. Nothing is queued: template writes need a connection.
    case offline
    case limitReached
    /// `template_not_found`: deleted on another phone.
    case notFound
    /// Bad input, the kill switch, a missing RPC, or any other refusal.
    case rejected

    static func map(_ error: Error) -> CoachTemplateError {
        if let known = error as? CoachTemplateError { return known }
        guard let postgrest = error as? PostgrestError else { return .offline }
        switch postgrest.message {
        case "template_limit": return .limitReached
        case "template_not_found": return .notFound
        default: return .rejected
        }
    }

    var message: String {
        switch self {
        case .offline: CoachTemplateCopy.needsConnection
        case .limitReached: CoachTemplateCopy.limitReached
        case .notFound, .rejected: CoachTemplateCopy.couldNotSave
        }
    }
}

nonisolated protocol CoachTemplateServing: Sendable {
    /// The signed-in coach's templates, newest first. RLS returns no one else's rows.
    func list() async throws -> [CoachWorkoutTemplate]
    func save(_ params: CoachTemplateSaveParams) async throws -> CoachWorkoutTemplate
    /// True when a row was deleted; false when it was already gone.
    func delete(id: UUID) async throws -> Bool
}

nonisolated struct SupabaseCoachTemplateService: CoachTemplateServing {
    private struct DeleteParams: Encodable { let p_id: UUID }

    func list() async throws -> [CoachWorkoutTemplate] {
        try await SupabaseManager.client
            .from(CoachTemplateRPC.table)
            .select("id,name,type,distance,duration,pace,notes,workout_structure,intensity,updated_at")
            .order("updated_at", ascending: false)
            .limit(500)
            .execute()
            .value
    }

    func save(_ params: CoachTemplateSaveParams) async throws -> CoachWorkoutTemplate {
        try await SupabaseManager.client.rpc(CoachTemplateRPC.save, params: params).execute().value
    }

    func delete(id: UUID) async throws -> Bool {
        try await SupabaseManager.client.rpc(CoachTemplateRPC.delete, params: DeleteParams(p_id: id)).execute().value
    }
}

/// In-memory stand-in for tests, previews and screenshots.
nonisolated final class MockCoachTemplateService: CoachTemplateServing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var templates: [CoachWorkoutTemplate]
    private(set) var saves: [CoachTemplateSaveParams] = []
    private(set) var deletes: [UUID] = []
    var failure: Error?

    init(templates: [CoachWorkoutTemplate] = [], failure: Error? = nil) {
        self.templates = templates
        self.failure = failure
    }

    func list() async throws -> [CoachWorkoutTemplate] {
        try lock.withLock {
            if let failure { throw failure }
            return templates
        }
    }

    func save(_ params: CoachTemplateSaveParams) async throws -> CoachWorkoutTemplate {
        try lock.withLock {
            if let failure { throw failure }
            saves.append(params)
            let saved = CoachWorkoutTemplate(
                id: params.p_id, name: params.p_name, type: params.p_type, distance: params.p_distance,
                duration: params.p_duration, pace: params.p_pace, notes: params.p_notes,
                workoutStructure: params.p_workout_structure, intensity: params.p_intensity)
            templates.removeAll { $0.id == params.p_id }
            templates.insert(saved, at: 0)
            return saved
        }
    }

    func delete(id: UUID) async throws -> Bool {
        try lock.withLock {
            if let failure { throw failure }
            deletes.append(id)
            let had = templates.contains { $0.id == id }
            templates.removeAll { $0.id == id }
            return had
        }
    }
}

/// The last list this coach loaded, for offline reads (§B.8: cached, read-only). One key per coach,
/// so another account on the phone never sees these.
nonisolated struct CoachTemplateCache: @unchecked Sendable {
    let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func key(_ coachID: UUID) -> String { "coachTemplates.cache.v1.\(coachID.uuidString)" }

    func load(coachID: UUID) -> [CoachWorkoutTemplate]? {
        guard let data = defaults.data(forKey: key(coachID)) else { return nil }
        return try? JSONDecoder().decode([CoachWorkoutTemplate].self, from: data)
    }

    func store(_ templates: [CoachWorkoutTemplate], coachID: UUID) {
        guard let data = try? JSONEncoder().encode(templates) else { return }
        defaults.set(data, forKey: key(coachID))
    }
}

/// B8: the list, its search, delete and the offline read-only state.
@MainActor
@Observable
final class CoachTemplatesModel {
    enum Phase: Equatable {
        case loading
        case loaded
        /// No list to show: nothing cached and the read failed.
        case failed
    }

    private(set) var templates: [CoachWorkoutTemplate] = []
    private(set) var phase: Phase = .loading
    var query = ""
    /// Set by the screen from the network path. Offline: cached and read-only.
    var isOnline = true
    /// A refused delete, shown above the list.
    private(set) var message: String?

    @ObservationIgnored let service: any CoachTemplateServing
    @ObservationIgnored private let cache: CoachTemplateCache
    @ObservationIgnored private let coachID: @MainActor () -> UUID?

    init(service: any CoachTemplateServing = SupabaseCoachTemplateService(),
         cache: CoachTemplateCache = CoachTemplateCache(),
         coachID: @escaping @MainActor () -> UUID? = CoachFeedbackSession.currentCoachID) {
        self.service = service
        self.cache = cache
        self.coachID = coachID
        if let id = coachID(), let cached = cache.load(coachID: id) {
            templates = cached
            phase = .loaded
        }
    }

    nonisolated deinit {}

    var isReadOnly: Bool { !isOnline }

    var filtered: [CoachWorkoutTemplate] { templates.filter { $0.matches(query) } }

    var trimmedQuery: String { query.trimmingCharacters(in: .whitespacesAndNewlines) }

    var showsEmpty: Bool { phase == .loaded && templates.isEmpty }

    var showsNoResults: Bool { phase == .loaded && !templates.isEmpty && filtered.isEmpty && !trimmedQuery.isEmpty }

    func load() async {
        if templates.isEmpty, phase != .loaded { phase = .loading }
        do {
            let fresh = try await service.list()
            templates = fresh
            phase = .loaded
            if let id = coachID() { cache.store(fresh, coachID: id) }
        } catch {
            if error is CancellationError { return }
            // A cached list stays on screen; with nothing cached the error state shows.
            if phase != .loaded { phase = .failed }
        }
    }

    /// Delete after the confirm. Removed from the list at once; put back if the server refuses.
    func delete(_ template: CoachWorkoutTemplate) async {
        guard isOnline else { return }
        message = nil
        let before = templates
        templates.removeAll { $0.id == template.id }
        do {
            _ = try await service.delete(id: template.id)
            storeCache()
        } catch {
            templates = before
            message = CoachTemplateError.map(error) == .offline ? CoachTemplateCopy.needsConnection : CoachTemplateCopy.couldNotSave
        }
    }

    /// The editor saved a template: show it at the top.
    func saved(_ template: CoachWorkoutTemplate) {
        templates.removeAll { $0.id == template.id }
        templates.insert(template, at: 0)
        phase = .loaded
        storeCache()
    }

    private func storeCache() {
        if let id = coachID() { cache.store(templates, coachID: id) }
    }
}
