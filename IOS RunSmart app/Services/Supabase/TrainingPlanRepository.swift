import Foundation
import Supabase
import SwiftUI

// MARK: - Active plan bundle

struct ActivePlan: Codable {
    let plan: DBPlan
    let workouts: [DBWorkout]

    var todayWorkout: DBWorkout? {
        let todayDate = ISO8601DateFormatter.shortDate.string(from: Date())
        return workouts.first { $0.scheduledDate == todayDate && !$0.completed }
            ?? workouts.first { $0.scheduledDate == todayDate }
    }

    var uncompletedTodayWorkout: DBWorkout? {
        let todayDate = ISO8601DateFormatter.shortDate.string(from: Date())
        return workouts.first { $0.scheduledDate == todayDate && !$0.completed }
    }

    var nextActionableWorkout: DBWorkout? {
        let today = Calendar.current.startOfDay(for: Date())
        return workouts
            .filter { workout in
                guard let date = workout.scheduledDateAsDate else { return false }
                return date >= today && !workout.completed
            }
            .sorted { ($0.scheduledDateAsDate ?? .distantFuture) < ($1.scheduledDateAsDate ?? .distantFuture) }
            .first
    }

    var currentWeekWorkouts: [DBWorkout] {
        let calendar = Calendar.current
        let today = Date()
        let weekInterval = calendar.dateInterval(of: .weekOfYear, for: today)
        return workouts.filter { w in
            guard let date = w.scheduledDateAsDate else { return false }
            return weekInterval?.contains(date) == true
        }
    }

    var completedKmThisWeek: Double {
        currentWeekWorkouts.filter { $0.completed }.reduce(0) { $0 + $1.distance }
    }

    var totalKmThisWeek: Double {
        currentWeekWorkouts.reduce(0) { $0 + $1.distance }
    }
}

struct RunSmartIdentity: Sendable {
    let authUserID: UUID
    let profileUUID: UUID?
    let numericUserID: Int?

    var planOwnerCandidates: [UUID] {
        var values: [UUID] = []
        if let profileUUID, profileUUID != authUserID { values.append(profileUUID) }
        values.append(authUserID)
        return values
    }

    func profileReference(fallback: UUID) -> DBProfileReference {
        if let numericUserID { return .numeric(numericUserID) }
        return .uuid(profileUUID ?? fallback)
    }

    func planWriteProfileReference(fallback: UUID) -> DBProfileReference {
        .uuid(profileUUID ?? fallback)
    }
}

private struct DBPlanIDRow: Decodable, Sendable {
    let id: UUID
}

private struct DBProfileIdentity: Decodable, Sendable {
    let profileUUID: UUID?
    let numericUserID: Int?
    let authUserID: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case authUserID = "auth_user_id"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let uuid = try? c.decode(UUID.self, forKey: .id) {
            profileUUID = uuid
            numericUserID = nil
        } else if let int = try? c.decode(Int.self, forKey: .id) {
            profileUUID = nil
            numericUserID = int
        } else if let string = try? c.decode(String.self, forKey: .id), let uuid = UUID(uuidString: string) {
            profileUUID = uuid
            numericUserID = nil
        } else if let string = try? c.decode(String.self, forKey: .id), let int = Int(string) {
            profileUUID = nil
            numericUserID = int
        } else {
            profileUUID = nil
            numericUserID = nil
        }
        authUserID = try? c.decodeIfPresent(UUID.self, forKey: .authUserID)
    }
}

extension DBWorkout {
    var scheduledDateAsDate: Date? {
        ISO8601DateFormatter.shortDate.date(from: scheduledDate)
    }
}

extension DBPlan {
    var startDateAsDate: Date? {
        ISO8601DateFormatter.shortDate.date(from: startDate)
    }
}

extension Array where Element == DBWorkout {
    func primaryWorkoutPerDay() -> [DBWorkout] {
        let grouped = Dictionary(grouping: self, by: \.scheduledDate)
        return grouped.values.compactMap { workouts in
            workouts.sorted { lhs, rhs in
                if lhs.completed != rhs.completed { return !lhs.completed }
                return lhs.priorityScore > rhs.priorityScore
            }.first
        }
        .sorted { ($0.scheduledDateAsDate ?? .distantFuture) < ($1.scheduledDateAsDate ?? .distantFuture) }
    }
}

private extension DBWorkout {
    var priorityScore: Int {
        switch workoutKind {
        case .long: 8
        case .intervals, .tempo, .hills: 7
        case .race: 6
        case .easy, .parkrun: 5
        case .recovery: 3
        case .strength: 2
        }
    }
}

extension ISO8601DateFormatter {
    static let shortDate: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withFullDate]
        f.timeZone = .current
        return f
    }()
}

// MARK: - Repository

final class TrainingPlanRepository {
    private let supabase = SupabaseManager.client
    private var activePlanCache: [UUID: (plan: ActivePlan?, expiry: Date, isSavedCopy: Bool)] = [:]
    private static let activePlanCacheTTL: TimeInterval = 30
    private static let profileDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    func identity(authUserID: UUID) async -> RunSmartIdentity {
        do {
            let rows: [DBProfileIdentity] = try await supabase
                .from("profiles")
                .select("id,auth_user_id")
                .eq("auth_user_id", value: authUserID.uuidString)
                .limit(1)
                .execute()
                .value

            let row = rows.first
            let canonicalPlanOwner = row?.profileUUID ?? row?.authUserID
            let identity = RunSmartIdentity(
                authUserID: authUserID,
                profileUUID: canonicalPlanOwner,
                numericUserID: row?.numericUserID
            )
            print("[TrainingPlanRepo] identity auth=\(authUserID) profileUUID=\(identity.profileUUID?.uuidString ?? "nil") numericUserID=\(identity.numericUserID.map(String.init) ?? "nil")")
            return identity
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] identity error:", error)
            }
            return RunSmartIdentity(authUserID: authUserID, profileUUID: nil, numericUserID: nil)
        }
    }

    func invalidateActivePlanCache(authUserID: UUID? = nil) {
        if let authUserID {
            activePlanCache.removeValue(forKey: authUserID)
        } else {
            activePlanCache.removeAll()
        }
    }

    /// The active plan, or the copy this phone saved when the server does not answer.
    /// Work that must know the server's plan now, or try again later, passes `acceptsSavedCopy: false`.
    func activePlan(authUserID: UUID, acceptsSavedCopy: Bool = true) async -> ActivePlan? {
        if let cached = activePlanCache[authUserID], Date() < cached.expiry, acceptsSavedCopy || !cached.isSavedCopy {
            return cached.plan
        }

        let store = RunSmartLocalStore.shared
        guard acceptsSavedCopy else {
            guard let fetched = await resolveActivePlan(authUserID: authUserID) else { return nil }
            store.saveActivePlan(fetched, for: authUserID)
            remember(fetched, authUserID: authUserID, isSavedCopy: false)
            return fetched
        }
        var isFromServer = false
        let resolved = await Self.planUsingSavedCopy(
            authUserID: authUserID, isOffline: RunSmartConnection.isOffline, store: store,
            fetch: {
                let fetched = await self.resolveActivePlan(authUserID: authUserID)
                isFromServer = fetched != nil
                return fetched
            },
            presence: { await self.activePlanPresence(authUserID: authUserID) }
        )
        remember(resolved, authUserID: authUserID, isSavedCopy: resolved != nil && !isFromServer)
        return resolved
    }

    /// Offline: the saved plan, without a request. A failed read also gives the saved plan, unless
    /// the server confirms this account has no active plan.
    static func planUsingSavedCopy(
        authUserID: UUID,
        isOffline: Bool,
        store: RunSmartLocalStore,
        fetch: () async -> ActivePlan?,
        presence: () async -> Bool?
    ) async -> ActivePlan? {
        if isOffline { return store.loadActivePlan(for: authUserID) }
        if let fetched = await fetch() {
            store.saveActivePlan(fetched, for: authUserID)
            return fetched
        }
        guard store.loadActivePlan(for: authUserID) != nil else { return nil }
        if await presence() == false {
            store.clearActivePlan(for: authUserID)
            return nil
        }
        return store.loadActivePlan(for: authUserID)
    }

    /// The saved plan's workouts in a date range. Empty when `planID` is not the saved plan.
    static func savedWorkouts(planID: UUID, authUserID: UUID, from startDate: Date, to endDate: Date, store: RunSmartLocalStore) -> [DBWorkout] {
        guard let saved = store.loadActivePlan(for: authUserID), saved.plan.id == planID else { return [] }
        let start = ISO8601DateFormatter.shortDate.string(from: startDate)
        let end = ISO8601DateFormatter.shortDate.string(from: endDate)
        return saved.workouts
            .filter { $0.scheduledDate >= start && $0.scheduledDate <= end }
            .sorted { $0.scheduledDate < $1.scheduledDate }
    }

    /// A new plan was stored: a failed read must not bring the old one back.
    func forgetSavedPlan(authUserID: UUID) {
        invalidateActivePlanCache(authUserID: authUserID)
        RunSmartLocalStore.shared.clearActivePlan(for: authUserID)
    }

    private func remember(_ resolved: ActivePlan?, authUserID: UUID, isSavedCopy: Bool) {
        activePlanCache[authUserID] = (resolved, Date().addingTimeInterval(Self.activePlanCacheTTL), isSavedCopy)
        // C8.5 AC 1: AI requests carry the locked ids (linked athletes only; solo stays `.solo`).
        CoachContextSource.shared.replaceLockedWorkouts(
            resolved?.workouts.filter(\.locked).map(\.id) ?? [],
            ownerID: authUserID
        )
    }

    private func resolveActivePlan(authUserID: UUID) async -> ActivePlan? {
        let resolved = await identity(authUserID: authUserID)

        if let active = await activePlanByAuthUserID(authUserID) {
            print("[TrainingPlanRepo] ✅ found active plan via auth_user_id=\(authUserID)")
            return active
        }

        if resolved.planOwnerCandidates.isEmpty {
            print("[TrainingPlanRepo] ❌ identity unresolved for auth=\(authUserID)")
            return nil
        }

        for ownerID in resolved.planOwnerCandidates {
            if let active = await activePlan(profileID: ownerID) {
                print("[TrainingPlanRepo] ✅ found active plan via UUID profileID=\(ownerID)")
                return active
            }
        }

        print("[TrainingPlanRepo] ❌ no active plan for auth=\(authUserID) tried numeric=\(resolved.numericUserID.map(String.init) ?? "nil") UUIDs=\(resolved.planOwnerCandidates.map(\.uuidString))")
        return nil
    }

    /// A key an active plan row can be stored under. `persistGeneratedPlan`
    /// deactivates plans under these before it inserts a new plan.
    ///
    /// No numeric key: `plans.profile_id` is a uuid column (checked live
    /// 2026-10-29), so filtering it by the bigint `profiles.id` is rejected by
    /// Postgres, which would make every check unknown and hide the card for good.
    enum PlanOwnerKey: Hashable {
        case authUser(UUID)
        case profileUUID(UUID)
    }

    /// Whether the runner has any active plan, or nil when that is not known.
    ///
    /// Unlike ``activePlan(authUserID:)`` this reads no cache and reports every
    /// failure as nil, never as "no plan". A runner whose only plan is a legacy
    /// `profile_id` row would otherwise read as missing after one failed
    /// identity lookup, and "Build my plan" would deactivate that plan.
    func activePlanPresence(authUserID: UUID) async -> Bool? {
        await Self.activePlanPresence(
            authUserID: authUserID,
            resolveIdentity: { try await self.identityRow(authUserID: authUserID) },
            countActivePlans: { try await self.countActivePlans(under: $0) }
        )
    }

    static func activePlanPresence(
        authUserID: UUID,
        resolveIdentity: () async throws -> RunSmartIdentity?,
        countActivePlans: (PlanOwnerKey) async throws -> Int
    ) async -> Bool? {
        do {
            // No profile row means onboarding never finished saving: unknown.
            guard let identity = try await resolveIdentity() else { return nil }
            var keys: [PlanOwnerKey] = [.authUser(authUserID)]
            keys += identity.planOwnerCandidates.map { .profileUUID($0) }
            for key in keys {
                if try await countActivePlans(key) > 0 { return true }
            }
            return false
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] activePlanPresence error:", error)
            }
            return nil
        }
    }

    /// The identity row, throwing instead of falling back like ``identity(authUserID:)``.
    private func identityRow(authUserID: UUID) async throws -> RunSmartIdentity? {
        let rows: [DBProfileIdentity] = try await supabase
            .from("profiles")
            .select("id,auth_user_id")
            .eq("auth_user_id", value: authUserID.uuidString)
            .limit(1)
            .execute()
            .value
        guard let row = rows.first else { return nil }
        return RunSmartIdentity(
            authUserID: authUserID,
            profileUUID: row.profileUUID ?? row.authUserID,
            numericUserID: row.numericUserID
        )
    }

    private func countActivePlans(under key: PlanOwnerKey) async throws -> Int {
        let base = supabase.from("plans").select("id").eq("is_active", value: true)
        let filtered = switch key {
        case .authUser(let id): base.eq("auth_user_id", value: id.uuidString)
        case .profileUUID(let id): base.eq("profile_id", value: id.uuidString)
        }
        let rows: [DBPlanIDRow] = try await filtered.limit(1).execute().value
        return rows.count
    }

    func activePlanByAuthUserID(_ authUserID: UUID) async -> ActivePlan? {
        do {
            let plans: [DBPlan] = try await supabase
                .from("plans")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .eq("is_active", value: true)
                .limit(1)
                .execute()
                .value

            print("[TrainingPlanRepo] activePlan authUserID=\(authUserID) plans=\(plans.count)")
            guard let plan = plans.first else { return nil }

            let workouts: [DBWorkout] = try await supabase
                .from("workouts")
                .select()
                .eq("plan_id", value: plan.id.uuidString)
                .order("scheduled_date")
                .execute()
                .value

            print("[TrainingPlanRepo] activePlan auth planID=\(plan.id) workouts=\(workouts.count)")
            return ActivePlan(plan: plan, workouts: workouts)
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] activePlan auth error:", error)
            }
            return nil
        }
    }

    func activePlanByNumericProfile(numericProfileID: Int) async -> ActivePlan? {
        do {
            let plans: [DBPlan] = try await supabase
                .from("plans")
                .select()
                .eq("profile_id", value: numericProfileID)
                .eq("is_active", value: true)
                .limit(1)
                .execute()
                .value

            print("[TrainingPlanRepo] activePlan numeric profileID=\(numericProfileID) plans=\(plans.count)")
            guard let plan = plans.first else { return nil }

            let workouts: [DBWorkout] = try await supabase
                .from("workouts")
                .select()
                .eq("plan_id", value: plan.id.uuidString)
                .order("scheduled_date")
                .execute()
                .value

            print("[TrainingPlanRepo] activePlan numeric planID=\(plan.id) workouts=\(workouts.count)")
            return ActivePlan(plan: plan, workouts: workouts)
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] activePlan numeric error:", error)
            }
            return nil
        }
    }

    func activePlan(profileID: UUID) async -> ActivePlan? {
        do {
            let plans: [DBPlan] = try await supabase
                .from("plans")
                .select()
                .eq("profile_id", value: profileID.uuidString)
                .eq("is_active", value: true)
                .limit(1)
                .execute()
                .value

            print("[TrainingPlanRepo] activePlan UUID profileID=\(profileID) plans=\(plans.count)")
            guard let plan = plans.first else { return nil }

            let workouts: [DBWorkout] = try await supabase
                .from("workouts")
                .select()
                .eq("plan_id", value: plan.id.uuidString)
                .order("scheduled_date")
                .execute()
                .value

            print("[TrainingPlanRepo] activePlan planID=\(plan.id) workouts=\(workouts.count)")
            return ActivePlan(plan: plan, workouts: workouts)
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] activePlan UUID error:", error)
            }
            return nil
        }
    }
    func planWorkouts(authUserID: UUID, from startDate: Date, to endDate: Date) async -> [DBWorkout] {
        guard let plan = await activePlan(authUserID: authUserID) else { return [] }
        return await workouts(planID: plan.plan.id, authUserID: authUserID, from: startDate, to: endDate)
    }

    private func workouts(planID: UUID, authUserID: UUID, from startDate: Date, to endDate: Date) async -> [DBWorkout] {
        func saved() -> [DBWorkout] {
            Self.savedWorkouts(planID: planID, authUserID: authUserID, from: startDate, to: endDate, store: .shared)
        }
        if RunSmartConnection.isOffline { return saved() }
        do {
            let startStr = ISO8601DateFormatter.shortDate.string(from: startDate)
            let endStr = ISO8601DateFormatter.shortDate.string(from: endDate)

            let workouts: [DBWorkout] = try await supabase
                .from("workouts")
                .select()
                .eq("plan_id", value: planID.uuidString)
                .gte("scheduled_date", value: startStr)
                .lte("scheduled_date", value: endStr)
                .order("scheduled_date")
                .execute()
                .value

            return workouts
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] planWorkouts error:", error)
            }
            return saved()
        }
    }

    func saveTrainingGoal(authUserID: UUID, request: TrainingGoalRequest) async -> Bool {
        do {
            let update = DBProfileGoalUpdate(
                name: request.displayName,
                goal: request.supabaseGoal,
                experience: request.supabaseExperience,
                age: request.age,
                averageWeeklyDistanceKm: request.averageWeeklyDistanceKm,
                trainingDataSource: request.trainingDataSource?.rawValue,
                trainingDataUpdatedAt: request.averageWeeklyDistanceKm.map { _ in Self.profileDateFormatter.string(from: Date()) },
                preferredTimes: request.preferredDays,
                daysPerWeek: request.weeklyRunDays,
                coachingStyle: request.supabaseCoachingStyle,
                onboardingComplete: true
            )

            try await supabase
                .from("profiles")
                .update(update)
                .eq("auth_user_id", value: authUserID.uuidString)
                .execute()
            return true
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] saveTrainingGoal rich update error:", error)
            }
            do {
                try await supabase
                    .from("profiles")
                    .update(DBProfileGoalUpdateLegacy(
                        name: request.displayName,
                        goal: request.supabaseGoal,
                        experience: request.supabaseExperience,
                        preferredTimes: request.preferredDays,
                        daysPerWeek: request.weeklyRunDays,
                        coachingStyle: request.supabaseCoachingStyle,
                        onboardingComplete: true
                    ))
                    .eq("auth_user_id", value: authUserID.uuidString)
                    .execute()
                return true
            } catch {
                if !(error is CancellationError) {
                    print("[TrainingPlanRepo] saveTrainingGoal legacy update error:", error)
                }
                return false
            }
        }
    }

    /// `startDate` defaults to now. A group-plan join passes the race date minus
    /// 16 weeks when the race is further out than the generator's cap, so the
    /// saved plan covers the final 16 weeks. Every other caller keeps today.
    ///
    /// C8.5: returns nil on success, else why it failed. A coach-published plan is never
    /// replaced (`.planLockedByCoach`, P5 block). A linked athlete, or any plan with locked
    /// future rows, goes through `athlete_replace_training_plan` with
    /// `acknowledgedReplacedCount`, the number of coach workouts the athlete agreed to
    /// replace. C7.9 adds the warning that sets it; until then nil sends 0, so a plan with
    /// locked future rows is refused (`.coachWorkoutsPresent`) instead of replaced.
    func persistGeneratedPlan(
        authUserID: UUID,
        request: TrainingGoalRequest,
        generated: RunSmartDTO.GeneratedPlan,
        startDate: Date = Date(),
        acknowledgedReplacedCount: Int? = nil
    ) async -> PlanGenerationFailureReason? {
        let resolved = await identity(authUserID: authUserID)
        let profileID = resolved.planWriteProfileReference(fallback: authUserID)
        print("[TrainingPlanRepo] persistGeneratedPlan using profileID=\(profileID.debugValue)")

        do {
            let totalWeeks = max(1, min(16, generated.totalWeeks))
            let endDate = Calendar.current.date(byAdding: .day, value: totalWeeks * 7, to: startDate) ?? request.targetDate
            let planInsert = DBPlanInsert(
                profileID: profileID,
                authUserID: authUserID.uuidString,
                title: generated.title,
                description: generated.description,
                startDate: ISO8601DateFormatter.shortDate.string(from: startDate),
                endDate: ISO8601DateFormatter.shortDate.string(from: endDate),
                totalWeeks: totalWeeks,
                isActive: true,
                planType: "basic",
                trainingDaysPerWeek: request.weeklyRunDays,
                targetDistance: generated.targetDistance,
                targetTime: generated.targetTime,
                peakWeeklyVolume: generated.peakWeeklyVolume
            )

            func workoutInserts(planID: String?) -> [DBWorkoutInsert] {
                generated.workouts.map {
                    DBWorkoutInsert(
                        planID: planID,
                        authUserID: authUserID.uuidString,
                        week: $0.week,
                        day: $0.day,
                        type: $0.type,
                        distance: $0.distance,
                        duration: $0.duration,
                        pace: $0.pace,
                        completed: false,
                        scheduledDate: scheduledDate(startDate: startDate, week: $0.week, day: $0.day),
                        notes: $0.notes,
                        workoutStructure: $0.workoutStructure,
                        intensity: $0.intensity,
                        trainingPhase: $0.trainingPhase
                    )
                }
            }

            if let athleteID = request.groupPlanAthleteID {
                guard athleteID == authUserID, supabase.auth.currentUser?.id == athleteID,
                      !generated.workouts.isEmpty else { return .persistFailed }
                let params = GroupPlanReplacementParams(
                    athleteID: athleteID,
                    plan: planInsert,
                    workouts: workoutInserts(planID: nil)
                )
                try await supabase.rpc("replace_group_training_plan", params: params).execute()
                return nil
            }

            // C8.5 AC 7: read the current plan fresh, not from the 30 s cache.
            invalidateActivePlanCache(authUserID: authUserID)
            let current = await activePlan(authUserID: authUserID)
            if current?.plan.isCoachPublished == true {
                CoachLockNotices.post(.planLocked)
                return .planLockedByCoach
            }
            let lockedFuture = CoachLockRules.lockedFutureCount(current?.workouts ?? [])
            let linked = CoachContextSource.shared.context(for: authUserID).linkActive
            if (linked || lockedFuture > 0), !generated.workouts.isEmpty,
               supabase.auth.currentUser?.id == authUserID {
                let params = AthleteReplacePlanParams(
                    athleteID: authUserID,
                    plan: planInsert,
                    workouts: workoutInserts(planID: nil),
                    acknowledgedReplacedCount: acknowledgedReplacedCount ?? 0
                )
                do {
                    try await supabase.rpc("athlete_replace_training_plan", params: params).execute()
                    print("[TrainingPlanRepo] ✅ replaced plan via athlete_replace_training_plan workouts=\(generated.workouts.count)")
                    return nil
                } catch where CoachLockError.isMissingFunction(error) && lockedFuture == 0 {
                    // Batch C is not applied yet: the direct path below behaves as before.
                    print("[TrainingPlanRepo] athlete_replace_training_plan unavailable, using direct replace")
                }
            }

            try await supabase
                .from("plans")
                .update(DBPlanActiveUpdate(isActive: false))
                .eq("auth_user_id", value: authUserID.uuidString)
                .eq("is_active", value: true)
                .execute()

            switch profileID {
            case .numeric(let value):
                try await supabase
                    .from("plans")
                    .update(DBPlanActiveUpdate(isActive: false))
                    .eq("profile_id", value: value)
                    .eq("is_active", value: true)
                    .execute()
            case .uuid(let value):
                try await supabase
                    .from("plans")
                    .update(DBPlanActiveUpdate(isActive: false))
                    .eq("profile_id", value: value.uuidString)
                    .eq("is_active", value: true)
                    .execute()
            case .string(let value):
                try await supabase
                    .from("plans")
                    .update(DBPlanActiveUpdate(isActive: false))
                    .eq("profile_id", value: value)
                    .eq("is_active", value: true)
                    .execute()
            }

            let planRows: [DBPlan] = try await supabase
                .from("plans")
                .insert(planInsert)
                .select()
                .execute()
                .value

            guard let plan = planRows.first else {
                print("[TrainingPlanRepo] ❌ persistGeneratedPlan failed: no plan returned after insert")
                return .persistFailed
            }

            let workouts = workoutInserts(planID: plan.id.uuidString)
            if !workouts.isEmpty {
                try await supabase
                    .from("workouts")
                    .insert(workouts)
                    .execute()
            }

            print("[TrainingPlanRepo] ✅ persisted generated plan=\(plan.id) workouts=\(workouts.count) profileID=\(profileID.debugValue)")
            return nil
        } catch {
            if error is CancellationError { return .cancelled }
            print("[TrainingPlanRepo] ❌ persistGeneratedPlan error:", error)
            switch CoachLockNotices.postIfLock(error) {
            case .planLockedByCoach: return .planLockedByCoach
            case .coachWorkoutsPresent, .countChanged: return .coachWorkoutsPresent
            default: return .persistFailed
            }
        }
    }

    /// The plan a suggested run is saved to. Never judged from the saved copy, and a plan is only
    /// created when the server confirms there is none: a failed read must not replace a real plan.
    static func planForSuggestion(
        activePlan: (_ acceptsSavedCopy: Bool) async -> ActivePlan?,
        presence: () async -> Bool?,
        create: () async -> ActivePlan?
    ) async -> ActivePlan? {
        if let active = await activePlan(false) { return active }
        return await presence() == false ? await create() : nil
    }

    func saveSuggestedWorkout(authUserID: UUID, suggestion: StructuredNextWorkout, report: RunReportDetail) async -> Bool {
        guard !Self.suggestedWorkoutNeedsReview(suggestion) else {
            print("[TrainingPlanRepo] saveSuggestedWorkout needs review: missing distance")
            return false
        }

        // Read fresh: the 30 s plan cache can predate a run that was just added.
        invalidateActivePlanCache(authUserID: authUserID)
        defer { invalidateActivePlanCache(authUserID: authUserID) }
        let active = await Self.planForSuggestion(
            activePlan: { await self.activePlan(authUserID: authUserID, acceptsSavedCopy: $0) },
            presence: { await self.activePlanPresence(authUserID: authUserID) },
            create: { await self.createRecommendationPlan(authUserID: authUserID, suggestion: suggestion, report: report) }
        )

        guard let active else {
            print("[TrainingPlanRepo] saveSuggestedWorkout failed: no active plan")
            return false
        }

        let targetDate = Self.suggestedWorkoutDate(for: suggestion)
        let day = Self.dayLabel(for: targetDate)
        let planStart = active.plan.startDateAsDate ?? Date()
        let week = max(1, Calendar.current.dateComponents([.weekOfYear], from: planStart, to: targetDate).weekOfYear.map { $0 + 1 } ?? 1)
        let type = Self.suggestedWorkoutType(title: suggestion.title)
        let distance = Self.distanceKm(from: suggestion.distance) ?? Self.distanceKm(from: suggestion.title) ?? 0
        let scheduledDate = ISO8601DateFormatter.shortDate.string(from: targetDate)
        guard !Self.planAlreadyHas(date: scheduledDate, type: type, distance: distance, in: active.workouts) else {
            print("[TrainingPlanRepo] suggested workout is already in plan=\(active.plan.id) date=\(scheduledDate)")
            return true
        }
        let notes = [suggestion.displayNotes, suggestion.target, "Suggested from \(report.title) on \(report.dateLabel)"]
            .compactMap { value -> String? in
                guard let value, !value.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
                return value
            }
            .joined(separator: "\n")

        let insert = DBWorkoutInsert(
            planID: active.plan.id.uuidString,
            authUserID: authUserID.uuidString,
            week: week,
            day: day,
            type: type,
            distance: distance,
            duration: Self.durationMinutes(from: suggestion),
            pace: Self.paceSecondsPerKm(from: suggestion.target),
            completed: false,
            scheduledDate: scheduledDate,
            notes: notes.isEmpty ? nil : notes,
            workoutStructure: suggestion.displayNotes,
            intensity: suggestion.target,
            trainingPhase: Self.suggestedWorkoutTrainingPhase
        )

        do {
            try await supabase
                .from("workouts")
                .insert(insert)
                .execute()
            print("[TrainingPlanRepo] ✅ saved suggested workout plan=\(active.plan.id) date=\(insert.scheduledDate) type=\(type)")
            return true
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] saveSuggestedWorkout error:", error)
            }
            return false
        }
    }

    /// P4.6 "Plan a workout" for Me: one row in the runner's own active plan. Never creates a plan.
    /// A rest row the runner owns is filled in place; any other row on that day refuses.
    /// The check and the write run in `athlete_add_own_workout`
    /// (supabase/migrations/20261207120000_athlete_add_own_workout.sql), which shares the coach
    /// plan-day lock, so a coach adding to the same day at the same moment cannot make a second
    /// workout. Until that function is applied (PGRST202) the client path below runs as before.
    func addOwnWorkout(authUserID: UUID, draft: CoachWorkoutDraft, calendar: Calendar) async -> OwnWorkoutSaveResult {
        invalidateActivePlanCache(authUserID: authUserID)
        guard let active = await activePlan(authUserID: authUserID) else {
            return await activePlanPresence(authUserID: authUserID) == false ? .noPlan : .failed
        }
        defer { invalidateActivePlanCache(authUserID: authUserID) }
        let params = draft.params(athleteID: authUserID, workoutID: UUID(), calendar: calendar)

        do {
            let status: String = try await supabase
                .rpc(Self.ownWorkoutRPC, params: AthleteAddOwnWorkoutParams(planID: active.plan.id, create: params))
                .execute()
                .value
            print("[TrainingPlanRepo] \(Self.ownWorkoutRPC) plan=\(active.plan.id) date=\(params.p_date) -> \(status)")
            return Self.ownWorkoutResult(status: status)
        } catch where Self.ownWorkoutUsesClientPath(after: error) {
            print("[TrainingPlanRepo] \(Self.ownWorkoutRPC) unavailable, using the client path")
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] \(Self.ownWorkoutRPC) error:", error)
            }
            return .failed
        }

        let slot = Self.ownWorkoutSlot(active.workouts.filter { $0.scheduledDate == params.p_date })
        if slot == .taken { return .dayTaken }

        do {
            if case .fillRest(let restID) = slot {
                // Only while the row is still rest. A coach lock keeps the planned fields without an
                // error, so the returned row must carry the new type.
                let filled: [DBWorkout] = try await supabase
                    .from("workouts")
                    .update(DBOwnWorkoutFill(type: params.p_type, distance: params.p_distance, duration: params.p_duration,
                                             pace: params.p_pace, notes: params.p_notes))
                    .eq("id", value: restID.uuidString)
                    .eq("type", value: "rest")
                    .eq("completed", value: false)
                    .select()
                    .execute()
                    .value
                guard Self.fillApplied(filled, type: params.p_type) else { return .dayTaken }
            } else {
                let planStart = active.plan.startDateAsDate ?? draft.date
                let week = max(1, (calendar.dateComponents([.weekOfYear], from: planStart, to: draft.date).weekOfYear ?? 0) + 1)
                try await supabase
                    .from("workouts")
                    .insert(DBWorkoutInsert(
                        planID: active.plan.id.uuidString, authUserID: authUserID.uuidString, week: week,
                        day: Self.dayLabel(for: draft.date), type: params.p_type, distance: params.p_distance,
                        duration: params.p_duration, pace: params.p_pace, completed: false, scheduledDate: params.p_date,
                        notes: params.p_notes, workoutStructure: nil, intensity: nil, trainingPhase: nil
                    ))
                    .execute()
            }
            print("[TrainingPlanRepo] ✅ added own workout plan=\(active.plan.id) date=\(params.p_date) type=\(params.p_type)")
            return .saved
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] addOwnWorkout error:", error)
            }
            return .failed
        }
    }

    enum OwnWorkoutSlot: Equatable {
        case new
        case fillRest(UUID)
        case taken
    }

    /// The day's rows decide: empty is a new row; one unlocked, not-completed rest row is filled
    /// (the run matcher can complete a rest row; filling it would show the new workout as already
    /// run); anything else is taken. Same rules as `athlete_add_own_workout`.
    static func ownWorkoutSlot(_ sameDay: [DBWorkout]) -> OwnWorkoutSlot {
        guard let first = sameDay.first else { return .new }
        if sameDay.count == 1, first.type == "rest", !first.locked, !first.completed { return .fillRest(first.id) }
        return .taken
    }

    /// The conditional fill changed exactly one row, and no coach lock kept its old type.
    static func fillApplied(_ returned: [DBWorkout], type: String) -> Bool {
        returned.count == 1 && returned[0].type == type
    }

    static let ownWorkoutRPC = "athlete_add_own_workout"

    /// The RPC's status text. `not_owner` cannot happen for the caller's own active plan, so it
    /// is a failure, as is any text this build does not know.
    static func ownWorkoutResult(status: String) -> OwnWorkoutSaveResult {
        switch status {
        case "saved": .saved
        case "date_taken": .dayTaken
        case "no_plan": .noPlan
        default: .failed
        }
    }

    /// Only "function not found" (the migration is not applied) falls back to the client path.
    /// Every other error is reported, never retried through the non-atomic path.
    static func ownWorkoutUsesClientPath(after error: Error) -> Bool {
        CoachLockError.isMissingFunction(error)
    }

    private func createRecommendationPlan(authUserID: UUID, suggestion: StructuredNextWorkout, report: RunReportDetail) async -> ActivePlan? {
        let resolved = await identity(authUserID: authUserID)
        let today = Calendar.current.startOfDay(for: Date())
        let targetDate = Self.suggestedWorkoutDate(for: suggestion)
        let endDate = Calendar.current.date(byAdding: .day, value: 28, to: max(today, targetDate)) ?? targetDate
        let profileReferences = Self.uniqueProfileReferences([
            resolved.planWriteProfileReference(fallback: authUserID),
            resolved.profileReference(fallback: authUserID)
        ])

        for profileID in profileReferences {
            do {
                let planRows: [DBPlan] = try await supabase
                    .from("plans")
                    .insert(DBPlanInsert(
                        profileID: profileID,
                        authUserID: authUserID.uuidString,
                        title: "CoachRunner Recommendations",
                        description: "Auto-created so coach-recommended workouts from run reports can be saved.",
                        startDate: ISO8601DateFormatter.shortDate.string(from: today),
                        endDate: ISO8601DateFormatter.shortDate.string(from: endDate),
                        totalWeeks: 4,
                        isActive: true,
                        planType: Self.recommendationFallbackPlanType,
                        trainingDaysPerWeek: 3,
                        targetDistance: Self.distanceKm(from: suggestion.distance) ?? Self.distanceKm(from: suggestion.title),
                        targetTime: nil,
                        peakWeeklyVolume: nil
                    ))
                    .select()
                    .execute()
                    .value

                if let plan = planRows.first {
                    print("[TrainingPlanRepo] ✅ created recommendation plan=\(plan.id) from report=\(report.id)")
                    return ActivePlan(plan: plan, workouts: [])
                }
            } catch {
                if !(error is CancellationError) {
                    print("[TrainingPlanRepo] createRecommendationPlan error profileID=\(profileID.debugValue):", error)
                }
            }
        }

        return nil
    }

    func completeBestMatchingWorkout(authUserID: UUID, for run: RecordedRun) async -> WorkoutSummary? {
        let lastKnownPlan = activePlanCache[authUserID]?.plan
        invalidateActivePlanCache(authUserID: authUserID)
        guard let active = await activePlan(authUserID: authUserID) ?? lastKnownPlan else {
            // Preserve a known target if the network failed before the plan
            // could load. The RPC still requires an owned, active workout.
            if run.healthPlanLookupFailed != true, let workoutID = run.plannedWorkoutID {
                _ = await submitRunCompletion(run, workoutID: workoutID, authUserID: authUserID)
            }
            return nil
        }
        let candidates = active.workouts
            .filter { !$0.completed }
            .map { $0.toWorkoutSummary() }

        guard let match = Self.bestWorkoutMatch(for: run, in: candidates) else { return nil }
        return await completeAndLink(run: run, workout: match, authUserID: authUserID)
    }

    /// Match the new activities against a single plan snapshot before any can reserve a workout.
    func completeMatchingWorkouts(authUserID: UUID, for runs: [RecordedRun]) async -> [RunSourceKey: WorkoutSummary] {
        guard !runs.isEmpty else { return [:] }
        let lastKnownPlan = activePlanCache[authUserID]?.plan
        invalidateActivePlanCache(authUserID: authUserID)
        guard let active = await activePlan(authUserID: authUserID) ?? lastKnownPlan else {
            var selected = Set<UUID>()
            for run in runs where run.healthPlanLookupFailed != true {
                if let workoutID = run.plannedWorkoutID, selected.insert(workoutID).inserted {
                    _ = await submitRunCompletion(run, workoutID: workoutID, authUserID: authUserID)
                }
            }
            return [:]
        }
        let pairs = Self.assignRuns(runs, to: active.workouts.map { $0.toWorkoutSummary() })
        var completed: [RunSourceKey: WorkoutSummary] = [:]
        for (run, workout) in pairs {
            if let saved = await completeAndLink(run: run, workout: workout, authUserID: authUserID) {
                completed[run.runSourceKey] = saved
            }
        }
        return completed
    }

    private func completeAndLink(run: RecordedRun, workout match: WorkoutSummary, authUserID: UUID) async -> WorkoutSummary? {
        guard await submitRunCompletion(run, workoutID: match.id, authUserID: authUserID) else { return nil }
        var completed = match
        completed.isComplete = true
        return completed
    }

    private func submitRunCompletion(_ run: RecordedRun, workoutID: UUID, authUserID: UUID) async -> Bool {
        let outbox = RunWorkoutLinkOutbox.shared
        let record = outbox.enqueue(authUserID: authUserID, key: run.runSourceKey, workoutID: workoutID, payload: DBWorkoutCompletionUpdate(run: run))
        guard record.workoutID == workoutID,
              await outbox.attempt(record, send: sendRunWorkoutCompletion)?.didComplete == true else { return false }
        invalidateActivePlanCache(authUserID: authUserID)
        return true
    }

    private func sendRunWorkoutCompletion(_ record: PendingRunLink) async throws -> RunWorkoutLinkResult {
        guard supabase.auth.currentUser?.id == record.authUserID else { throw CancellationError() }
        let response: RunWorkoutLinkResult = try await supabase
            .rpc("complete_run_workout", params: CompleteRunWorkoutParams(record: record))
            .execute().value
        guard supabase.auth.currentUser?.id == record.authUserID else { throw CancellationError() }
        return response
    }

    func retryPendingRunLinks(
        authUserID: UUID,
        isHidden: (RunSourceKey) -> Bool,
        restoreRun: (RunSourceKey) async -> Bool
    ) async -> [UUID] {
        let completed = await RunWorkoutLinkOutbox.shared.retryPending(
            authUserID: authUserID, isHidden: isHidden, restoreRun: restoreRun, send: sendRunWorkoutCompletion
        )
        if !completed.isEmpty { invalidateActivePlanCache(authUserID: authUserID) }
        return completed
    }

    /// Finish known links to incomplete active workouts, then match recent unlinked runs.
    /// Known links are exact and have no age cutoff. Local data can refine their actuals, not their target.
    func backfillRunWorkoutLinks(authUserID: UUID, localRuns: [RecordedRun], isHidden: @escaping (RecordedRun) -> Bool, dryRun: Bool) async {
        _ = await RunWorkoutBackfill.runOnce(
            userID: authUserID,
            dryRun: dryRun,
            loadRuns: { await self.unlinkedSyncedRuns(authUserID: authUserID, localRuns: localRuns, isHidden: isHidden) },
            loadWorkouts: {
                self.invalidateActivePlanCache(authUserID: authUserID)
                guard let active = await self.activePlan(authUserID: authUserID, acceptsSavedCopy: false) else { return nil }
                return active.workouts.filter { !$0.completed }.map { $0.toWorkoutSummary() }
            },
            loadLinkedRuns: { workouts in
                await self.incompleteLinkedRuns(
                    authUserID: authUserID, workoutIDs: workouts.map(\.id), localRuns: localRuns, isHidden: isHidden
                )
            },
            apply: { run, workout in
                await self.completeAndLink(run: run, workout: workout, authUserID: authUserID) != nil
            }
        )
    }

    private func incompleteLinkedRuns(
        authUserID: UUID, workoutIDs: [UUID], localRuns: [RecordedRun], isHidden: (RecordedRun) -> Bool
    ) async -> [RunWorkoutBackfillIncumbent]? {
        var rows: [DBRunBackfillRow] = []
        // Limit each request's URL length. The unique index bounds results to one run per workout.
        let chunkSize = 50
        do {
            for start in stride(from: 0, to: workoutIDs.count, by: chunkSize) {
                let batch = workoutIDs[start..<min(start + chunkSize, workoutIDs.count)]
                let page: [DBRunBackfillRow] = try await supabase
                    .from("runs")
                    .select("workout_id,source_provider,source_activity_id,completed_at,distance,duration,pace,heart_rate")
                    .eq("auth_user_id", value: authUserID.uuidString)
                    .in("workout_id", values: batch.map(\.uuidString))
                    .execute().value
                rows.append(contentsOf: page)
            }
            return DBRunBackfillRow.incumbents(from: rows, localRuns: localRuns, isHidden: isHidden)
        } catch {
            if !(error is CancellationError) { print("[TrainingPlanRepo] backfill linked runs read error:", error) }
            return nil
        }
    }

    /// Nil when the read failed, so the backfill stays pending instead of counting an empty list.
    private func unlinkedSyncedRuns(authUserID: UUID, localRuns: [RecordedRun], isHidden: (RecordedRun) -> Bool) async -> [RecordedRun]? {
        let since = Calendar.current.date(byAdding: .day, value: -RunWorkoutBackfill.lookbackDays, to: Date()) ?? Date()
        do {
            let rows: [DBRunBackfillRow] = try await supabase
                .from("runs")
                .select("source_provider,source_activity_id,completed_at,distance,duration,heart_rate")
                .eq("auth_user_id", value: authUserID.uuidString)
                .is("workout_id", value: nil)
                .gte("completed_at", value: ISO8601DateFormatter.internet.string(from: since))
                .order("completed_at", ascending: true)
                .execute()
                .value
            return DBRunBackfillRow.matchableRuns(from: rows, localRuns: localRuns, isHidden: isHidden)
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] backfill runs read error:", error)
            }
            return nil
        }
    }

    func amendWorkout(workoutID: UUID, patch: WorkoutPatch) async -> Bool {
        // C8.5: M6a keeps a locked row's planned fields without an error, so check
        // first and tell the athlete instead of reporting a save that did nothing.
        if let row = await workout(id: workoutID), row.locked {
            CoachLockNotices.post(.workoutLocked)
            return false
        }
        do {
            try await supabase
                .from("workouts")
                .update(DBWorkoutUpdate(patch: patch))
                .eq("id", value: workoutID.uuidString)
                .execute()
            return true
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] amendWorkout error:", error)
                CoachLockNotices.postIfLock(error)
            }
            return false
        }
    }

    func moveWorkout(workoutID: UUID, to date: Date) async -> Bool {
        await amendWorkout(workoutID: workoutID, patch: WorkoutPatch(scheduledDate: date))
    }

    func pushWorkoutTomorrow(workoutID: UUID) async -> Bool {
        guard let workout = await workout(id: workoutID) else {
            print("[TrainingPlanRepo] pushWorkoutTomorrow failed: workout not found \(workoutID)")
            return false
        }
        if workout.locked {
            CoachLockNotices.post(.workoutLocked)
            return false
        }

        let calendar = Calendar.current
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: calendar.startOfDay(for: Date())) ?? Date()
        let targetDate = ISO8601DateFormatter.shortDate.string(from: tomorrow)

        do {
            let conflicts: [DBWorkout] = try await supabase
                .from("workouts")
                .select()
                .eq("plan_id", value: workout.planId.uuidString)
                .eq("scheduled_date", value: targetDate)
                .eq("completed", value: false)
                .execute()
                .value

            // C8.5: a coach workout tomorrow can't be pushed aside (founder decision
            // 2026-11-27: a move onto a day that already has a workout is blocked).
            // The cascade below also checks the day after. Batch C not applied: `locked` decodes false.
            if conflicts.contains(where: { $0.id != workoutID && $0.locked }) {
                CoachLockNotices.post(.dateTaken)
                return false
            }
            if let conflict = conflicts.first(where: { $0.id != workoutID }) {
                let nextDay = calendar.date(byAdding: .day, value: 1, to: tomorrow) ?? tomorrow
                // C8.5: the cascade must not land on a coach-set day either.
                let nextDayRows: [DBWorkout] = try await supabase
                    .from("workouts")
                    .select()
                    .eq("plan_id", value: workout.planId.uuidString)
                    .eq("scheduled_date", value: ISO8601DateFormatter.shortDate.string(from: nextDay))
                    .execute()
                    .value
                if nextDayRows.contains(where: { $0.locked }) {
                    CoachLockNotices.post(.dateTaken)
                    return false
                }
                _ = await moveWorkout(workoutID: conflict.id, to: nextDay)
                print("[TrainingPlanRepo] pushWorkoutTomorrow cascaded conflict=\(conflict.id)")
            }

            return await moveWorkout(workoutID: workoutID, to: tomorrow)
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] pushWorkoutTomorrow error:", error)
            }
            return false
        }
    }

    func removeWorkout(workoutID: UUID) async -> Bool {
        do {
            try await supabase
                .from("workouts")
                .delete()
                .eq("id", value: workoutID.uuidString)
                .execute()
            return true
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] removeWorkout error:", error)
                CoachLockNotices.postIfLock(error)
            }
            return false
        }
    }

    func applyFlexWeek(authUserID: UUID, outcome: FlexWeekOutcome) async -> Bool {
        guard let active = await activePlan(authUserID: authUserID, acceptsSavedCopy: false) else {
            print("[TrainingPlanRepo] applyFlexWeek failed: no active plan")
            return false
        }

        let planID = active.plan.id
        let hash = outcome.applicationHash
        if FlexWeekAppliedHash.isApplied(hash: hash, planID: planID) {
            print("[TrainingPlanRepo] applyFlexWeek skipped: already applied hash=\(hash.prefix(8))")
            return true
        }

        let originalByID = Dictionary(uniqueKeysWithValues: active.workouts.map { ($0.id, $0) })
        let changeByWorkoutID = Dictionary(uniqueKeysWithValues: outcome.changes.map { ($0.workoutID, $0) })
        var pendingUpdates: [(UUID, DBWorkoutFlexUpdate, DBWorkoutFlexUpdate)] = []
        // C8.5 AC 2 / AC 4: the database's lock state, not the outcome's, decides.
        let lockedDates = Set(active.workouts.filter(\.locked).map(\.scheduledDate))

        for workout in outcome.restructuredWeek {
            guard let original = originalByID[workout.id], !original.completed, !original.locked else { continue }
            let change = changeByWorkoutID[workout.id]
            let updatedPatch = Self.flexUpdate(for: workout, change: change)
            let rollbackPatch = DBWorkoutFlexUpdate(dbWorkout: original)
            guard !Self.flexUpdateMatches(workout: original, patch: updatedPatch) else { continue }
            if updatedPatch.scheduledDate != original.scheduledDate, lockedDates.contains(updatedPatch.scheduledDate) {
                print("[TrainingPlanRepo] applyFlexWeek skipped a move onto a coach-set day")
                continue
            }
            pendingUpdates.append((workout.id, updatedPatch, rollbackPatch))
        }

        if pendingUpdates.isEmpty {
            FlexWeekAppliedHash.markApplied(hash: hash, planID: planID)
            return true
        }

        var applied: [(UUID, DBWorkoutFlexUpdate)] = []
        for (workoutID, patch, _) in pendingUpdates {
            do {
                try await supabase
                    .from("workouts")
                    .update(patch)
                    .eq("id", value: workoutID.uuidString)
                    .execute()
                applied.append((workoutID, patch))
            } catch {
                if !(error is CancellationError) {
                    print("[TrainingPlanRepo] applyFlexWeek update error:", error)
                }
                for (rollbackID, _) in applied {
                    guard let rollbackPatch = pendingUpdates.first(where: { $0.0 == rollbackID })?.2 else { continue }
                    _ = try? await supabase
                        .from("workouts")
                        .update(rollbackPatch)
                        .eq("id", value: rollbackID.uuidString)
                        .execute()
                }
                return false
            }
        }

        FlexWeekAppliedHash.markApplied(hash: hash, planID: planID)
        await MainActor.run {
            NotificationCenter.default.post(name: .runSmartPlanDidChange, object: nil)
        }
        print("[TrainingPlanRepo] ✅ applyFlexWeek applied \(applied.count) workout updates")
        return true
    }

    private static func flexUpdate(for workout: PlannedWorkout, change: FlexWeekChange?) -> DBWorkoutFlexUpdate {
        let distanceKm = PlanPresentationModels.distanceKm(from: workout.distance)
        let isRest = !PlanPresentationModels.isWorkout(workout) || workout.distance.localizedCaseInsensitiveContains("rest")
        return DBWorkoutFlexUpdate(
            scheduledDate: ISO8601DateFormatter.shortDate.string(from: workout.scheduledDate),
            day: Self.dayLabel(for: workout.scheduledDate),
            type: isRest ? "rest" : workout.kind.supabaseType,
            distance: isRest ? 0 : distanceKm,
            duration: workout.durationMinutes,
            pace: workout.targetPaceSecondsPerKm,
            intensity: Self.databaseIntensity(for: workout, isRest: isRest)
        )
    }

    private static func databaseIntensity(for workout: PlannedWorkout, isRest: Bool) -> String? {
        guard !isRest else { return nil }
        let value = (workout.intensity ?? workout.kind.supabaseType)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .lowercased()
        if value.contains("easy") || value.contains("recovery") { return "easy" }
        if value.contains("tempo") || value.contains("moderate") { return "moderate" }
        if value.contains("hard") || value.contains("interval") || value.contains("hill") || value.contains("race") || value.contains("long") {
            return "hard"
        }
        return "easy"
    }

    private static func flexUpdateMatches(workout: DBWorkout, patch: DBWorkoutFlexUpdate) -> Bool {
        workout.scheduledDate == patch.scheduledDate &&
        workout.day.caseInsensitiveCompare(patch.day ?? "") == .orderedSame &&
        workout.type == patch.type &&
        abs(workout.distance - (patch.distance ?? workout.distance)) < 0.01 &&
        workout.duration == patch.duration &&
        workout.pace == patch.pace &&
        workout.intensity == patch.intensity
    }

    private func scheduledDate(startDate: Date, week: Int, day: String) -> String {
        let dayMap = ["Sun": 1, "Mon": 2, "Tue": 3, "Wed": 4, "Thu": 5, "Fri": 6, "Sat": 7]
        var date = Calendar.current.date(byAdding: .day, value: max(0, week - 1) * 7, to: startDate) ?? startDate
        let target = dayMap[day] ?? Calendar.current.component(.weekday, from: date)
        let current = Calendar.current.component(.weekday, from: date)
        let delta = (target - current + 7) % 7
        date = Calendar.current.date(byAdding: .day, value: delta, to: date) ?? date
        return ISO8601DateFormatter.shortDate.string(from: date)
    }

    /// A label nobody can read, or no label, means tomorrow.
    static func suggestedWorkoutDate(_ label: String?) -> Date {
        let today = Calendar.current.startOfDay(for: Date())
        return parsedWorkoutDate(label) ?? Calendar.current.date(byAdding: .day, value: 1, to: today) ?? today
    }

    /// The day a label names, or nil. Month-first ("Dec 27") and day-first ("27 Dec") both work:
    /// the label was written in the phone's own order.
    static func parsedWorkoutDate(_ label: String?, now: Date = Date()) -> Date? {
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: now)
        guard let label = label?.trimmingCharacters(in: .whitespacesAndNewlines), !label.isEmpty else { return nil }
        let normalized = label.lowercased()

        if normalized == "today" { return today }
        if normalized == "tomorrow" { return calendar.date(byAdding: .day, value: 1, to: today) }

        let day = normalized.hasPrefix("next ") ? String(normalized.dropFirst(5)) : normalized
        if let weekday = weekdayIndex(from: day) {
            return nextDate(matchingWeekday: weekday, after: today, calendar: calendar)
        }

        if let isoDate = ISO8601DateFormatter.shortDate.date(from: label) {
            return isoDate
        }

        // "Sun 27 Dec" or "Sunday, Dec 27": the weekday adds nothing and can contradict a guessed year.
        var text = label
        if let first = label.split(whereSeparator: { $0 == " " || $0 == "," }).first, weekdayIndex(from: first.lowercased()) != nil {
            text = String(label.dropFirst(first.count)).trimmingCharacters(in: CharacterSet(charactersIn: ", "))
        }

        let posix = Locale(identifier: "en_US_POSIX")
        func date(_ format: String, _ locale: Locale = posix) -> Date? {
            let formatter = DateFormatter()
            formatter.locale = locale
            formatter.dateFormat = format
            formatter.defaultDate = today
            return formatter.date(from: text)
        }

        for format in ["MMM d, yyyy", "MMMM d, yyyy", "d MMM yyyy", "d MMMM yyyy"] {
            if let date = date(format) { return calendar.startOfDay(for: date) }
        }
        let own = DateFormatter()
        own.dateStyle = .medium
        own.timeStyle = .none
        if let date = own.date(from: text) { return calendar.startOfDay(for: date) }

        for format in ["MMM d", "MMMM d", "d MMM", "d MMMM"] {
            guard let date = date(format) else { continue }
            var components = calendar.dateComponents([.month, .day], from: date)
            components.year = calendar.component(.year, from: today)
            guard let thisYear = calendar.date(from: components) else { continue }
            guard thisYear < today else {
                // "Dec 31" read on 2 January is an old report, not next December.
                let halfYear = calendar.date(byAdding: .month, value: 6, to: today)
                return halfYear.map { thisYear < $0 } == true ? thisYear : nil
            }
            // "2 Jan" read in December is next year. "10 Dec" read on 25 Dec is an old report, not next December.
            guard let nextYear = calendar.date(byAdding: .year, value: 1, to: thisYear),
                  let halfYear = calendar.date(byAdding: .month, value: 6, to: today), nextYear < halfYear else { return nil }
            return nextYear
        }
        return nil
    }

    private static func weekdayIndex(from value: String) -> Int? {
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        let names = [
            "sunday": 1, "sun": 1,
            "monday": 2, "mon": 2,
            "tuesday": 3, "tue": 3, "tues": 3,
            "wednesday": 4, "wed": 4,
            "thursday": 5, "thu": 5, "thur": 5, "thurs": 5,
            "friday": 6, "fri": 6,
            "saturday": 7, "sat": 7
        ]
        return names[trimmed]
    }

    private static func nextDate(matchingWeekday weekday: Int, after date: Date, calendar: Calendar) -> Date {
        let current = calendar.component(.weekday, from: date)
        let rawDelta = (weekday - current + 7) % 7
        let delta = rawDelta == 0 ? 7 : rawDelta
        return calendar.date(byAdding: .day, value: delta, to: date) ?? date
    }

    static func suggestedWorkoutType(title: String) -> String {
        let value = title.lowercased()
        if value.contains("interval") { return "intervals" }
        if value.contains("tempo") || value.contains("threshold") { return "tempo" }
        if value.contains("hill") { return "hill" }
        if value.contains("long") { return "long" }
        if value.contains("recover") || value.contains("rest") { return "recovery" }
        if value.contains("strength") { return "strength" }
        if value.contains("race") { return "race-pace" }
        return "easy"
    }

    static func distanceKm(from value: String?) -> Double? {
        guard let value else { return nil }
        let normalized = PlanPresentationModels.normalizedDistance(value)
        guard let match = normalized.range(of: #"(\d+(\.\d+)?)"#, options: .regularExpression) else {
            return nil
        }
        return Double(normalized[match])
    }

    static func durationMinutes(from suggestion: StructuredNextWorkout) -> Int? {
        let source = [suggestion.notes, suggestion.target, suggestion.title].compactMap { $0 }.joined(separator: " ")
        if let rangeMatch = source.range(of: #"(\d+)\s*-\s*(\d+)\s*(min|minute)"#, options: [.regularExpression, .caseInsensitive]) {
            let text = String(source[rangeMatch])
            guard let numberRange = text.range(of: #"\d+"#, options: .regularExpression) else {
                return nil
            }
            return Int(text[numberRange])
        }
        guard let match = source.range(of: #"(\d+)\s*(min|minute)"#, options: [.regularExpression, .caseInsensitive]) else {
            return nil
        }
        let text = String(source[match])
        guard let numberRange = text.range(of: #"\d+"#, options: .regularExpression) else {
            return nil
        }
        return Int(text[numberRange])
    }

    static let suggestedWorkoutTrainingPhase = "base"
    static let recommendationFallbackPlanType = "basic"

    static func suggestedWorkoutNeedsReview(_ suggestion: StructuredNextWorkout) -> Bool {
        let hasDistance = distanceKm(from: suggestion.distance) != nil || distanceKm(from: suggestion.title) != nil
        return !hasDistance
    }

    static func paceSecondsPerKm(from value: String?) -> Int? {
        guard let value,
              let match = value.range(of: #"(\d{1,2}):(\d{2})"#, options: .regularExpression) else {
            return nil
        }
        let parts = value[match].split(separator: ":").compactMap { Int($0) }
        guard parts.count == 2 else { return nil }
        return parts[0] * 60 + parts[1]
    }

    static func uniqueProfileReferences(_ references: [DBProfileReference]) -> [DBProfileReference] {
        var seen = Set<DBProfileReference>()
        return references.filter { seen.insert($0).inserted }
    }

    static func bestWorkoutMatch(for run: RecordedRun, in workouts: [WorkoutSummary], calendar: Calendar = .current) -> WorkoutSummary? {
        guard run.healthPlanLookupFailed != true else { return nil }
        if let id = run.plannedWorkoutID {
            // Missing, canceled, old-plan or already completed IDs never fall back to another item.
            return workouts.first { $0.id == id && !$0.isComplete }
        }
        return workouts
            .compactMap { workout in heuristicMatchScore(for: run, workout: workout, calendar: calendar).map { (workout, $0) } }
            .min(by: { $0.1 < $1.1 })?.0
    }

    /// Same-day heuristic: distance within 1.5 km or 35%, duration within 15 min or 40%.
    /// Lower is better. Nil when the workout is complete or outside those limits.
    static func heuristicMatchScore(for run: RecordedRun, workout: WorkoutSummary, calendar: Calendar = .current) -> Double? {
        guard !workout.isComplete, calendar.isDate(workout.scheduledDate, inSameDayAs: run.startedAt) else { return nil }
        let runKm = run.distanceMeters / 1_000
        let runMinutes = run.movingTimeSeconds / 60
        let plannedKm = distanceKm(from: workout.distance)
        let plannedMinutes = workout.durationMinutes.map(Double.init)
        var score = 0.0

        if let plannedKm, plannedKm > 0, runKm > 0 {
            let distanceDelta = abs(plannedKm - runKm)
            guard distanceDelta <= max(1.5, plannedKm * 0.35) else { return nil }
            score += distanceDelta
        } else {
            score += 1.0
        }

        if let plannedMinutes, plannedMinutes > 0, runMinutes > 0 {
            let minuteDelta = abs(plannedMinutes - runMinutes)
            guard minuteDelta <= max(15, plannedMinutes * 0.40) else { return nil }
            score += minuteDelta / 10
        }

        if workout.kind == .recovery || workout.kind == .strength {
            score += 2.5
        }

        return score
    }

    private static func dayLabel(for date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "EEE"
        return formatter.string(from: date)
    }

    private func workout(id: UUID) async -> DBWorkout? {
        do {
            let workouts: [DBWorkout] = try await supabase
                .from("workouts")
                .select()
                .eq("id", value: id.uuidString)
                .limit(1)
                .execute()
                .value
            return workouts.first
        } catch {
            if !(error is CancellationError) {
                print("[TrainingPlanRepo] workout lookup error:", error)
            }
            return nil
        }
    }
}

private extension ISO8601DateFormatter {
    static let internet: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter
    }()
}

private struct DBProfileGoalUpdate: Encodable {
    let name: String
    let goal: String
    let experience: String
    let age: Int?
    let averageWeeklyDistanceKm: Double?
    let trainingDataSource: String?
    let trainingDataUpdatedAt: String?
    let preferredTimes: [String]
    let daysPerWeek: Int
    let coachingStyle: String
    let onboardingComplete: Bool

    enum CodingKeys: String, CodingKey {
        case name, goal, experience, age
        case averageWeeklyDistanceKm = "average_weekly_distance_km"
        case trainingDataSource = "training_data_source"
        case trainingDataUpdatedAt = "training_data_updated_at"
        case preferredTimes = "preferred_times"
        case daysPerWeek = "days_per_week"
        case coachingStyle = "coaching_style"
        case onboardingComplete = "onboarding_complete"
    }
}

private struct DBProfileGoalUpdateLegacy: Encodable {
    let name: String
    let goal: String
    let experience: String
    let preferredTimes: [String]
    let daysPerWeek: Int
    let coachingStyle: String
    let onboardingComplete: Bool

    enum CodingKeys: String, CodingKey {
        case name, goal, experience
        case preferredTimes = "preferred_times"
        case daysPerWeek = "days_per_week"
        case coachingStyle = "coaching_style"
        case onboardingComplete = "onboarding_complete"
    }
}

private struct DBPlanActiveUpdate: Encodable {
    let isActive: Bool

    enum CodingKeys: String, CodingKey {
        case isActive = "is_active"
    }
}

private struct GroupPlanReplacementParams: Encodable {
    let athleteID: UUID
    let plan: DBPlanInsert
    let workouts: [DBWorkoutInsert]

    enum CodingKeys: String, CodingKey {
        case athleteID = "expected_athlete"
        case plan = "new_plan"
        case workouts = "new_workouts"
    }
}

/// M6b `athlete_replace_training_plan(expected_athlete, new_plan, new_workouts, p_ack_replaced_count)`.
private struct AthleteReplacePlanParams: Encodable {
    let athleteID: UUID
    let plan: DBPlanInsert
    let workouts: [DBWorkoutInsert]
    let acknowledgedReplacedCount: Int

    enum CodingKeys: String, CodingKey {
        case athleteID = "expected_athlete"
        case plan = "new_plan"
        case workouts = "new_workouts"
        case acknowledgedReplacedCount = "p_ack_replaced_count"
    }
}

private struct DBPlanInsert: Encodable {
    let profileID: DBProfileReference
    let authUserID: String
    let title: String
    let description: String?
    let startDate: String
    let endDate: String
    let totalWeeks: Int
    let isActive: Bool
    let planType: String
    let trainingDaysPerWeek: Int
    let targetDistance: Double?
    let targetTime: Int?
    let peakWeeklyVolume: Double?

    enum CodingKeys: String, CodingKey {
        case profileID = "profile_id"
        case authUserID = "auth_user_id"
        case title, description
        case startDate = "start_date"
        case endDate = "end_date"
        case totalWeeks = "total_weeks"
        case isActive = "is_active"
        case planType = "plan_type"
        case trainingDaysPerWeek = "training_days_per_week"
        case targetDistance = "target_distance"
        case targetTime = "target_time"
        case peakWeeklyVolume = "peak_weekly_volume"
    }
}

private struct DBWorkoutInsert: Encodable {
    let planID: String?
    let authUserID: String
    let week: Int
    let day: String
    let type: String
    let distance: Double
    let duration: Int?
    let pace: Int?
    let completed: Bool
    let scheduledDate: String
    let notes: String?
    let workoutStructure: String?
    let intensity: String?
    let trainingPhase: String?

    enum CodingKeys: String, CodingKey {
        case planID = "plan_id"
        case authUserID = "auth_user_id"
        case week, day, type, distance, duration, pace, completed
        case scheduledDate = "scheduled_date"
        case notes
        case workoutStructure = "workout_structure"
        case intensity
        case trainingPhase = "training_phase"
    }
}

/// Replaces a rest row's whole prescription. A Flex Week rest row can still hold the old workout's
/// duration, pace and structure, and the structure wins when the run starts, so nils are written as null.
struct DBOwnWorkoutFill: Encodable {
    let type: String
    let distance: Double
    let duration: Int?
    let pace: Int?
    let notes: String

    enum CodingKeys: String, CodingKey {
        case type, distance, duration, pace, notes, intensity
        case workoutStructure = "workout_structure"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(type, forKey: .type)
        try c.encode(distance, forKey: .distance)
        try c.encode(duration, forKey: .duration)
        try c.encode(pace, forKey: .pace)
        try c.encode(notes, forKey: .notes)
        try c.encodeNil(forKey: .workoutStructure)
        try c.encodeNil(forKey: .intensity)
    }
}

/// `athlete_add_own_workout(p_plan_id, p_date, p_type, p_distance, p_duration, p_pace, p_notes)`.
/// Same field rules as the coach create (`CoachWorkoutDraft.params`); the server computes week and day.
struct AthleteAddOwnWorkoutParams: Encodable, Equatable {
    let p_plan_id: UUID
    /// `yyyy-MM-dd`.
    let p_date: String
    let p_type: String
    let p_distance: Double
    let p_duration: Int?
    let p_pace: Int?
    let p_notes: String

    init(planID: UUID, create: CoachCreateWorkoutParams) {
        p_plan_id = planID
        p_date = create.p_date
        p_type = create.p_type
        p_distance = create.p_distance
        p_duration = create.p_duration
        p_pace = create.p_pace
        p_notes = create.p_notes
    }

    enum CodingKeys: String, CodingKey {
        case p_plan_id, p_date, p_type, p_distance, p_duration, p_pace, p_notes
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(p_plan_id, forKey: .p_plan_id)
        try c.encode(p_date, forKey: .p_date)
        try c.encode(p_type, forKey: .p_type)
        try c.encode(p_distance, forKey: .p_distance)
        // Explicit nulls: PostgREST matches the function by the keys it receives.
        try c.encode(p_duration, forKey: .p_duration)
        try c.encode(p_pace, forKey: .p_pace)
        try c.encode(p_notes, forKey: .p_notes)
    }
}

private struct DBWorkoutFlexUpdate: Encodable {
    let scheduledDate: String
    let day: String?
    let type: String
    let distance: Double?
    let duration: Int?
    let pace: Int?
    let intensity: String?

    init(
        scheduledDate: String,
        day: String?,
        type: String,
        distance: Double?,
        duration: Int?,
        pace: Int?,
        intensity: String?
    ) {
        self.scheduledDate = scheduledDate
        self.day = day
        self.type = type
        self.distance = distance
        self.duration = duration
        self.pace = pace
        self.intensity = intensity
    }

    init(dbWorkout: DBWorkout) {
        scheduledDate = dbWorkout.scheduledDate
        day = dbWorkout.day
        type = dbWorkout.type
        distance = dbWorkout.distance
        duration = dbWorkout.duration
        pace = dbWorkout.pace
        intensity = dbWorkout.intensity
    }

    enum CodingKeys: String, CodingKey {
        case scheduledDate = "scheduled_date"
        case day
        case type
        case distance
        case duration
        case pace
        case intensity
    }
}

private struct DBWorkoutUpdate: Encodable {
    let scheduledDate: String?
    let day: String?
    let type: String?
    let distance: Double?
    let duration: Int?
    let pace: Int?
    let notes: String?
    let workoutStructure: String?

    init(patch: WorkoutPatch) {
        scheduledDate = patch.scheduledDate.map { ISO8601DateFormatter.shortDate.string(from: $0) }
        day = patch.scheduledDate.map { date in
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.dateFormat = "EEE"
            return formatter.string(from: date)
        }
        type = patch.kind?.supabaseType
        distance = patch.distanceKm
        duration = patch.durationMinutes
        pace = patch.targetPaceSecondsPerKm
        notes = patch.notes
        workoutStructure = patch.workoutStructure
    }

    enum CodingKeys: String, CodingKey {
        case scheduledDate = "scheduled_date"
        case day, type, distance, duration, pace, notes
        case workoutStructure = "workout_structure"
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(scheduledDate, forKey: .scheduledDate)
        try c.encodeIfPresent(day, forKey: .day)
        try c.encodeIfPresent(type, forKey: .type)
        try c.encodeIfPresent(distance, forKey: .distance)
        try c.encodeIfPresent(duration, forKey: .duration)
        try c.encodeIfPresent(pace, forKey: .pace)
        try c.encodeIfPresent(notes, forKey: .notes)
        try c.encodeIfPresent(workoutStructure, forKey: .workoutStructure)
    }
}

struct DBWorkoutCompletionUpdate: Codable, Equatable {
    let completed: Bool
    let completedAt: String
    let actualDistanceKm: Double
    let actualDurationMinutes: Int
    let actualPace: Int? // workouts.actual_pace is integer seconds/km

    private static let completedAtFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    init(run: RecordedRun) {
        completed = true
        completedAt = Self.completedAtFormatter.string(from: run.endedAt)
        actualDistanceKm = Double(((run.distanceMeters / 1_000) * 100).rounded()) / 100
        actualDurationMinutes = max(1, Int((run.movingTimeSeconds / 60).rounded()))
        actualPace = run.averagePaceSecondsPerKm.isFinite && run.averagePaceSecondsPerKm > 0
            ? Int(run.averagePaceSecondsPerKm.rounded())
            : nil
    }

    enum CodingKeys: String, CodingKey {
        case completed
        case completedAt = "completed_at"
        case actualDistanceKm = "actual_distance_km"
        case actualDurationMinutes = "actual_duration_minutes"
        case actualPace = "actual_pace"
    }
}

// MARK: - DBWorkout → WorkoutSummary

extension DBWorkout {
    func toWorkoutSummary() -> WorkoutSummary {
        let date = scheduledDateAsDate ?? Date()
        let calendar = Calendar.current
        let weekdayIndex = calendar.component(.weekday, from: date) - 1
        let weekday = calendar.shortWeekdaySymbols[weekdayIndex].uppercased()
        let dayNum = calendar.component(.day, from: date)
        let isToday = calendar.isDateInToday(date)

        return WorkoutSummary(
            id: id,
            scheduledDate: date,
            planID: planId,
            weekday: weekday,
            date: "\(dayNum)",
            kind: workoutKind,
            title: workoutTitle,
            distance: distance > 0 ? Self.distanceLabel(distance) : (duration.map { "\($0) min" } ?? "--"),
            detail: notes ?? "",
            isToday: isToday,
            isComplete: completed,
            durationMinutes: duration,
            targetPaceSecondsPerKm: pace,
            intensity: intensity,
            trainingPhase: trainingPhase,
            workoutStructure: workoutStructure,
            adjustedAt: adjustedAt.flatMap { Self.parseAdjustedDate($0) },
            adjustedReason: adjustedReason,
            coachLocked: locked,
            coachCreated: isCoachCreated && !isCoachRest,
            coachEdited: coachEdited,
            coachRest: isCoachRest,
            coachUpdatedAt: source == "coach" ? updatedAt.flatMap(Self.parseUpdatedAt) : nil,
            coachRevision: locked ? coachRevision : nil,
            athleteChange: locked ? athleteChange : nil
        )
    }

    /// Postgres `timestamptz` as PostgREST sends it, with or without fractional seconds.
    static func parseUpdatedAt(_ value: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: value) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private static func parseAdjustedDate(_ value: String) -> Date? {
        if let date = profileDateFormatter.date(from: value) { return date }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private static let profileDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    var workoutKind: WorkoutKind {
        switch type {
        case "easy": return .easy
        case "tempo", "race-pace", "fartlek": return .tempo
        case "intervals": return .intervals
        case "hill", "hills": return .hills
        case "long": return .long
        case "race": return .race
        case "parkrun": return .parkrun
        case "recovery", "rest": return .recovery
        default: return .easy
        }
    }

    static func distanceLabel(_ km: Double, locale: Locale = .current) -> String {
        let value = km.formatted(.number.locale(Locale(identifier: "en_US_POSIX"))
            .grouping(.never).precision(.fractionLength(0...1)))
        return value.replacingOccurrences(of: ".", with: locale.decimalSeparator ?? ".") + " km"
    }

    var workoutTitle: String {
        switch type {
        case "easy": return "Easy " + Self.distanceLabel(distance)
        case "tempo": return "Tempo " + Self.distanceLabel(distance)
        case "race-pace": return "Race Pace " + Self.distanceLabel(distance)
        case "intervals": return "Interval Session"
        case "hill": return "Hill Repeats"
        case "long": return "Long Run " + Self.distanceLabel(distance)
        case "recovery": return "Recovery Run"
        case "rest": return "Rest Day"
        case "fartlek": return "Fartlek Run"
        default: return type.capitalized
        }
    }

    var paceLabel: String {
        guard let paceSeconds = pace, paceSeconds > 0 else { return "--:--" }
        let mins = paceSeconds / 60
        let secs = paceSeconds % 60
        return String(format: "%d:%02d", Int32(mins), Int32(secs))
    }
}


/// The few `runs` columns the backfill needs to rebuild a matchable run.
struct DBRunBackfillRow: Decodable {
    let workoutID: UUID?
    let sourceProvider: String?
    let sourceActivityID: String?
    let completedAt: String
    let distance: Double?
    let duration: Int?
    let pace: Double?
    let heartRate: Int?

    enum CodingKeys: String, CodingKey {
        case workoutID = "workout_id"
        case sourceProvider = "source_provider"
        case sourceActivityID = "source_activity_id"
        case completedAt = "completed_at"
        case distance, duration, pace
        case heartRate = "heart_rate"
    }

    var key: RunSourceKey? {
        guard let sourceProvider, let sourceActivityID else { return nil }
        return RunSourceKey(sourceProvider: sourceProvider, sourceActivityID: sourceActivityID)
    }

    /// A run the runner hid or removed is skipped, as in the live flow. The store's hidden key is
    /// source plus provider activity id, which a server row carries, so no local copy is needed.
    static func matchableRuns(from rows: [DBRunBackfillRow], localRuns: [RecordedRun], isHidden: (RecordedRun) -> Bool) -> [RecordedRun] {
        let localByKey = Dictionary(localRuns.map { ($0.runSourceKey, $0) }, uniquingKeysWith: { first, _ in first })
        return rows
            .compactMap { row in row.recordedRun(local: row.key.flatMap { localByKey[$0] }) }
            .filter { !isHidden($0) }
    }

    static func incumbents(
        from rows: [DBRunBackfillRow], localRuns: [RecordedRun], isHidden: (RecordedRun) -> Bool
    ) -> [RunWorkoutBackfillIncumbent] {
        let localByKey = Dictionary(localRuns.map { ($0.runSourceKey, $0) }, uniquingKeysWith: { first, _ in first })
        return rows.compactMap { row in
            guard let workoutID = row.workoutID else { return nil }
            let local = row.key.flatMap { localByKey[$0] }
            let activity = row.recordedRun(local: local)
            let usable = activity.flatMap { run in
                !isHidden(run) && run.movingTimeSeconds.isFinite && run.movingTimeSeconds > 0
                    && run.distanceMeters.isFinite && run.distanceMeters >= 0 ? run : nil
            }
            return RunWorkoutBackfillIncumbent(workoutID: workoutID, run: usable)
        }
    }

    /// The device's own copy wins (it holds a pinned plan id). Rows from other providers are skipped.
    func recordedRun(local: RecordedRun?) -> RecordedRun? {
        if let local { return local }
        guard let key, let source = key.dataSource, let startedAt = Self.parseDate(completedAt) else { return nil }
        let km = distance ?? 0
        let seconds = TimeInterval(duration ?? 0)
        return RecordedRun(
            id: UUID(),
            providerActivityID: key.sourceActivityID,
            source: source,
            startedAt: startedAt,
            endedAt: startedAt.addingTimeInterval(seconds),
            distanceMeters: km * 1_000,
            movingTimeSeconds: seconds,
            averagePaceSecondsPerKm: pace.flatMap { $0.isFinite && $0 > 0 ? $0 : nil } ?? (km > 0 ? seconds / km : 0),
            averageHeartRateBPM: heartRate,
            routePoints: [],
            syncedAt: Date()
        )
    }

    private static func parseDate(_ value: String) -> Date? {
        let plain = ISO8601DateFormatter()
        plain.formatOptions = [.withInternetDateTime]
        if let date = plain.date(from: value) { return date }
        let fractional = ISO8601DateFormatter()
        fractional.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return fractional.date(from: value)
    }
}
