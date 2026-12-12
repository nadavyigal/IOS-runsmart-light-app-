import Foundation
import Supabase

// MARK: - Client singleton

enum SupabaseManager {
    private static func requiredInfoPlistString(_ key: String) -> String {
        guard let value = Bundle.main.object(forInfoDictionaryKey: key) as? String else {
            fatalError("Missing \(key) in Info.plist / xcconfig")
        }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, !trimmed.hasPrefix("$(") else {
            fatalError("Unsubstituted \(key) in Info.plist / xcconfig")
        }
        return trimmed
    }

    static let supabaseURL: URL = {
        guard let url = URL(string: requiredInfoPlistString("SUPABASE_URL")) else {
            fatalError("Invalid SUPABASE_URL in Info.plist / xcconfig")
        }
        return url
    }()

    static let supabasePublishableKey = requiredInfoPlistString("SUPABASE_PUBLISHABLE_KEY")
    static let functionsBaseURL = supabaseURL.appendingPathComponent("functions/v1")

    static let client: SupabaseClient = {
        let auth = SupabaseClientOptions.AuthOptions(
            redirectToURL: RunSmartAuthCallback.redirectURL,
            emitLocalSessionAsInitialSession: true
        )
        return SupabaseClient(
            supabaseURL: supabaseURL,
            supabaseKey: supabasePublishableKey,
            options: SupabaseClientOptions(auth: auth)
        )
    }()
}

// MARK: - Native auth return contract

enum RunSmartAuthCallback {
    static let redirectURL = URL(
        string: "https://www.runsmart-ai.com/auth/callback?source=ios"
    )!

    static func matches(_ url: URL) -> Bool {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return false
        }

        if components.scheme == "runsmart" {
            return components.host == "auth" && components.path == "/callback"
        }

        return components.scheme == "https"
            && components.host == "www.runsmart-ai.com"
            && components.path == "/auth/callback"
            && components.queryItems?.contains(where: {
                $0.name == "source" && $0.value == "ios"
            }) == true
    }

    static func errorMessage(from url: URL) -> String? {
        guard let components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        let items = components.queryItems ?? []
        let error = items.first(where: { $0.name == "error" })?.value
        let errorCode = items.first(where: { $0.name == "error_code" })?.value
        guard error != nil || errorCode != nil else { return nil }

        if errorCode == "otp_expired" {
            return "This confirmation link has expired. Return to sign in and request a new one."
        }
        return "CoachRunner could not complete that sign-in link. Please return to sign in and try again."
    }
}

// MARK: - Database row types

struct DBProfile: Sendable {
    let id: String           // supports legacy bigint and web UUID profile IDs
    let authUserId: UUID?
    let email: String
    let name: String?
    let goal: String         // nullable in DB; defaults to ""
    let experience: String   // nullable in DB; defaults to ""
    let age: Int?
    let averageWeeklyDistanceKm: Double?
    let trainingDataSource: String?
    let trainingDataUpdatedAt: String?
    let preferredTimes: [String]
    let coachingStyle: String?
    let daysPerWeek: Int     // nullable in DB; defaults to 0
    let onboardingComplete: Bool
}

extension DBProfile: Codable {
    enum CodingKeys: String, CodingKey {
        case id
        case authUserId = "auth_user_id"
        case email
        case name
        case goal
        case experience
        case age
        case averageWeeklyDistanceKm = "average_weekly_distance_km"
        case trainingDataSource = "training_data_source"
        case trainingDataUpdatedAt = "training_data_updated_at"
        case preferredTimes = "preferred_times"
        case coachingStyle = "coaching_style"
        case daysPerWeek = "days_per_week"
        case onboardingComplete = "onboarding_complete"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let uuid = try? c.decode(UUID.self, forKey: .id) {
            id = uuid.uuidString
        } else if let string = try? c.decode(String.self, forKey: .id) {
            id = string
        } else if let int = try? c.decode(Int.self, forKey: .id) {
            id = "\(int)"
        } else {
            id = ""
        }
        authUserId = try? c.decodeIfPresent(UUID.self, forKey: .authUserId)
        email = (try? c.decode(String.self, forKey: .email)) ?? ""
        name = try? c.decodeIfPresent(String.self, forKey: .name)
        goal = (try? c.decode(String.self, forKey: .goal)) ?? ""
        experience = (try? c.decode(String.self, forKey: .experience)) ?? ""
        age = try? c.decodeIfPresent(Int.self, forKey: .age)
        averageWeeklyDistanceKm = try? c.decodeIfPresent(Double.self, forKey: .averageWeeklyDistanceKm)
        trainingDataSource = try? c.decodeIfPresent(String.self, forKey: .trainingDataSource)
        trainingDataUpdatedAt = try? c.decodeIfPresent(String.self, forKey: .trainingDataUpdatedAt)
        preferredTimes = (try? c.decode([String].self, forKey: .preferredTimes)) ?? []
        coachingStyle = try? c.decodeIfPresent(String.self, forKey: .coachingStyle)
        daysPerWeek = (try? c.decode(Int.self, forKey: .daysPerWeek)) ?? 0
        onboardingComplete = (try? c.decode(Bool.self, forKey: .onboardingComplete)) ?? false
    }
}

struct DBProfileInsert: Encodable, Sendable {
    let authUserId: String   // UUID string — matches auth_user_id uuid column
    let email: String        // NOT NULL in DB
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
        case authUserId = "auth_user_id"
        case email
        case name
        case goal
        case experience
        case age
        case averageWeeklyDistanceKm = "average_weekly_distance_km"
        case trainingDataSource = "training_data_source"
        case trainingDataUpdatedAt = "training_data_updated_at"
        case preferredTimes = "preferred_times"
        case daysPerWeek = "days_per_week"
        case coachingStyle = "coaching_style"
        case onboardingComplete = "onboarding_complete"
    }
}

struct DBProfileInsertLegacy: Encodable, Sendable {
    let authUserId: String
    let email: String
    let name: String
    let goal: String
    let experience: String
    let preferredTimes: [String]
    let daysPerWeek: Int
    let coachingStyle: String
    let onboardingComplete: Bool

    enum CodingKeys: String, CodingKey {
        case authUserId = "auth_user_id"
        case email
        case name
        case goal
        case experience
        case preferredTimes = "preferred_times"
        case daysPerWeek = "days_per_week"
        case coachingStyle = "coaching_style"
        case onboardingComplete = "onboarding_complete"
    }
}

struct DBPlan: Codable, Sendable {
    let id: UUID
    let profileId: DBProfileReference
    let title: String
    let description: String?
    let startDate: String
    let endDate: String
    let totalWeeks: Int
    let isActive: Bool
    let planType: String
    /// M6b. Optional so a schema without the column (before Batch C) decodes as not published.
    var coachPublished: Bool? = nil

    var isCoachPublished: Bool { coachPublished == true }

    enum CodingKeys: String, CodingKey {
        case id
        case profileId = "profile_id"
        case title
        case description
        case startDate = "start_date"
        case endDate = "end_date"
        case totalWeeks = "total_weeks"
        case isActive = "is_active"
        case planType = "plan_type"
        case coachPublished = "coach_published"
    }
}

struct DBWorkout: Codable, Sendable {
    let id: UUID
    let planId: UUID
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
    let adjustedAt: String?
    let adjustedReason: String?
    /// M6a coach lock. A missing column (before Batch C) or a null reads as unlocked.
    let locked: Bool
    /// M6a `source` ('ai' or 'coach'); nil before Batch C.
    let source: String?
    /// M6a: an AI workout the coach changed ("Edited by {Coach}"). False when missing.
    let coachEdited: Bool

    /// C8.4: `workouts.updated_at`, for the athlete's 48 h "Updated" pill on a coach row.
    let updatedAt: String?
    /// C8.15: M6a `coach_revision`, `athlete_change`, `original_date`. Nil when missing.
    let coachRevision: Int?
    let athleteChange: String?
    let originalDate: String?

    /// C8.2: a workout the coach created ("From {Coach}"), not an edited AI one.
    var isCoachCreated: Bool { source == "coach" && !coachEdited }
    /// C8.4 AC3: the coach deleted the workout; the day is a coach rest row.
    var isCoachRest: Bool { source == "coach" && type.lowercased() == "rest" }

    enum CodingKeys: String, CodingKey {
        case id
        case planId = "plan_id"
        case week
        case day
        case type
        case distance
        case duration
        case pace
        case completed
        case scheduledDate = "scheduled_date"
        case notes
        case workoutStructure = "workout_structure"
        case intensity
        case trainingPhase = "training_phase"
        case adjustedAt = "adjusted_at"
        case adjustedReason = "adjusted_reason"
        case locked
        case source
        case coachEdited = "coach_edited"
        case updatedAt = "updated_at"
        case coachRevision = "coach_revision"
        case athleteChange = "athlete_change"
        case originalDate = "original_date"
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(UUID.self, forKey: .id)
        planId = try c.decode(UUID.self, forKey: .planId)
        week = (try? c.decode(Int.self, forKey: .week)) ?? 0
        day = (try? c.decode(String.self, forKey: .day)) ?? ""
        type = (try? c.decode(String.self, forKey: .type)) ?? "easy"
        distance = (try? c.decode(Double.self, forKey: .distance)) ?? 0
        duration = try? c.decodeIfPresent(Int.self, forKey: .duration)
        pace = try? c.decodeIfPresent(Int.self, forKey: .pace)
        completed = (try? c.decode(Bool.self, forKey: .completed)) ?? false
        scheduledDate = (try? c.decode(String.self, forKey: .scheduledDate)) ?? ""
        notes = try? c.decodeIfPresent(String.self, forKey: .notes)
        workoutStructure = try? c.decodeIfPresent(String.self, forKey: .workoutStructure)
        intensity = try? c.decodeIfPresent(String.self, forKey: .intensity)
        trainingPhase = try? c.decodeIfPresent(String.self, forKey: .trainingPhase)
        adjustedAt = try? c.decodeIfPresent(String.self, forKey: .adjustedAt)
        adjustedReason = try? c.decodeIfPresent(String.self, forKey: .adjustedReason)
        locked = ((try? c.decodeIfPresent(Bool.self, forKey: .locked)) ?? nil) ?? false
        source = try? c.decodeIfPresent(String.self, forKey: .source)
        coachEdited = ((try? c.decodeIfPresent(Bool.self, forKey: .coachEdited)) ?? nil) ?? false
        updatedAt = try? c.decodeIfPresent(String.self, forKey: .updatedAt)
        coachRevision = (try? c.decodeIfPresent(Int.self, forKey: .coachRevision)) ?? nil
        athleteChange = (try? c.decodeIfPresent(String.self, forKey: .athleteChange)) ?? nil
        originalDate = (try? c.decodeIfPresent(String.self, forKey: .originalDate)) ?? nil
    }
}

struct DBConversation: Codable, Sendable {
    let id: UUID
    let profileId: UUID
    let authUserId: UUID?

    enum CodingKeys: String, CodingKey {
        case id
        case profileId = "profile_id"
        case authUserId = "auth_user_id"
    }
}

struct DBConversationInsert: Encodable, Sendable {
    let profileId: String
    var authUserId: String? = nil
    var title: String? = nil

    enum CodingKeys: String, CodingKey {
        case profileId = "profile_id"
        case authUserId = "auth_user_id"
        case title
    }
}

struct DBMessage: Codable, Sendable {
    let id: UUID
    let conversationId: UUID
    let role: String
    let content: String
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case conversationId = "conversation_id"
        case role
        case content
        case createdAt = "created_at"
    }
}

struct DBMessageInsert: Encodable, Sendable {
    let conversationId: String
    var authUserId: String? = nil
    let role: String
    let content: String
    let createdAt: String
    var clientMessageId: String? = nil
    var source: String? = nil
    var metadata: [String: String]? = nil

    enum CodingKeys: String, CodingKey {
        case conversationId = "conversation_id"
        case authUserId = "auth_user_id"
        case role
        case content
        case createdAt = "created_at"
        case clientMessageId = "client_message_id"
        case source
        case metadata
    }
}

struct DBCoachMessagesForConversationParams: Encodable, Sendable {
    let conversationID: String
    let limit: Int
    let assistantOnly: Bool

    enum CodingKeys: String, CodingKey {
        case conversationID = "p_conversation_id"
        case limit = "p_limit"
        case assistantOnly = "p_assistant_only"
    }
}

struct DBUserStreak: Codable, Sendable {
    let authUserId: UUID?
    let currentStreak: Int
    let bestStreak: Int
    let lastActiveDay: String?

    enum CodingKeys: String, CodingKey {
        case authUserId = "auth_user_id"
        case currentStreak = "current_streak"
        case bestStreak = "best_streak"
        case lastActiveDay = "last_active_day"
    }
}

struct DBGarminDailyMetrics: Codable, Sendable {
    let id: Int
    let authUserId: UUID?
    let date: String
    let steps: Int?
    let sleepScore: Double?
    let sleepDurationS: Int?
    let hrv: Double?
    let bodyBattery: Int?
    let bodyBatteryBalance: Double?
    let stress: Double?
    let trainingReadiness: Int?
    let restingHR: Int?

    enum CodingKeys: String, CodingKey {
        case id
        case authUserId = "auth_user_id"
        case date
        case steps
        case sleepScore = "sleep_score"
        case sleepDurationS = "sleep_duration_s"
        case hrv
        case bodyBattery = "body_battery"
        case bodyBatteryBalance = "body_battery_balance"
        case stress
        case trainingReadiness = "training_readiness"
        case restingHR = "resting_hr"
    }
}

struct DBGarminConnection: Codable, Sendable {
    let id: Int
    let authUserId: UUID?
    let status: String?
    let lastSyncAt: String?
    let lastSuccessfulSyncAt: String?
    let connectedAt: String?
    let scopes: [String]?
    let deviceName: String?

    init(
        id: Int,
        authUserId: UUID?,
        status: String?,
        lastSyncAt: String?,
        lastSuccessfulSyncAt: String?,
        connectedAt: String?,
        scopes: [String]?,
        deviceName: String? = nil
    ) {
        self.id = id
        self.authUserId = authUserId
        self.status = status
        self.lastSyncAt = lastSyncAt
        self.lastSuccessfulSyncAt = lastSuccessfulSyncAt
        self.connectedAt = connectedAt
        self.scopes = scopes
        self.deviceName = deviceName
    }

    enum CodingKeys: String, CodingKey {
        case id
        case authUserId = "auth_user_id"
        case status
        case lastSyncAt = "last_sync_at"
        case lastSuccessfulSyncAt = "last_successful_sync_at"
        case connectedAt = "connected_at"
        case scopes
        case deviceName = "device_name"
    }
}

struct DBGarminActivity: Codable, Hashable, Sendable {
    let id: Int
    let authUserId: UUID?
    let activityId: String
    let startTime: String?
    let sport: String?
    let durationS: Double?
    let distanceM: Double?
    let avgHr: Int?
    let avgPaceSPerKm: Double?
    let elevationGainM: Double?
    let calories: Double?
    let deviceName: String?

    init(
        id: Int,
        authUserId: UUID?,
        activityId: String,
        startTime: String?,
        sport: String?,
        durationS: Double?,
        distanceM: Double?,
        avgHr: Int?,
        avgPaceSPerKm: Double?,
        elevationGainM: Double?,
        calories: Double?,
        deviceName: String? = nil
    ) {
        self.id = id
        self.authUserId = authUserId
        self.activityId = activityId
        self.startTime = startTime
        self.sport = sport
        self.durationS = durationS
        self.distanceM = distanceM
        self.avgHr = avgHr
        self.avgPaceSPerKm = avgPaceSPerKm
        self.elevationGainM = elevationGainM
        self.calories = calories
        self.deviceName = deviceName
    }

    enum CodingKeys: String, CodingKey {
        case id
        case authUserId = "auth_user_id"
        case activityId = "activity_id"
        case startTime = "start_time"
        case sport
        case durationS = "duration_s"
        case distanceM = "distance_m"
        case avgHr = "avg_hr"
        case avgPaceSPerKm = "avg_pace_s_per_km"
        case elevationGainM = "elevation_gain_m"
        case calories
        case deviceName = "device_name"
    }
}

struct DBAIInsight: Codable, Sendable {
    let id: UUID?
    let authUserId: UUID?
    let activityId: String?
    let type: String?
    let content: String?
    let summary: String?
    let createdAt: String?

    enum CodingKeys: String, CodingKey {
        case id
        case authUserId = "auth_user_id"
        case activityId = "activity_id"
        case type
        case content
        case summary
        case createdAt = "created_at"
    }
}

struct DBChallenge: Codable, Sendable {
    let id: UUID
    let slug: String
    let title: String
    let description: String?
    let durationDays: Int

    enum CodingKeys: String, CodingKey {
        case id, slug, title, description
        case durationDays = "duration_days"
    }
}

struct DBChallengeEnrollment: Codable, Sendable {
    let challengeId: UUID
    let authUserId: UUID?
    let startedAt: String?
    let completedAt: String?

    enum CodingKeys: String, CodingKey {
        case challengeId = "challenge_id"
        case authUserId = "auth_user_id"
        case startedAt = "started_at"
        case completedAt = "completed_at"
    }
}

// MARK: - Enum mappers

extension OnboardingProfile {
    var supabaseGoal: String {
        let lower = goal.lowercased()
        if lower.contains("habit") || lower.contains("consistency") || lower.contains("just") { return "habit" }
        if lower.contains("injury") || lower.contains("prevent") { return "injury_prevention" }
        if lower.contains("weight") { return "weight_loss" }
        if lower.contains("race") || lower.contains("5k") || lower.contains("10k") || lower.contains("half") || lower.contains("marathon") || lower.contains("pr") {
            return "race"
        }
        return "fitness"
    }

    var supabaseExperience: String {
        let lower = experience.lowercased()
        if lower.contains("beginner") || lower.contains("base") || lower.contains("new") { return "beginner" }
        if lower.contains("advanced") || lower.contains("competitive") { return "advanced" }
        return "intermediate"
    }

    var supabaseCoachingStyle: String {
        CoachingTone.storedStyle(for: coachingTone)
    }
}

extension TrainingGoalRequest {
    /// Distance slug sent to the generator. An explicit group-plan slug wins;
    /// otherwise the same goal-text inference Build my plan has always used.
    var resolvedTargetDistance: String? {
        if let explicitTargetDistance, !explicitTargetDistance.isEmpty {
            return explicitTargetDistance
        }
        let lower = goal.lowercased()
        if lower.contains("5k") { return "5k" }
        if lower.contains("10k") { return "10k" }
        if lower.contains("half") { return "half-marathon" }
        if lower.contains("marathon") { return "marathon" }
        return nil
    }

    var webPlanGoal: String {
        let lower = goal.lowercased()
        if lower.contains("habit") || lower.contains("consistency") || lower.contains("just") { return "habit" }
        if lower.contains("fast") || lower.contains("speed") || lower.contains("pr") || lower.contains("breakthrough") { return "speed" }
        if lower.contains("race") || lower.contains("5k") || lower.contains("10k") || lower.contains("half") || lower.contains("marathon") || lower.contains("distance") {
            return "distance"
        }
        return "habit"
    }

    var supabaseGoal: String {
        let lower = goal.lowercased()
        if lower.contains("habit") || lower.contains("consistency") || lower.contains("just") { return "habit" }
        if lower.contains("injury") || lower.contains("prevent") { return "injury_prevention" }
        if lower.contains("weight") { return "weight_loss" }
        if lower.contains("race") || lower.contains("5k") || lower.contains("10k") || lower.contains("half") || lower.contains("marathon") || lower.contains("pr") {
            return "race"
        }
        return "fitness"
    }

    var supabaseExperience: String {
        let lower = experience.lowercased()
        if lower.contains("beginner") || lower.contains("base") || lower.contains("new") { return "beginner" }
        if lower.contains("advanced") || lower.contains("competitive") { return "advanced" }
        return "intermediate"
    }

    var supabaseCoachingStyle: String {
        CoachingTone.storedStyle(for: coachingTone)
    }
}

extension WorkoutKind {
    var supabaseType: String {
        switch self {
        case .easy: return "easy"
        case .intervals: return "intervals"
        case .tempo: return "tempo"
        case .hills: return "hill"
        case .strength: return "rest"
        case .recovery: return "recovery"
        case .long: return "long"
        case .race: return "time-trial"
        case .parkrun: return "easy"
        }
    }
}
