import Foundation
import Observation
import Supabase

// C8.11: assign one workout to several athletes (UX spec §B.7 B9/B10, §B.8 B9/B10 row, G9).
// Server: `coach_assign_workout` in M8 (supabase/migrations/20261209130000_coach_workout_templates.sql).
// The call is all-or-nothing: an `edit_conflict` on any one athlete aborts it and nothing changes.
// Athletes the server finds ineligible come back as skips, not failures.
//
// Eligibility on screen is an estimate from reads the coach already has (roster, v2 status, the
// day's workouts and runs), in the same order the server checks. The server re-checks at write
// time and its skips are what the result shows.

nonisolated enum CoachAssignRPC {
    static let assign = "coach_assign_workout"
}

/// Exact strings from UX spec §B.7 and §B.8 (B9/B10 row). Strings that name the app are main actor
/// because `RunSmartBrand.appName` is.
nonisolated enum CoachAssignCopy {
    static let title = "Add to several athletes"
    static let menuItem = "Workout for several athletes"
    static let stepWorkout = "Workout"
    static let stepDate = "Date"
    static let stepAthletes = "Athletes"
    static let stepReview = "Review"
    static let newWorkout = "New workout"
    static let newWorkoutDetail = "Build it here. It isn't saved as a template."
    static let useWorkout = "Use this workout"
    static let templates = "Templates"
    static let noTemplates = "No templates yet. Build a new workout instead."
    static let templatesFailed = "Couldn't load templates. You can still build a new workout."
    static let selectAll = "Select all"
    static let clearAll = "Clear"
    static let next = "Next"
    static let back = "Back"
    static let cancel = "Cancel"
    static let done = "Done"
    static let tryAgain = "Try again"
    static let rosterFailed = "Couldn't load your athletes. Try again"
    static let dayFailed = "Couldn't check that day. Try again"
    static let noAthletes = "No athletes yet. Invite athletes from Profile > Coaching."
    static let offline = "Adding to several athletes needs a connection."
    static let failed = "Couldn't add the workout. Nothing changed for anyone. Try again."
    static let templateGone = "This template was deleted. Pick another workout."
    static let checking = "Checking each athlete's day"
    static let freeDay = "Nothing planned that day"
    static let restDay = "Rest"
    static let selectedLabel = "Selected"
    static let tooMany = "You can add for up to 50 athletes at a time."
    static let estimateNote = "Checked again when you add. The result shows anyone who couldn't get it."

    static func step(_ number: Int, of total: Int) -> String { "Step \(number) of \(total)" }

    static func addFor(_ count: Int) -> String { "Add for \(count)" }

    static func adding(_ count: Int) -> String { "Adding for \(count)…" }

    static func replaces(_ workout: String) -> String {
        BidiText.fill("Replaces: {Workout}", ["Workout": workout])
    }

    static func cantAdd(_ reason: String) -> String { "Can't add: \(reason)" }

    static func noOneEligible(date: String) -> String {
        BidiText.fill("No one can get this workout on {Date}.", ["Date": date])
    }

    static func reviewTitle(name: String, date: String, count: Int) -> String {
        BidiText.fill("Add '{Name}' on {Date} for {Count}.",
                      ["Name": name, "Date": date, "Count": athletes(count)])
    }

    static let replacesAll = "It replaces their planned workout that day."

    static func replacesSome(_ count: Int, of total: Int) -> String {
        "It replaces the planned workout for \(count) of the \(total)."
    }

    static func cantGetIt(_ count: Int) -> String {
        count == 1 ? "1 can't get it:" : "\(count) can't get it:"
    }

    static func nameWithReason(name: String, reason: String) -> String {
        BidiText.fill("{Name} ({Reason})", ["Name": name, "Reason": reason])
    }

    /// G9: one pace range for several athletes.
    static func paceWarning(_ pace: String) -> String {
        BidiText.fill("One pace range for everyone. Beginners may find {Pace} too fast.", ["Pace": pace])
    }

    static let paceHint = "Effort words like easy or comfortably hard fit every level."

    static func resultTitle(added: Int, skipped: Int) -> String {
        "Added for \(added). Skipped \(skipped)."
    }

    static let skippedHeader = "Skipped"

    static func athletes(_ count: Int) -> String { count == 1 ? "1 athlete" : "\(count) athletes" }
}

/// Why the server (or the on-screen estimate) leaves an athlete out. Raw values are the RPC's.
nonisolated enum CoachAssignSkipReason: String, CaseIterable, Codable, Equatable, Sendable {
    case linkInactive = "link_inactive"
    case v2Unavailable = "v2_unavailable"
    case noPlan = "no_plan"
    case pastDay = "past_day"
    case tooFar = "too_far"
    case hasCoachWorkout = "has_coach_workout"
    case alreadyRan = "already_ran"
    case dateTaken = "date_taken"
    /// A reason this build doesn't know (a newer server). Shown generically.
    case other

    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = CoachAssignSkipReason(rawValue: raw) ?? .other
    }

    /// Lowercase, so it reads after "Can't add: " and inside "Noa (no plan yet)".
    @MainActor
    var phrase: String {
        switch self {
        case .linkInactive: "no longer linked to you"
        case .v2Unavailable: BidiText.fill("needs the latest {App}", ["App": RunSmartBrand.appName])
        case .noPlan: "no plan yet"
        case .pastDay: "that day has already passed where they are"
        case .tooFar: "that day is too far ahead"
        case .hasCoachWorkout: "already has your workout that day"
        case .alreadyRan: "already ran that day"
        case .dateTaken: "has more than one workout that day"
        case .other: "couldn't get it"
        }
    }

    /// Sentence case for the result list.
    @MainActor
    var sentence: String {
        let text = phrase
        return text.prefix(1).uppercased() + text.dropFirst()
    }
}

/// One athlete as the Assign flow sees them. Built on the main actor from the roster reads.
nonisolated struct CoachAssignAthlete: Equatable, Identifiable, Sendable {
    let id: UUID
    let name: String
    let hasPlan: Bool
    /// `coach_v2_roster_status`. Nil is unknown (not "old app"), like the roster.
    let isV2: Bool?
    let clubID: UUID?
}

/// What an athlete would get on the chosen day, before submit (AC1).
nonisolated enum CoachAssignEligibility: Equatable, Sendable {
    /// Nothing planned that day: the workout is added.
    case adds
    /// The day's single planned workout is replaced. "Rest" for a rest day (§C8.11 assumption).
    case replaces(String)
    case blocked(CoachAssignSkipReason)

    var isEligible: Bool {
        if case .blocked = self { return false }
        return true
    }

    var reason: CoachAssignSkipReason? {
        if case .blocked(let reason) = self { return reason }
        return nil
    }

    var replacesWorkout: Bool {
        if case .replaces = self { return true }
        return false
    }

    @MainActor
    var label: String {
        switch self {
        case .adds: CoachAssignCopy.freeDay
        case .replaces(let workout): CoachAssignCopy.replaces(workout)
        case .blocked(let reason): CoachAssignCopy.cantAdd(reason.phrase)
        }
    }
}

nonisolated enum CoachAssignRules {
    /// `coach_assign_workout` refuses more than 50 ids (`invalid_assign`).
    static let maxAthletes = 50
    /// The date picker's reach, the same as the workout editor (today through today + 27).
    static let maxDaysAhead = CoachWorkoutDraft.maxDaysAhead

    /// The estimate, in the server's order: link and v2, plan, then the day.
    /// - Parameters:
    ///   - workouts: the athlete's workouts on the chosen day.
    ///   - ranThatDay: a run on the chosen day.
    static func eligibility(for athlete: CoachAssignAthlete, workouts: [CoachWorkoutSummary],
                            ranThatDay: Bool) -> CoachAssignEligibility {
        if athlete.isV2 == false { return .blocked(.v2Unavailable) }
        if !athlete.hasPlan { return .blocked(.noPlan) }
        // Server: `source <> 'ai' or locked`. The v1 read has no source; then only `locked` counts.
        if workouts.contains(where: { ($0.source.map { $0 != "ai" } ?? false) || $0.locked }) {
            return .blocked(.hasCoachWorkout)
        }
        if ranThatDay || workouts.contains(where: \.completed) { return .blocked(.alreadyRan) }
        if workouts.count > 1 { return .blocked(.dateTaken) }
        if let only = workouts.first { return .replaces(replacedName(only)) }
        return .adds
    }

    /// "Easy 5 km", "Tempo 40 min", "Rest" (§B.7 examples).
    static func replacedName(_ workout: CoachWorkoutSummary) -> String {
        guard let kind = CoachWorkoutKind(dbType: workout.type) else {
            return workout.type.prefix(1).uppercased() + workout.type.dropFirst()
        }
        if kind == .rest { return CoachAssignCopy.restDay }
        if workout.plannedDistance > 0 {
            return "\(kind.label) \(CoachWorkoutFormat.distance(workout.plannedDistance)) km"
        }
        if let minutes = workout.plannedDurationMinutes, minutes > 0 {
            return "\(kind.label) \(minutes) min"
        }
        return kind.label
    }

    /// G9: the pace text to warn about, or nil when the workout has no pace target.
    static func paceText(for draft: CoachWorkoutDraft) -> String? {
        guard draft.showsTarget else { return nil }
        if let steps = draft.steps {
            let paces = steps.items.flatMap { item -> [CoachStep] in
                switch item {
                case .step(let step): [step]
                case .repeated(let group): group.steps
                }
            }.compactMap(\.pace)
            guard let fastest = paces.map(\.from).min(), let slowest = paces.map(\.to).max() else { return nil }
            return range(fastest, slowest)
        }
        guard draft.usesPace else { return nil }
        return range(draft.paceFrom, draft.paceTo)
    }

    private static func range(_ from: Int, _ to: Int) -> String {
        from == to
            ? "\(CoachWorkoutFormat.pace(from)) /km"
            : "\(CoachWorkoutFormat.pace(from))–\(CoachWorkoutFormat.pace(to)) /km"
    }
}

/// The workout being assigned: a saved template or one built in the flow.
nonisolated enum CoachAssignWorkout: Equatable, Sendable {
    case template(CoachWorkoutTemplate)
    case new(CoachWorkoutDraft)

    var name: String {
        switch self {
        case .template(let template): template.name
        case .new(let draft): draft.summary
        }
    }

    var summary: String {
        switch self {
        case .template(let template): template.summary
        case .new(let draft): draft.summary
        }
    }

    /// The draft the editor would show, for the pace check.
    func draft(calendar: Calendar) -> CoachWorkoutDraft {
        switch self {
        case .template(let template):
            CoachWorkoutDraft(workout: template.asWorkout(on: .now, calendar: calendar), calendar: calendar)
        case .new(let draft): draft
        }
    }

    var hasSteps: Bool {
        switch self {
        case .template(let template): !(template.workoutStructure ?? "").isEmpty
        case .new(let draft): draft.showsTarget && draft.steps != nil
        }
    }
}

/// `coach_assign_workout`. Every key is sent (nulls included) so PostgREST picks the 10-argument function.
/// A template sends only its id: the server reads the fields from the coach's own row.
nonisolated struct CoachAssignParams: Encodable, Equatable, Sendable {
    let p_athlete_ids: [UUID]
    let p_date: String
    let p_template_id: UUID?
    let p_type: String?
    let p_distance: Double?
    let p_duration: Int?
    let p_pace: Int?
    let p_notes: String?
    /// Raw JSON text of the steps, sent as a JSON object.
    let p_workout_structure: String?
    let p_intensity: String?

    enum CodingKeys: String, CodingKey {
        case p_athlete_ids, p_date, p_template_id, p_type, p_distance, p_duration, p_pace, p_notes,
             p_workout_structure, p_intensity
    }

    init(athleteIDs: [UUID], date: Date, workout: CoachAssignWorkout, calendar: Calendar) {
        // Sorted, so the same selection sends the same body.
        p_athlete_ids = athleteIDs.sorted { $0.uuidString < $1.uuidString }
        p_date = CoachReadDay.iso(date, calendar: calendar)
        switch workout {
        case .template(let template):
            p_template_id = template.id
            p_type = nil
            p_distance = nil
            p_duration = nil
            p_pace = nil
            p_notes = nil
            p_workout_structure = nil
            p_intensity = nil
        case .new(let draft):
            // The same field rules as a single add (C8.2/C8.3), so the athlete sees the same workout.
            let fields = draft.params(athleteID: UUID(), workoutID: UUID(), calendar: calendar)
            p_template_id = nil
            p_type = fields.p_type
            p_distance = fields.p_distance
            p_duration = fields.p_duration
            p_pace = fields.p_pace
            p_notes = fields.p_notes
            p_workout_structure = fields.p_workout_structure
            p_intensity = fields.p_intensity
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_athlete_ids, forKey: .p_athlete_ids)
        try c.encode(p_date, forKey: .p_date)
        try c.encode(p_template_id, forKey: .p_template_id)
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

/// The RPC's answer: `{"added":[{athlete_id, workout_id, replaced}], "skipped":[{athlete_id, reason}]}`.
nonisolated struct CoachAssignResult: Decodable, Equatable, Sendable {
    struct Added: Decodable, Equatable, Sendable {
        let athleteID: UUID
        let workoutID: UUID
        /// The replaced row's `workouts.type`, or nil for a free day.
        let replaced: String?

        enum CodingKeys: String, CodingKey {
            case athleteID = "athlete_id"
            case workoutID = "workout_id"
            case replaced
        }
    }

    struct Skipped: Decodable, Equatable, Sendable {
        let athleteID: UUID
        let reason: CoachAssignSkipReason

        enum CodingKeys: String, CodingKey {
            case athleteID = "athlete_id"
            case reason
        }
    }

    let added: [Added]
    let skipped: [Skipped]

    init(added: [Added], skipped: [Skipped]) {
        self.added = added
        self.skipped = skipped
    }
}

nonisolated enum CoachAssignError: Error, Equatable, Sendable {
    /// Network trouble. Nothing is queued: an all-or-nothing add needs the server.
    case offline
    /// `edit_conflict`: one athlete's day was being changed. The whole add rolled back.
    case conflict
    /// `template_not_found`: deleted on another phone.
    case templateGone
    /// The kill switch, a bad selection, a link that isn't the coach's, or any other refusal.
    case rejected

    static func map(_ error: Error) -> CoachAssignError {
        if let known = error as? CoachAssignError { return known }
        guard let postgrest = error as? PostgrestError else { return .offline }
        switch postgrest.message {
        case "edit_conflict": return .conflict
        case "template_not_found": return .templateGone
        default: return .rejected
        }
    }

    var message: String {
        switch self {
        case .offline: CoachAssignCopy.offline
        case .templateGone: CoachAssignCopy.templateGone
        case .conflict, .rejected: CoachAssignCopy.failed
        }
    }
}

nonisolated protocol CoachAssignServing: Sendable {
    func assign(_ params: CoachAssignParams) async throws -> CoachAssignResult
}

nonisolated struct SupabaseCoachAssignService: CoachAssignServing {
    func assign(_ params: CoachAssignParams) async throws -> CoachAssignResult {
        try await SupabaseManager.client.rpc(CoachAssignRPC.assign, params: params).execute().value
    }
}

/// In-memory stand-in for tests, previews and screenshots.
nonisolated final class MockCoachAssignService: CoachAssignServing, @unchecked Sendable {
    private let lock = NSLock()
    private(set) var calls: [CoachAssignParams] = []
    var result: CoachAssignResult
    var failure: Error?

    init(result: CoachAssignResult = CoachAssignResult(added: [], skipped: []), failure: Error? = nil) {
        self.result = result
        self.failure = failure
    }

    func assign(_ params: CoachAssignParams) async throws -> CoachAssignResult {
        try lock.withLock {
            calls.append(params)
            if let failure { throw failure }
            return result
        }
    }
}

/// The review step (§B.7 step 4): who gets it, what it replaces, who can't, and the pace warning.
nonisolated struct CoachAssignReview: Equatable, Sendable {
    struct Blocked: Equatable, Sendable {
        let name: String
        let reason: CoachAssignSkipReason
    }

    let count: Int
    let replacesCount: Int
    /// Athletes in the coach's chosen scope (Select all or a club) who can't get it.
    let blocked: [Blocked]
    /// G9: set when more than one athlete gets a workout with a pace target.
    let pace: String?

    var showsPaceWarning: Bool { pace != nil }

    static func make(selected: [CoachAssignAthlete], eligibility: [UUID: CoachAssignEligibility],
                     scope: [CoachAssignAthlete], pace: String?) -> CoachAssignReview {
        let chosen = selected.filter { eligibility[$0.id]?.isEligible == true }
        let chosenIDs = Set(chosen.map(\.id))
        let blocked = scope
            .filter { !chosenIDs.contains($0.id) }
            .compactMap { athlete in eligibility[athlete.id]?.reason.map { Blocked(name: athlete.name, reason: $0) } }
        return CoachAssignReview(
            count: chosen.count,
            replacesCount: chosen.filter { eligibility[$0.id]?.replacesWorkout == true }.count,
            blocked: blocked,
            pace: chosen.count > 1 ? pace : nil
        )
    }

    /// "It replaces their planned workout that day." Nil when no one has a workout to replace.
    var replacesLine: String? {
        guard replacesCount > 0 else { return nil }
        return replacesCount == count ? CoachAssignCopy.replacesAll
            : CoachAssignCopy.replacesSome(replacesCount, of: count)
    }

    /// "2 can't get it: Noa (no plan yet), Avi (already has your workout that day)."
    @MainActor
    var blockedLine: String? {
        guard !blocked.isEmpty else { return nil }
        let names = blocked.map { CoachAssignCopy.nameWithReason(name: $0.name, reason: $0.reason.phrase) }
        return "\(CoachAssignCopy.cantGetIt(blocked.count)) \(names.joined(separator: ", "))."
    }
}

/// B10, after the server answered.
nonisolated struct CoachAssignOutcome: Equatable, Sendable {
    struct Skip: Equatable, Sendable, Identifiable {
        let id: UUID
        let name: String
        let reason: CoachAssignSkipReason
    }

    let added: Int
    let skipped: [Skip]

    var title: String { CoachAssignCopy.resultTitle(added: added, skipped: skipped.count) }

    static func make(_ result: CoachAssignResult, names: [UUID: String]) -> CoachAssignOutcome {
        CoachAssignOutcome(
            added: result.added.count,
            skipped: result.skipped.map {
                Skip(id: $0.athleteID, name: names[$0.athleteID] ?? CoachAthleteNames.serverFallback, reason: $0.reason)
            }
        )
    }
}

/// B9 and B10: the steps, the eligibility estimate, and the one all-or-nothing call.
@MainActor
@Observable
final class CoachAssignModel {
    enum Step: Int, CaseIterable, Comparable {
        case workout, date, athletes, review

        static func < (lhs: Step, rhs: Step) -> Bool { lhs.rawValue < rhs.rawValue }
    }

    enum Load: Equatable {
        case idle, loading, loaded, failed
    }

    /// How the athletes were picked. The review lists who can't get it only for Select all or a club.
    enum Scope: Equatable {
        case manual
        case all
        case club(UUID)
    }

    enum Submit: Equatable {
        case idle
        case submitting
        case done(CoachAssignOutcome)
        case failed(CoachAssignError)
    }

    private(set) var step: Step
    var workout: CoachAssignWorkout?
    var date: Date
    private(set) var templates: [CoachWorkoutTemplate] = []
    private(set) var templatesLoad: Load = .idle
    private(set) var athletes: [CoachAssignAthlete] = []
    private(set) var rosterLoad: Load = .idle
    /// The chosen day's estimate. Empty until `dayLoad` is loaded.
    private(set) var eligibility: [UUID: CoachAssignEligibility] = [:]
    private(set) var dayLoad: Load = .idle
    private(set) var clubs: [CoachClub] = []
    private(set) var selected: Set<UUID> = []
    private(set) var scope: Scope = .manual
    private(set) var submit: Submit = .idle
    /// Set by the screen from the network path.
    var isOnline = true

    let today: Date
    let calendar: Calendar
    /// The flow opened from a template's "Assign": step 1 is already done.
    private(set) var startsWithWorkout: Bool

    @ObservationIgnored private let service: any CoachAssignServing
    @ObservationIgnored private let reads: any CoachReadServing
    @ObservationIgnored private let rosterStatus: @Sendable () async throws -> [UUID: Bool]
    @ObservationIgnored private let clubRepository: (any CoachClubRepository)?
    @ObservationIgnored private let templateService: any CoachTemplateServing
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    @ObservationIgnored private var dayGeneration = 0
    @ObservationIgnored private var loadedDay: String?

    init(template: CoachWorkoutTemplate? = nil, today: Date = .now, calendar: Calendar = .current,
         service: any CoachAssignServing = SupabaseCoachAssignService(),
         reads: any CoachReadServing = CoachReadService(),
         rosterStatus: @escaping @Sendable () async throws -> [UUID: Bool] = {
             try await SupabaseCoachV2GateRepository().rosterStatus()
         },
         clubs: (any CoachClubRepository)? = SupabaseCoachClubRepository(),
         templates: any CoachTemplateServing = SupabaseCoachTemplateService(),
         tracker: (any AnalyticsTracking)? = nil) {
        let start = calendar.startOfDay(for: today)
        self.today = start
        self.calendar = calendar
        self.date = start
        self.workout = template.map(CoachAssignWorkout.template)
        self.startsWithWorkout = template != nil
        self.step = template == nil ? .workout : .date
        self.service = service
        self.reads = reads
        self.rosterStatus = rosterStatus
        self.clubRepository = clubs
        self.templateService = templates
        self.tracker = tracker
    }

    nonisolated deinit {}

    // MARK: Steps

    var stepNumber: Int { step.rawValue + 1 }
    var stepCount: Int { Step.allCases.count }

    var canGoBack: Bool {
        guard case .idle = submit else { return false }
        return step > (startsWithWorkout ? .date : .workout)
    }

    var canGoNext: Bool {
        switch step {
        case .workout: workout != nil
        case .date: dateRange.contains(date)
        case .athletes: dayLoad == .loaded && !eligibleSelection.isEmpty && eligibleSelection.count <= CoachAssignRules.maxAthletes
        case .review: false
        }
    }

    func next() async {
        guard canGoNext, let following = Step(rawValue: step.rawValue + 1) else { return }
        step = following
        if following == .athletes { await loadAthletesAndDay() }
    }

    func back() {
        guard canGoBack, let previous = Step(rawValue: step.rawValue - 1) else { return }
        step = previous
    }

    func choose(_ workout: CoachAssignWorkout) {
        self.workout = workout
    }

    var dateRange: ClosedRange<Date> {
        let end = calendar.date(byAdding: .day, value: CoachAssignRules.maxDaysAhead, to: today) ?? today
        return today...end
    }

    var dayISO: String { CoachReadDay.iso(date, calendar: calendar) }

    var dateText: String {
        date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day().month(.abbreviated))
    }

    // MARK: Loads

    func loadTemplates() async {
        guard templatesLoad != .loaded else { return }
        templatesLoad = .loading
        do {
            templates = try await templateService.list()
            templatesLoad = .loaded
        } catch {
            if error is CancellationError { return }
            templatesLoad = .failed
        }
    }

    /// The roster once, then the chosen day. A changed date re-checks the day only.
    func loadAthletesAndDay() async {
        if rosterLoad != .loaded { await loadRoster() }
        guard rosterLoad == .loaded else { return }
        if loadedDay != dayISO || dayLoad != .loaded { await loadDay() }
    }

    private func loadRoster() async {
        rosterLoad = .loading
        do {
            let roster = try await reads.listAthletes()
            // v2 status and clubs only add detail. A failed read leaves them unknown, as the roster does.
            let status = (try? await rosterStatus()) ?? [:]
            var memberships: [UUID: UUID] = [:]
            if let clubRepository, let found = try? await clubRepository.clubs() {
                clubs = found
                memberships = (try? await clubRepository.memberships(clubIDs: Set(found.map(\.id)))) ?? [:]
            }
            athletes = roster
                .map { CoachAssignAthlete(id: $0.athleteID, name: $0.displayName, hasPlan: $0.hasActivePlan,
                                          isV2: status[$0.athleteID], clubID: memberships[$0.athleteID]) }
                .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            rosterLoad = .loaded
        } catch {
            if error is CancellationError { return }
            rosterLoad = .failed
        }
    }

    private func loadDay() async {
        dayGeneration += 1
        let generation = dayGeneration
        let day = dayISO
        let ids = athletes.map(\.id)
        dayLoad = .loading
        eligibility = [:]
        do {
            async let workoutRead = reads.workouts(from: date, to: date, athleteIDs: ids, calendar: calendar)
            async let runRead = reads.runs(from: date, to: date, athleteIDs: ids, calendar: calendar)
            let (workouts, runs) = try await (workoutRead, runRead)
            guard generation == dayGeneration else { return }
            let ran = Set(runs.map(\.athleteID))
            let dayWorkouts = Dictionary(grouping: workouts.filter { $0.scheduledDate == day }, by: \.athleteID)
            var result: [UUID: CoachAssignEligibility] = [:]
            for athlete in athletes {
                result[athlete.id] = CoachAssignRules.eligibility(
                    for: athlete, workouts: dayWorkouts[athlete.id] ?? [], ranThatDay: ran.contains(athlete.id))
            }
            eligibility = result
            loadedDay = day
            dayLoad = .loaded
            // A selection made for another day keeps only the athletes who can still get it.
            selected = selected.filter { result[$0]?.isEligible == true }
        } catch {
            guard generation == dayGeneration, !(error is CancellationError) else { return }
            dayLoad = .failed
        }
    }

    func retryAthletes() async {
        if rosterLoad == .failed { rosterLoad = .idle }
        dayLoad = .idle
        await loadAthletesAndDay()
    }

    // MARK: Selection

    func isEligible(_ id: UUID) -> Bool { eligibility[id]?.isEligible == true }

    var eligibleAthletes: [CoachAssignAthlete] { athletes.filter { isEligible($0.id) } }

    var eligibleSelection: [CoachAssignAthlete] { athletes.filter { selected.contains($0.id) && isEligible($0.id) } }

    var showsNoOneEligible: Bool { dayLoad == .loaded && !athletes.isEmpty && eligibleAthletes.isEmpty }

    var showsTooMany: Bool { eligibleSelection.count > CoachAssignRules.maxAthletes }

    /// Club chips only help with more than one club (§B.7: after C8.14).
    var showsClubChips: Bool { clubs.count > 1 }

    var allEligibleSelected: Bool {
        let eligible = eligibleAthletes
        return !eligible.isEmpty && eligible.allSatisfy { selected.contains($0.id) }
    }

    func toggle(_ id: UUID) {
        guard isEligible(id) else { return }
        if selected.contains(id) { selected.remove(id) } else { selected.insert(id) }
        scope = .manual
    }

    func toggleAll() {
        if allEligibleSelected {
            selected = []
            scope = .manual
        } else {
            selected = Set(eligibleAthletes.map(\.id))
            scope = .all
        }
    }

    func selectClub(_ clubID: UUID) {
        selected = Set(athletes.filter { $0.clubID == clubID && isEligible($0.id) }.map(\.id))
        scope = .club(clubID)
    }

    func isClubSelected(_ clubID: UUID) -> Bool { scope == .club(clubID) }

    // MARK: Review and submit

    var review: CoachAssignReview {
        let scoped: [CoachAssignAthlete] = switch scope {
        case .manual: []
        case .all: athletes
        case .club(let id): athletes.filter { $0.clubID == id }
        }
        return CoachAssignReview.make(
            selected: eligibleSelection, eligibility: eligibility, scope: scoped,
            pace: workout.flatMap { CoachAssignRules.paceText(for: $0.draft(calendar: calendar)) })
    }

    var reviewTitle: String {
        CoachAssignCopy.reviewTitle(name: workout?.name ?? "", date: dateText, count: review.count)
    }

    var isSubmitting: Bool { submit == .submitting }

    var canSubmit: Bool {
        step == .review && isOnline && workout != nil && !isSubmitting
            && !eligibleSelection.isEmpty && eligibleSelection.count <= CoachAssignRules.maxAthletes
    }

    /// One call for the eligible selection. Offline is refused before the call (§B.8: no outbox).
    func send() async {
        guard let workout else { return }
        guard isOnline else {
            submit = .failed(.offline)
            return
        }
        guard !isSubmitting else { return }
        let chosen = eligibleSelection
        guard !chosen.isEmpty, chosen.count <= CoachAssignRules.maxAthletes else { return }
        submit = .submitting
        let params = CoachAssignParams(athleteIDs: chosen.map(\.id), date: date, workout: workout, calendar: calendar)
        do {
            let result = try await service.assign(params)
            let names = Dictionary(athletes.map { ($0.id, $0.name) }, uniquingKeysWith: { first, _ in first })
            let outcome = CoachAssignOutcome.make(result, names: names)
            submit = .done(outcome)
            CoachV2Analytics.track(.coachAssignDone(added: outcome.added, skipped: outcome.skipped.count),
                                   to: tracker ?? Analytics.shared)
        } catch {
            if error is CancellationError {
                submit = .idle
                return
            }
            submit = .failed(CoachAssignError.map(error))
        }
    }

    /// "Try again" after a failure: back to the review. A deleted template goes back to step 1.
    func dismissFailure() {
        guard case .failed(let error) = submit else { return }
        submit = .idle
        if error == .templateGone {
            workout = nil
            startsWithWorkout = false
            templatesLoad = .idle
            step = .workout
        }
    }
}
