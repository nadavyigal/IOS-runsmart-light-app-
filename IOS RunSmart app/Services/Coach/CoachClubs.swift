import Combine
import Foundation
import Supabase

// "Coach" in this file means a HUMAN coach (Coach Mode). It is unrelated to the AI
// coach: `coach_message`, `profiles.coaching_style`, `CoachFlowView`.
//
// C8.14: clubs. A club is a `coach_groups` row (M11): a name, a Plan Mode, Group Plan
// settings and its own invite code. Changing a club applies to athletes who join from
// now on. Moving an athlete between clubs never changes their plan.

struct CoachClub: Identifiable, Equatable, Sendable {
    let id: UUID
    var name: String
    var mode: CoachPlanMode
    /// Present for a Group Plan club.
    var settings: GroupPlanSettings?
}

/// What the club page edits. `settings` is kept while the coach flips modes and is sent only
/// for a Group Plan club.
struct CoachClubDraft: Equatable {
    var name: String
    var mode: CoachPlanMode
    var settings: GroupPlanSettings

    init(name: String = "", mode: CoachPlanMode = .individual, settings: GroupPlanSettings = GroupPlanRules.suggestedDefault()) {
        self.name = name
        self.mode = mode
        self.settings = settings
    }

    init(club: CoachClub) {
        self.init(name: club.name, mode: club.mode, settings: club.settings ?? GroupPlanRules.suggestedDefault())
    }
}

struct CoachClubMember: Identifiable, Hashable, Sendable {
    let id: UUID
    let name: String
}

enum CoachClubCopy {
    static let sectionTitle = "Clubs"
    static let defaultName = "My club"
    static let newClub = "New club"
    static let createTitle = "New club"
    static let createButton = "Create club"
    static let saveButton = "Save"
    static let emptyTitle = "No clubs yet"
    static let emptyBody = "Create a club to get an invite code. Each club has its own plan setup and code."
    static let loadFailed = "Couldn't load your clubs."
    static let saveFailed = "Couldn't save this club. Try again."
    static let nameLabel = "Club name"
    static let nameError = "Use 1 to 60 characters."
    static let modeTitle = "How does this club train?"
    static let joinerConfirmTitle = "Change this club's plan?"
    /// v1.3 C8.14 AC4, word for word.
    static let joinerConfirm = "This applies to athletes who join from now on. Current athletes keep their plans."
    static let joinerConfirmButton = "Apply to new joiners"
    static let cancel = "Cancel"
    static let deleteButton = "Delete club"
    /// v1.3 C8.14 AC5, word for word (the server raises the same sentence).
    static let deleteBlocked = "Move or remove its athletes first"
    static let deleteConfirmBody = "Its invite code stops working."
    static let deleteFailed = "Couldn't delete this club. Try again."
    static let membersTitle = "Athletes"
    static let noMembers = "No athletes in this club yet."
    static let moveButton = "Move"
    static let inviteTitle = "Invite code"
    static let inviteFailed = "Couldn't load this club's code."
    static let allClubs = "All clubs"
    static let filterEmpty = "No athletes in this club yet."
    static let filterEmptyHint = "Share this club's code from Profile."

    static func memberCount(_ count: Int) -> String {
        count == 1 ? "1 athlete" : "\(count) athletes"
    }

    static func summary(_ club: CoachClub, members: Int) -> String {
        "\(club.mode.title) · \(memberCount(members))"
    }

    static func deleteTitle(club: String) -> String {
        BidiText.fill("Delete {Club}?", ["Club": club])
    }

    static func moveTitle(athlete: String) -> String {
        BidiText.fill("Move {Athlete}", ["Athlete": athlete])
    }

    /// v1.3 C8.14 AC5: a move never changes the plan.
    static func moveBody(athlete: String) -> String {
        BidiText.fill("{Athlete}'s plan doesn't change. The new club's settings apply only to athletes who join later.",
                      ["Athlete": athlete])
    }

    static func moveFailed(athlete: String) -> String {
        BidiText.fill("Couldn't move {Athlete}. Try again.", ["Athlete": athlete])
    }

    static func currentClub(_ club: String) -> String {
        BidiText.fill("Now in {Club}", ["Club": club])
    }
}

enum CoachClubRules {
    static let maxNameLength = 60

    static func trimmedName(_ raw: String) -> String {
        raw.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// Matches `coach_groups_name_check`: 1 to 60 characters after trimming.
    static func isValidName(_ raw: String) -> Bool {
        (1...maxNameLength).contains(trimmedName(raw).count)
    }

    /// The draft can be sent: a valid name and, for a Group Plan, a date the server accepts.
    static func canSave(_ draft: CoachClubDraft, today: Date = Date(), calendar: Calendar = .current) -> Bool {
        guard isValidName(draft.name) else { return false }
        guard draft.mode == .group else { return true }
        let notice = GroupPlanRules.dateNotice(
            raceDate: draft.settings.raceDate, targetDistance: draft.settings.targetDistance,
            today: today, calendar: calendar
        )
        return notice?.blocksSave != true
    }

    /// A mode or settings change needs the "new joiners only" confirm. A rename alone saves at once.
    static func needsJoinerConfirm(original: CoachClub, draft: CoachClubDraft, calendar: Calendar = .current) -> Bool {
        if original.mode != draft.mode { return true }
        guard draft.mode == .group else { return false }
        guard let saved = original.settings else { return true }
        return !sameSettings(saved, draft.settings, calendar: calendar)
    }

    /// Compares the way the server stores them: the race date as a day.
    static func sameSettings(_ lhs: GroupPlanSettings, _ rhs: GroupPlanSettings, calendar: Calendar = .current) -> Bool {
        lhs.goal == rhs.goal && lhs.targetDistance == rhs.targetDistance && lhs.level == rhs.level
            && lhs.runsPerWeek == rhs.runsPerWeek
            && lhs.raceDateString(calendar: calendar) == rhs.raceDateString(calendar: calendar)
    }

    /// AC5: a club with athletes can't be deleted until they are moved or removed.
    static func canDelete(memberCount: Int) -> Bool { memberCount == 0 }

    static func isDeleteBlocked(_ error: Error) -> Bool {
        "\(error) \(error.localizedDescription)".contains(CoachClubCopy.deleteBlocked)
    }
}

/// C8.14: the roster's club filter. Nil (or a club that no longer exists) shows everyone.
enum CoachClubFilter {
    static func rows(_ rows: [CoachAthleteRow], club: UUID?, clubs: [CoachClub],
                     memberships: [UUID: UUID]) -> [CoachAthleteRow] {
        guard let club, clubs.contains(where: { $0.id == club }) else { return rows }
        return rows.filter { memberships[$0.id] == club }
    }

    /// The filter bar shows only when there is more than one club to choose from.
    static func showsFilter(clubs: [CoachClub]) -> Bool { clubs.count > 1 }
}

/// What Today and the Athletes tab show once club readiness is known.
enum CoachAthleteSurface: Equatable {
    case loading
    /// Athletes (and, without clubs, the legacy invite).
    case roster
    /// No club yet, or the legacy plan-setup question is still unanswered.
    case setupPrompt
    /// Story 1.7 setup failed on a server that has no clubs.
    case setupFailed
    /// M11 is present but the club list did not load, and there is no legacy invite to fall back on.
    case clubsFailed
}

/// C8.14: when the roster and Coach Today athletes block may load. With clubs (M11), at least one
/// club must exist. An empty club list stays on the setup prompt (create a club in Profile).
/// On a server without clubs (`unavailable`), the Story 1.7 Plan Mode gate still applies.
enum CoachAthleteGate {
    @MainActor
    static func showsRoster(clubs: CoachClubsModel, setup: CoachPlanSetupModel, clubsEnabled: Bool = true) -> Bool {
        guard clubsEnabled else { return setup.showsInvite }
        switch clubs.state {
        case .loaded: return !clubs.clubs.isEmpty
        case .unavailable, .failed: return setup.showsInvite
        case .loading: return false
        }
    }

    @MainActor
    static func surface(clubs: CoachClubsModel, setup: CoachPlanSetupModel, clubsEnabled: Bool = true) -> CoachAthleteSurface {
        guard clubsEnabled else {
            if setup.loadFailed { return .setupFailed }
            if !setup.didLoad { return .loading }
            return setup.showsInvite ? .roster : .setupPrompt
        }
        switch clubs.state {
        case .loading:
            return .loading
        case .loaded:
            return clubs.clubs.isEmpty ? .setupPrompt : .roster
        case .unavailable:
            if setup.loadFailed { return .setupFailed }
            if !setup.didLoad { return .loading }
            return setup.showsInvite ? .roster : .setupPrompt
        case .failed:
            if !setup.didLoad && !setup.loadFailed { return .loading }
            return setup.showsInvite ? .roster : .clubsFailed
        }
    }

    /// Navigation to an athlete waits until club readiness is known (for group-plan delete copy).
    @MainActor
    static func navigationReady(clubs: CoachClubsModel, setup: CoachPlanSetupModel, clubsEnabled: Bool = true) -> Bool {
        guard clubsEnabled else { return setup.didLoad }
        switch clubs.state {
        case .loading: return false
        case .loaded: return true
        case .unavailable, .failed: return setup.didLoad
        }
    }

    @MainActor
    static func isGroupPlan(clubs: CoachClubsModel, setup: CoachPlanSetupModel, clubsEnabled: Bool = true) -> Bool {
        if clubsEnabled, clubs.isAvailable {
            if let filter = clubs.filter, let club = clubs.club(filter) { return club.mode == .group }
            return clubs.clubs.first?.mode == .group
        }
        return setup.mode == .group
    }
}

/// M11 is applied separately. Before it, `coach_groups`, a clubs column, or the club RPCs are
/// missing, and the app keeps the Story 1.7 setup (Plan Mode and Group Plan settings) instead of clubs.
/// A partly migrated server (table present, column not) is the same case: fall back, don't fail the load.
enum CoachClubAvailability {
    static func isMissing(_ error: Error) -> Bool {
        if let postgrest = error as? PostgrestError {
            if ["PGRST205", "PGRST202", "PGRST204", "42P01", "42703", "42883"].contains(postgrest.code ?? "") {
                return true
            }
            let message = postgrest.message.lowercased()
            return message.contains("could not find the table")
                || message.contains("could not find the function")
                || (message.contains("could not find the") && message.contains("column"))
                || (message.contains("column") && message.contains("does not exist"))
                || (message.contains("coach_groups") && message.contains("does not exist"))
        }
        return false
    }
}

struct CoachClubCreated: Equatable, Sendable {
    let clubID: UUID
    let code: String
}

nonisolated protocol CoachClubRepository: Sendable {
    /// The coach's clubs, oldest (the default club) first.
    func clubs() async throws -> [CoachClub]
    /// Active athlete → club, for the coach's own clubs.
    func memberships(clubIDs: Set<UUID>) async throws -> [UUID: UUID]
    func createClub(_ draft: CoachClubDraft) async throws -> CoachClubCreated
    func updateClub(id: UUID, draft: CoachClubDraft) async throws
    func deleteClub(id: UUID) async throws
    func moveAthlete(_ athleteID: UUID, to clubID: UUID) async throws
    func inviteCode(clubID: UUID) async throws -> String
}

nonisolated struct SupabaseCoachClubRepository: CoachClubRepository {
    private struct ClubRow: Decodable {
        let id: UUID
        let name: String
        let planMode: String
        let groupSettings: SettingsRow?

        enum CodingKeys: String, CodingKey {
            case id, name
            case planMode = "plan_mode"
            case groupSettings = "group_settings"
        }

        var club: CoachClub? {
            guard let mode = CoachPlanMode(rawValue: planMode) else { return nil }
            return CoachClub(id: id, name: name, mode: mode, settings: mode == .group ? groupSettings?.settings : nil)
        }
    }

    private struct SettingsRow: Decodable {
        let goal: String?
        let targetDistance: String?
        let raceDate: String?
        let level: String?
        let runsPerWeek: Int?

        enum CodingKeys: String, CodingKey {
            case goal, level
            case targetDistance = "target_distance"
            case raceDate = "race_date"
            case runsPerWeek = "runs_per_week"
        }

        var settings: GroupPlanSettings? {
            guard let goal, let targetDistance, let raceDate, let level, let runsPerWeek,
                  let date = GroupPlanSettings.raceDate(from: raceDate) else { return nil }
            return GroupPlanSettings(goal: goal, targetDistance: targetDistance, raceDate: date,
                                     level: level, runsPerWeek: runsPerWeek)
        }
    }

    private struct LinkRow: Decodable {
        let athleteId: UUID
        let groupId: UUID?

        enum CodingKeys: String, CodingKey {
            case athleteId = "athlete_id"
            case groupId = "group_id"
        }
    }

    private struct ClubParams: Encodable {
        var groupID: UUID?
        let name: String
        let planMode: String
        let goal: String?
        let targetDistance: String?
        let raceDate: String?
        let level: String?
        let runsPerWeek: Int?

        enum CodingKeys: String, CodingKey {
            case groupID = "p_group_id"
            case name = "p_name"
            case planMode = "p_plan_mode"
            case goal = "p_goal"
            case targetDistance = "p_target_distance"
            case raceDate = "p_race_date"
            case level = "p_level"
            case runsPerWeek = "p_runs_per_week"
        }

        init(groupID: UUID? = nil, draft: CoachClubDraft) {
            self.groupID = groupID
            name = CoachClubRules.trimmedName(draft.name)
            planMode = draft.mode.rawValue
            let group = draft.mode == .group ? draft.settings : nil
            goal = group?.goal
            targetDistance = group?.targetDistance
            raceDate = group?.raceDateString()
            level = group?.level
            runsPerWeek = group?.runsPerWeek
        }
    }

    private struct CreatedRow: Decodable {
        let groupId: UUID
        let code: String

        enum CodingKeys: String, CodingKey {
            case groupId = "group_id"
            case code
        }
    }

    func clubs() async throws -> [CoachClub] {
        let rows: [ClubRow] = try await SupabaseManager.client
            .from("coach_groups")
            .select("id,name,plan_mode,group_settings")
            .order("created_at", ascending: true)
            .order("id", ascending: true)
            .execute()
            .value
        return rows.compactMap(\.club)
    }

    func memberships(clubIDs: Set<UUID>) async throws -> [UUID: UUID] {
        guard !clubIDs.isEmpty else { return [:] }
        // RLS returns the caller's links as coach and as athlete; only links into the coach's own clubs count.
        let rows: [LinkRow] = try await SupabaseManager.client
            .from("coach_athlete_links")
            .select("athlete_id,group_id")
            .eq("status", value: "active")
            .in("group_id", values: clubIDs.map(\.uuidString))
            .execute()
            .value
        var result: [UUID: UUID] = [:]
        for row in rows {
            if let group = row.groupId, clubIDs.contains(group) { result[row.athleteId] = group }
        }
        return result
    }

    func createClub(_ draft: CoachClubDraft) async throws -> CoachClubCreated {
        let row: CreatedRow = try await SupabaseManager.client
            .rpc("create_coach_group", params: ClubParams(draft: draft))
            .execute()
            .value
        return CoachClubCreated(clubID: row.groupId, code: row.code)
    }

    func updateClub(id: UUID, draft: CoachClubDraft) async throws {
        try await SupabaseManager.client
            .rpc("update_coach_group", params: ClubParams(groupID: id, draft: draft))
            .execute()
    }

    func deleteClub(id: UUID) async throws {
        try await SupabaseManager.client
            .rpc("delete_coach_group", params: ["p_group_id": id])
            .execute()
    }

    func moveAthlete(_ athleteID: UUID, to clubID: UUID) async throws {
        try await SupabaseManager.client
            .rpc("move_athlete_to_group", params: ["p_athlete_id": athleteID, "p_group_id": clubID])
            .execute()
    }

    func inviteCode(clubID: UUID) async throws -> String {
        try await SupabaseManager.client
            .rpc("get_or_create_group_invite", params: ["p_group_id": clubID])
            .execute()
            .value
    }
}

/// Profile > Coaching (club list, club page, member move) and the roster's club filter.
@MainActor
final class CoachClubsModel: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case loaded
        case failed
        /// The server has no clubs yet (M11 not applied). Show the Story 1.7 setup instead.
        case unavailable
    }

    @Published private(set) var state: LoadState = .loading
    @Published private(set) var clubs: [CoachClub] = []
    /// Active athlete → club.
    @Published private(set) var memberships: [UUID: UUID] = [:]
    @Published private(set) var athleteNames: [UUID: String] = [:]
    @Published private(set) var inviteCodes: [UUID: String] = [:]
    @Published private(set) var failedInvites: Set<UUID> = []
    @Published private(set) var isWorking = false
    @Published var errorMessage: String?
    /// The roster's club filter. Nil shows every athlete.
    @Published var filter: UUID?

    private let repository: any CoachClubRepository
    private let reads: any CoachReadServing

    init(repository: any CoachClubRepository = SupabaseCoachClubRepository(),
         reads: any CoachReadServing = CoachReadService()) {
        self.repository = repository
        self.reads = reads
    }

    var isAvailable: Bool { state == .loaded }

    /// `includingNames` reads athlete names for the club page. The roster filter doesn't need them.
    func load(includingNames: Bool = true) async {
        do {
            let fetched = try await repository.clubs()
            let links = try await repository.memberships(clubIDs: Set(fetched.map(\.id)))
            guard !Task.isCancelled else { return }
            clubs = fetched
            memberships = links
            if let filter, !fetched.contains(where: { $0.id == filter }) { self.filter = nil }
            state = .loaded
        } catch is CancellationError {
            return
        } catch {
            if CoachClubAvailability.isMissing(error) {
                state = .unavailable
            } else {
                print("[CoachClubs] load failed:", error)
                if state != .loaded { state = .failed }
            }
            return
        }
        // A failed read leaves the labels to "Athlete".
        if includingNames, let athletes = try? await reads.listAthletes() {
            athleteNames = Dictionary(athletes.map { ($0.athleteID, $0.displayName) }, uniquingKeysWith: { first, _ in first })
        }
    }

    func club(_ id: UUID) -> CoachClub? { clubs.first { $0.id == id } }

    func memberCount(_ clubID: UUID) -> Int {
        memberships.values.filter { $0 == clubID }.count
    }

    func members(of clubID: UUID) -> [CoachClubMember] {
        memberships.filter { $0.value == clubID }
            .map { CoachClubMember(id: $0.key, name: athleteNames[$0.key] ?? CoachAthleteNames.serverFallback) }
            .sorted { ($0.name, $0.id.uuidString) < ($1.name, $1.id.uuidString) }
    }

    func clearError() { errorMessage = nil }

    /// Returns the new club's id. Nil keeps the page open with `errorMessage`.
    func create(_ draft: CoachClubDraft) async -> UUID? {
        guard !isWorking, CoachClubRules.canSave(draft) else { return nil }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            let created = try await repository.createClub(draft)
            inviteCodes[created.clubID] = created.code
            await load()
            return created.clubID
        } catch {
            print("[CoachClubs] create failed:", error)
            errorMessage = CoachClubCopy.saveFailed
            return nil
        }
    }

    /// The caller shows the joiner confirm first when `CoachClubRules.needsJoinerConfirm` says so.
    func update(_ club: CoachClub, with draft: CoachClubDraft) async -> Bool {
        guard !isWorking, CoachClubRules.canSave(draft) else { return false }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await repository.updateClub(id: club.id, draft: draft)
            await load()
            return true
        } catch {
            print("[CoachClubs] update failed:", error)
            errorMessage = CoachClubCopy.saveFailed
            return false
        }
    }

    /// AC5: blocked with "Move or remove its athletes first" while the club has athletes.
    func delete(_ club: CoachClub) async -> Bool {
        guard !isWorking else { return false }
        errorMessage = nil
        guard CoachClubRules.canDelete(memberCount: memberCount(club.id)) else {
            errorMessage = CoachClubCopy.deleteBlocked
            return false
        }
        isWorking = true
        defer { isWorking = false }
        do {
            try await repository.deleteClub(id: club.id)
            inviteCodes[club.id] = nil
            await load()
            return true
        } catch {
            errorMessage = CoachClubRules.isDeleteBlocked(error) ? CoachClubCopy.deleteBlocked : CoachClubCopy.deleteFailed
            // The server saw athletes this phone didn't: read them again.
            if errorMessage == CoachClubCopy.deleteBlocked { await load() }
            return false
        }
    }

    /// AC5: only the athlete's club changes. Their plan stays as it is.
    func move(_ member: CoachClubMember, to clubID: UUID) async -> Bool {
        guard !isWorking else { return false }
        guard memberships[member.id] != clubID else { return true }
        isWorking = true
        errorMessage = nil
        defer { isWorking = false }
        do {
            try await repository.moveAthlete(member.id, to: clubID)
            memberships[member.id] = clubID
            return true
        } catch {
            print("[CoachClubs] move failed:", error)
            errorMessage = CoachClubCopy.moveFailed(athlete: member.name)
            return false
        }
    }

    func loadInvite(_ clubID: UUID) async {
        guard inviteCodes[clubID] == nil else { return }
        failedInvites.remove(clubID)
        do {
            inviteCodes[clubID] = CoachInvite(code: try await repository.inviteCode(clubID: clubID)).code
        } catch is CancellationError {
            return
        } catch {
            print("[CoachClubs] invite failed:", error)
            failedInvites.insert(clubID)
        }
    }

    #if DEBUG
    func loadPreviewUnavailable() {
        state = .unavailable
        clubs = []
        memberships = [:]
    }

    func loadPreviewFailed() {
        state = .failed
        clubs = []
        memberships = [:]
    }

    /// Previews and screenshots only: show a finished load.
    func loadPreview(clubs: [CoachClub], memberships: [UUID: UUID] = [:], names: [UUID: String] = [:],
                     codes: [UUID: String] = [:], filter: UUID? = nil, errorMessage: String? = nil) {
        self.clubs = clubs
        self.memberships = memberships
        athleteNames = names
        inviteCodes = codes
        self.filter = filter
        self.errorMessage = errorMessage
        state = .loaded
    }
    #endif
}
