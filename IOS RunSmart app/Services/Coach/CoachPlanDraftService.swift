import Foundation
import Observation
import Supabase

// "Coach" here means a HUMAN coach (Coach Mode). The AI drafts; the coach reviews.
//
// C8.6: the coach asks the AI to draft a plan for ONE athlete (UX spec §C.1, §C.4 D1–D2, §C.6).
// The draft is a private `coach_plan_versions` row (M7). This file and the Coach* views are the
// only app code that knows draft versions exist: the athlete's client reads plan data only from
// `plans` and `workouts` (INV-5), and nothing here writes either of them (INV-2).
//
// Server: supabase/functions/coach_plan_draft (generation, validation, save) and M7's RPCs.

enum CoachPlanDraftRPC {
    static let edgeFunction = "coach_plan_draft"
    static let quota = "coach_ai_draft_quota"
    static let openDraft = "coach_get_open_draft"
    static let version = "coach_get_plan_version"
    static let discard = "coach_discard_plan_version"
}

// MARK: D1 inputs

nonisolated enum CoachPlanDraftGoal: String, CaseIterable, Codable, Identifiable, Sendable {
    case fiveK = "5k"
    case tenK = "10k"
    case half = "half-marathon"
    case marathon
    case general

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fiveK: "5K"
        case .tenK: "10K"
        case .half: "Half"
        case .marathon: "Marathon"
        case .general: "General fitness"
        }
    }

    var hasRace: Bool { self != .general }

    /// A plan's `target_distance` in km, to the nearest goal.
    init?(targetKm: Double) {
        switch targetKm {
        case 4...6: self = .fiveK
        case 9...11: self = .tenK
        case 20...22.5: self = .half
        case 41...44: self = .marathon
        default: return nil
        }
    }
}

nonisolated enum CoachPlanDraftLevel: String, CaseIterable, Codable, Identifiable, Sendable {
    case beginner, intermediate, advanced

    var id: String { rawValue }
    var label: String { rawValue.capitalized }
}

enum CoachPlanDraftField: Hashable {
    case goal, raceDate, notes
}

/// The D1 fields. The server checks the same rules (coach_plan_draft/inputs.ts).
struct CoachPlanDraftInputs: Equatable {
    static let runsPerWeekRange = 2...6
    static let notesLimit = 300
    static let notesCounterFrom = 250
    /// "General fitness" has no race date to count back from.
    static let generalFitnessWeeks = 8

    var goal: CoachPlanDraftGoal?
    var raceDate: Date
    var runsPerWeek: Int
    var level: CoachPlanDraftLevel
    var startDate: Date
    var notes: String

    /// Weeks from the start date through race day, or 8 for general fitness. Nil without a goal.
    func weeks(calendar: Calendar) -> Int? {
        guard let goal else { return nil }
        guard goal.hasRace else { return Self.generalFitnessWeeks }
        let days = GroupPlanRules.daySpan(from: startDate, to: raceDate, calendar: calendar)
        return Int(ceil(Double(days + 1) / 7.0))
    }

    /// Inline errors (§C.4 constraints). Empty means Draft plan can be tapped.
    func errors(today: Date, athlete: String, calendar: Calendar) -> [CoachPlanDraftField: String] {
        var result: [CoachPlanDraftField: String] = [:]
        if notes.trimmingCharacters(in: .whitespacesAndNewlines).count > Self.notesLimit {
            result[.notes] = CoachPlanDraftCopy.notesTooLong
        }
        guard let goal else {
            result[.goal] = CoachPlanDraftCopy.pickGoal(athlete: athlete)
            return result
        }
        guard goal.hasRace, let weeks = weeks(calendar: calendar) else { return result }
        if GroupPlanRules.daySpan(from: today, to: raceDate, calendar: calendar) < 0 {
            result[.raceDate] = GroupPlanRules.pastDateMessage
        } else if weeks > GroupPlanRules.maxPlanWeeks {
            result[.raceDate] = CoachPlanDraftCopy.maxWeeks
        } else if let minimum = GroupPlanRules.minWeeksBeforeRace[goal.rawValue], weeks < minimum {
            result[.raceDate] = CoachPlanDraftCopy.tooSoon(goal: goal.label, weeks: minimum)
        }
        return result
    }

    /// D1 opens prefilled from the coach's group settings, else the athlete's live plan
    /// (§C.1 step 2). Start defaults to tomorrow. With no goal known, the goal stays empty.
    static func prefill(group: GroupPlanSettings?, plan: CoachPlanSummary?, today: Date,
                        calendar: Calendar) -> CoachPlanDraftInputs {
        let start = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: today)) ?? today
        let defaultRace = calendar.date(byAdding: .day, value: 10 * 7, to: start) ?? start
        if let group {
            return CoachPlanDraftInputs(
                goal: CoachPlanDraftGoal(rawValue: group.targetDistance),
                raceDate: group.raceDate,
                runsPerWeek: min(max(group.runsPerWeek, runsPerWeekRange.lowerBound), runsPerWeekRange.upperBound),
                level: CoachPlanDraftLevel(rawValue: group.level) ?? .beginner,
                startDate: start, notes: ""
            )
        }
        var inputs = CoachPlanDraftInputs(goal: nil, raceDate: defaultRace, runsPerWeek: 3, level: .beginner,
                                          startDate: start, notes: "")
        if let plan {
            inputs.goal = plan.targetDistance.flatMap(CoachPlanDraftGoal.init(targetKm:))
            if inputs.goal != nil, let end = CoachWorkoutDraft.date(plan.endDate, calendar: calendar), end > start {
                inputs.raceDate = end
            }
        }
        return inputs
    }

    func request(athleteID: UUID, calendar: Calendar) -> CoachPlanDraftRequest? {
        guard let goal else { return nil }
        let trimmed = notes.trimmingCharacters(in: .whitespacesAndNewlines)
        return CoachPlanDraftRequest(
            athleteId: athleteID.uuidString.lowercased(), goal: goal.rawValue,
            raceDate: goal.hasRace ? CoachReadDay.iso(raceDate, calendar: calendar) : nil,
            runsPerWeek: runsPerWeek, level: level.rawValue,
            startDate: CoachReadDay.iso(startDate, calendar: calendar),
            notes: trimmed.isEmpty ? nil : trimmed
        )
    }
}

// MARK: Copy

enum CoachPlanDraftCopy {
    static let draftWithAI = "Draft a plan with AI"
    static let draftPlan = "Draft plan"
    static let openIt = "Open it"
    static let startOver = "Start over"
    static let review = "Review"
    static let retry = "Try again"
    static let paused = "Drafting is paused. You can build the plan yourself from the calendar."
    static let offline = "Drafting needs a connection."
    static let failed = "Couldn't draft. Try again."
    static let buildYourself = "Still not working. You can build the plan yourself from the calendar."
    static let slow = "Taking longer than usual. You can leave; we'll keep it."
    static let lostConnection = "We'll show the draft when you're back online."
    static let maxWeeks = "Plans can be up to \(GroupPlanRules.maxPlanWeeks) weeks."
    static let notesTooLong = "Keep notes under \(CoachPlanDraftInputs.notesLimit) characters."
    static let notesPlaceholder = "e.g. knee history, prefers mornings"
    static let loadFailed = "Couldn't load the draft. Try again"
    static let reviewComingSoon = "Editing and publishing this draft comes in the next update."

    static func setupTitle(athlete: String) -> String {
        BidiText.fill("Draft {Athlete}'s plan", ["Athlete": athlete])
    }

    static func notesLabel() -> String {
        BidiText.fill("Notes for {App}", ["App": RunSmartBrand.appName])
    }

    static func noPlan(athlete: String) -> String {
        BidiText.fill("{Athlete} doesn't have a plan yet.", ["Athlete": athlete])
    }

    static func pickGoal(athlete: String) -> String {
        BidiText.fill("Pick a goal for {Athlete}", ["Athlete": athlete])
    }

    static func tooSoon(goal: String, weeks: Int) -> String {
        BidiText.fill("{Goal} needs at least {n} weeks. Pick a later race date or a shorter goal.",
                      ["Goal": goal, "n": String(weeks)])
    }

    static func quotaLine(remaining: Int, limit: Int) -> String {
        "\(remaining) of \(limit) AI drafts left today"
    }

    static func capReached(limit: Int) -> String {
        "You've used today's \(limit) AI drafts. Try again tomorrow, or build the plan yourself."
    }

    static func drafting(athlete: String) -> String {
        BidiText.fill("Drafting {Athlete}'s plan… this can take up to a minute. You can leave this screen.",
                      ["Athlete": athlete])
    }

    static func ready(athlete: String) -> String {
        BidiText.fill("{Athlete}'s draft is ready", ["Athlete": athlete])
    }

    static func openDraftExists(athlete: String) -> String {
        BidiText.fill("You already have a draft for {Athlete}.", ["Athlete": athlete])
    }

    static func draftStrip(athlete: String) -> String {
        BidiText.fill("Draft · {Athlete} can't see this", ["Athlete": athlete])
    }

    /// "Couldn't draft. Try again." and, from the third failure in a row, the "build yourself" line.
    static func failure(consecutive: Int) -> [String] {
        consecutive >= 3 ? [failed, buildYourself] : [failed]
    }
}

// MARK: Wire

nonisolated struct CoachPlanDraftRequest: Codable, Equatable, Sendable {
    let athleteId: String
    let goal: String
    let raceDate: String?
    let runsPerWeek: Int
    let level: String
    let startDate: String
    let notes: String?
}

nonisolated struct CoachPlanDraftQuota: Codable, Equatable, Sendable {
    let used: Int
    let limit: Int

    var remaining: Int { max(0, limit - used) }
    var isSpent: Bool { remaining == 0 }

    enum CodingKeys: String, CodingKey {
        case used, limit
    }
}

/// The edge function's answer, success or refusal (handler.ts lists them).
nonisolated struct CoachPlanDraftResponse: Decodable, Equatable, Sendable {
    var ok: Bool?
    var error: String?
    var message: String?
    var versionId: String?
    var quota: CoachPlanDraftQuota?
}

nonisolated enum CoachPlanDraftOutcome: Equatable, Sendable {
    case drafted(versionID: UUID, quota: CoachPlanDraftQuota?)
    case paused
    case capReached(CoachPlanDraftQuota?)
    case openDraft(UUID?)
    case failed

    init(_ response: CoachPlanDraftResponse) {
        if response.ok == true, let id = response.versionId.flatMap(UUID.init(uuidString:)) {
            self = .drafted(versionID: id, quota: response.quota)
            return
        }
        switch response.error {
        case "drafting_paused": self = .paused
        case "cap_reached": self = .capReached(response.quota)
        case "open_draft_exists": self = .openDraft(response.versionId.flatMap(UUID.init(uuidString:)))
        default: self = .failed
        }
    }
}

/// One workout of a draft version, as `coach_get_plan_version` returns it.
nonisolated struct CoachPlanVersionWorkout: Codable, Equatable, Identifiable, Sendable {
    var id: String { scheduledDate }
    let scheduledDate: String
    let type: String
    let distance: Double
    let duration: Int?
    let notes: String?
    let trainingPhase: String?

    enum CodingKeys: String, CodingKey {
        case scheduledDate = "scheduled_date"
        case type, distance, duration, notes
        case trainingPhase = "training_phase"
    }
}

nonisolated struct CoachPlanVersion: Codable, Equatable, Sendable {
    let id: UUID
    let athleteID: UUID?
    let status: String?
    let origin: String?
    let workouts: [CoachPlanVersionWorkout]

    enum CodingKeys: String, CodingKey {
        case id
        case athleteID = "athlete_id"
        case status, origin, workouts
    }
}

/// M7's RPCs answer as a jsonb object, a one-row table or a bare value; these accept each.
nonisolated enum CoachPlanDraftDecoding {
    static func one<T: Decodable>(_ type: T.Type, from data: Data) throws -> T {
        let decoder = JSONDecoder()
        if let rows = try? decoder.decode([T].self, from: data) {
            guard let first = rows.first else { throw DecodingError.valueNotFound(T.self, .init(codingPath: [], debugDescription: "no rows")) }
            return first
        }
        return try decoder.decode(T.self, from: data)
    }

    /// The open draft's id: a uuid string, `{version_id}` / `{id}`, a row of either, or null.
    static func versionID(from data: Data) -> UUID? {
        guard let object = try? JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed]) else { return nil }
        let value = (object as? [Any])?.first ?? object
        if let text = value as? String { return UUID(uuidString: text) }
        guard let row = value as? [String: Any] else { return nil }
        return ((row["version_id"] ?? row["id"]) as? String).flatMap(UUID.init(uuidString:))
    }
}

// MARK: Service

nonisolated protocol CoachPlanDraftServing: Sendable {
    /// `coach_v2_ai` from `get_runtime_flags`. False shows the paused copy before any tap.
    func aiDraftingEnabled() async throws -> Bool
    func quota() async throws -> CoachPlanDraftQuota
    func openDraft(athleteID: UUID) async throws -> UUID?
    /// Throws only for transport trouble (offline, timeout). Refusals come back as outcomes.
    func requestDraft(_ request: CoachPlanDraftRequest) async throws -> CoachPlanDraftOutcome
    func version(id: UUID) async throws -> CoachPlanVersion
    func discard(versionID: UUID) async throws
}

nonisolated struct SupabaseCoachPlanDraftService: CoachPlanDraftServing {
    /// The edge function may take a minute or more (§C.6 D2); URLSession's default is 60 s.
    static let requestTimeout: TimeInterval = 150

    private struct AthleteParams: Encodable {
        let athleteID: UUID
        enum CodingKeys: String, CodingKey { case athleteID = "p_athlete" }
    }

    private struct VersionParams: Encodable {
        let versionID: UUID
        enum CodingKeys: String, CodingKey { case versionID = "p_version_id" }
    }

    func aiDraftingEnabled() async throws -> Bool {
        try await SupabaseCoachV2GateRepository().runtimeFlags()["coach_v2_ai"] ?? false
    }

    func quota() async throws -> CoachPlanDraftQuota {
        let data = try await SupabaseManager.client.rpc(CoachPlanDraftRPC.quota).execute().data
        return try CoachPlanDraftDecoding.one(CoachPlanDraftQuota.self, from: data)
    }

    func openDraft(athleteID: UUID) async throws -> UUID? {
        let data = try await SupabaseManager.client
            .rpc(CoachPlanDraftRPC.openDraft, params: AthleteParams(athleteID: athleteID))
            .execute().data
        return CoachPlanDraftDecoding.versionID(from: data)
    }

    func requestDraft(_ request: CoachPlanDraftRequest) async throws -> CoachPlanDraftOutcome {
        let token = try await SupabaseManager.client.auth.session.accessToken
        let configuration = URLSessionConfiguration.default
        configuration.timeoutIntervalForRequest = Self.requestTimeout
        let session = URLSession(configuration: configuration)
        defer { session.finishTasksAndInvalidate() }
        let client = URLSessionRunSmartAPIClient(
            baseURL: SupabaseManager.functionsBaseURL, session: session, accessToken: token,
            additionalHeaders: ["apikey": SupabaseManager.supabasePublishableKey]
        )
        do {
            let response = try await client.send(
                RunSmartAPI.Endpoint(path: CoachPlanDraftRPC.edgeFunction, method: .post,
                                     body: try JSONEncoder().encode(request)),
                as: CoachPlanDraftResponse.self
            )
            return CoachPlanDraftOutcome(response)
        } catch is RunSmartAPIError {
            return .failed
        }
    }

    func version(id: UUID) async throws -> CoachPlanVersion {
        let data = try await SupabaseManager.client
            .rpc(CoachPlanDraftRPC.version, params: VersionParams(versionID: id))
            .execute().data
        return try CoachPlanDraftDecoding.one(CoachPlanVersion.self, from: data)
    }

    func discard(versionID: UUID) async throws {
        try await SupabaseManager.client
            .rpc(CoachPlanDraftRPC.discard, params: VersionParams(versionID: versionID))
            .execute()
    }
}

/// In-memory stand-in for tests and screenshots.
nonisolated final class MockCoachPlanDraftService: CoachPlanDraftServing, @unchecked Sendable {
    var aiEnabled = true
    var currentQuota = CoachPlanDraftQuota(used: 0, limit: 5)
    var open: UUID?
    var outcomes: [Result<CoachPlanDraftOutcome, Error>] = []
    var storedVersion: CoachPlanVersion?
    private(set) var requests: [CoachPlanDraftRequest] = []
    private(set) var discarded: [UUID] = []

    init() {}

    func aiDraftingEnabled() async throws -> Bool { aiEnabled }
    func quota() async throws -> CoachPlanDraftQuota { currentQuota }
    func openDraft(athleteID: UUID) async throws -> UUID? { open }

    func requestDraft(_ request: CoachPlanDraftRequest) async throws -> CoachPlanDraftOutcome {
        requests.append(request)
        guard !outcomes.isEmpty else { return .failed }
        return try outcomes.removeFirst().get()
    }

    func version(id: UUID) async throws -> CoachPlanVersion {
        guard let storedVersion else { throw URLError(.badServerResponse) }
        return storedVersion
    }

    func discard(versionID: UUID) async throws {
        discarded.append(versionID)
        if open == versionID { open = nil }
    }
}

// MARK: Drafting center

/// D2: drafts run here, not in a view, so the coach can leave the screen (AC6). One job per
/// athlete. The in-app "{Athlete}'s draft is ready · Review" banner reads `banner`. No push.
@MainActor
@Observable
final class CoachPlanDraftCenter {
    static let shared = CoachPlanDraftCenter()

    enum Phase: Equatable {
        case drafting(startedAt: Date)
        /// The request lost its connection; the server keeps going and the draft is fetched later.
        case waitingForConnection(startedAt: Date)
        case ready(versionID: UUID)
        case failed(consecutive: Int)
        case paused
        case capReached(limit: Int?)
        case openDraft(versionID: UUID?)
    }

    struct Job: Equatable {
        let athleteID: UUID
        let athleteName: String
        var phase: Phase
    }

    /// While lost: how often and how long to look for the draft the server may have saved.
    static let pollInterval: Duration = .seconds(10)
    static let pollAttempts = 12

    private(set) var jobs: [UUID: Job] = [:]
    private(set) var quota: CoachPlanDraftQuota?
    /// The athlete detail on screen, so its own card replaces the banner there.
    var visibleAthleteID: UUID?
    private var dismissedBanners: Set<UUID> = []
    private var failures: [UUID: Int] = [:]

    @ObservationIgnored private let service: any CoachPlanDraftServing
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private let sleep: (Duration) async throws -> Void
    @ObservationIgnored private var tasks: [UUID: Task<Void, Never>] = [:]

    init(service: any CoachPlanDraftServing = SupabaseCoachPlanDraftService(),
         tracker: (any AnalyticsTracking)? = nil, now: @escaping () -> Date = Date.init,
         sleep: @escaping (Duration) async throws -> Void = { try await Task.sleep(for: $0) }) {
        self.service = service
        self.tracker = tracker
        self.now = now
        self.sleep = sleep
    }

    nonisolated deinit {}

    func job(for athleteID: UUID) -> Job? { jobs[athleteID] }

    func isDrafting(_ athleteID: UUID) -> Bool {
        switch jobs[athleteID]?.phase {
        case .drafting, .waitingForConnection: true
        default: false
        }
    }

    /// The newest ready draft for an athlete whose detail is not on screen.
    var banner: Job? {
        jobs.values
            .filter { job in
                if case .ready = job.phase { return job.athleteID != visibleAthleteID && !dismissedBanners.contains(job.athleteID) }
                return false
            }
            .sorted { $0.athleteName < $1.athleteName }
            .first
    }

    func dismissBanner(_ athleteID: UUID) { dismissedBanners.insert(athleteID) }

    /// Forgets the athlete's job (after Review opened it, or a discard).
    func clear(_ athleteID: UUID) {
        tasks[athleteID]?.cancel()
        tasks[athleteID] = nil
        jobs[athleteID] = nil
        dismissedBanners.remove(athleteID)
    }

    func noteQuota(_ quota: CoachPlanDraftQuota) { self.quota = quota }

    /// Starts a draft. Returns false when one is already running for this athlete.
    @discardableResult
    func start(_ request: CoachPlanDraftRequest, athleteID: UUID, athleteName: String) -> Bool {
        guard !isDrafting(athleteID) else { return false }
        let startedAt = now()
        jobs[athleteID] = Job(athleteID: athleteID, athleteName: athleteName, phase: .drafting(startedAt: startedAt))
        dismissedBanners.remove(athleteID)
        track(.planDraftRequested)
        tasks[athleteID] = Task { [weak self] in
            await self?.run(request, athleteID: athleteID, startedAt: startedAt)
        }
        return true
    }

    /// Waits for the running draft (tests and screenshots).
    func wait(for athleteID: UUID) async {
        await tasks[athleteID]?.value
    }

    private func run(_ request: CoachPlanDraftRequest, athleteID: UUID, startedAt: Date) async {
        let outcome: CoachPlanDraftOutcome
        do {
            outcome = try await service.requestDraft(request)
        } catch is CancellationError {
            return
        } catch {
            guard Self.isConnectionLoss(error) else { return finish(athleteID, .failed, startedAt: startedAt) }
            update(athleteID, phase: .waitingForConnection(startedAt: startedAt))
            return await pollForDraft(athleteID, startedAt: startedAt)
        }
        finish(athleteID, outcome, startedAt: startedAt)
    }

    /// Lost mid-draft: the server keeps going (§C.6 D2). Looks for the saved draft for a while.
    private func pollForDraft(_ athleteID: UUID, startedAt: Date) async {
        for _ in 0..<Self.pollAttempts {
            do { try await sleep(Self.pollInterval) } catch { return }
            if let id = try? await service.openDraft(athleteID: athleteID) {
                return finish(athleteID, .drafted(versionID: id, quota: nil), startedAt: startedAt)
            }
        }
        finish(athleteID, .failed, startedAt: startedAt)
    }

    private func finish(_ athleteID: UUID, _ outcome: CoachPlanDraftOutcome, startedAt: Date) {
        guard jobs[athleteID] != nil else { return }
        let phase: Phase
        switch outcome {
        case .drafted(let versionID, let quota):
            failures[athleteID] = 0
            if let quota { self.quota = quota }
            phase = .ready(versionID: versionID)
        case .failed:
            let count = (failures[athleteID] ?? 0) + 1
            failures[athleteID] = count
            phase = .failed(consecutive: count)
        case .paused:
            phase = .paused
        case .capReached(let quota):
            if let quota { self.quota = quota }
            phase = .capReached(limit: quota?.limit ?? self.quota?.limit)
        case .openDraft(let id):
            phase = .openDraft(versionID: id)
        }
        update(athleteID, phase: phase)
        tasks[athleteID] = nil
        let seconds = max(0, Int(now().timeIntervalSince(startedAt).rounded()))
        if case .drafted = outcome {
            track(.planDraftResult(ok: true, seconds: seconds))
        } else {
            track(.planDraftResult(ok: false, seconds: seconds))
        }
    }

    private func update(_ athleteID: UUID, phase: Phase) {
        jobs[athleteID]?.phase = phase
    }

    private func track(_ event: CoachV2Analytics.Event) {
        if let tracker { CoachV2Analytics.track(event, to: tracker) } else { CoachV2Analytics.track(event) }
    }

    nonisolated static func isConnectionLoss(_ error: Error) -> Bool {
        guard let code = (error as? URLError)?.code else { return false }
        return [.notConnectedToInternet, .networkConnectionLost, .timedOut, .cannotConnectToHost].contains(code)
    }
}
