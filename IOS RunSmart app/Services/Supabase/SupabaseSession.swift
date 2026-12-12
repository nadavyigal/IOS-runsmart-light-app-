import Foundation
import Combine
import Supabase
import AuthenticationServices
import CryptoKit

// MARK: - Session

@MainActor
final class SupabaseSession: ObservableObject {
    @Published var isAuthenticated = false
    @Published var hasCompletedOnboarding = false
    @Published var profile: DBProfile?
    @Published var displayName: String = ""
    @Published var isLoading = true
    @Published var lastAuthError: String?

    let supabase = SupabaseManager.client

    private(set) var onboardingProfile: OnboardingProfile = .empty
    private let notificationPreferenceKey = "runsmart.notifications.enabled"
    private let planAdjustmentConfirmationsKey = "runsmart.notifications.planAdjustmentConfirmations"
    private var appleDisplayNameSeed: String?
    private var appleEmailSeed: String?
    private var cancellables = Set<AnyCancellable>()

    init() {
#if DEBUG
        if RunSmartDemoMode.isEnabled {
            configureDemoSession()
            return
        }
#endif
        // C7.9 AC 3: the old goal was written back after a cancelled re-warn; show it.
        NotificationCenter.default.publisher(for: .runSmartGoalChangeReverted)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                Task { @MainActor [weak self] in
                    guard let self, let userID = self.currentUserID else { return }
                    await self.loadProfile(userID: userID)
                }
            }
            .store(in: &cancellables)
        Task { await initialize() }
    }

    var currentUserID: UUID? {
#if DEBUG
        if RunSmartDemoMode.isEnabled { return RunSmartDemoMode.userID }
#endif
        return supabase.auth.currentUser?.id
    }

    var currentEmail: String? {
#if DEBUG
        if RunSmartDemoMode.isEnabled { return RunSmartDemoMode.email }
#endif
        return supabase.auth.currentUser?.email
    }

    var currentMemberSince: Date? {
#if DEBUG
        if RunSmartDemoMode.isEnabled { return RunSmartDemoMode.memberSince }
#endif
        return supabase.auth.currentUser?.createdAt
    }

    // plans/conversations use auth.uid() as profile_id (uuid), not profiles.id (bigint)
    var profileID: UUID? { currentUserID }

    func initialize() async {
#if DEBUG
        guard !RunSmartDemoMode.isEnabled else {
            configureDemoSession()
            return
        }
#endif
        // Builds up to 1.3.1 kept run history for the whole phone. The account still signed in
        // from before the update already sees it, so it keeps it. `currentUser` is the stored
        // session, expired or not. With nobody stored, the rows stay unread until a sign-in or
        // sign-out sets them aside.
        if let ownerID = supabase.auth.currentUser?.id,
           RunSmartLocalStore.shared.migrateLegacyHistory(ownerID: ownerID.uuidString) {
            Self.notifyRunHistoryAccountChanged()
        }

        // Resolve the initial session before entering the infinite auth-change stream
        if let session = try? await supabase.auth.session, !session.isExpired {
            isAuthenticated = true
            await loadProfile(userID: session.user.id)
        }
        isLoading = false  // spinner off before stream — defer never fires on an infinite loop

        for await (event, session) in supabase.auth.authStateChanges {
            switch event {
            case .signedIn:
                if let s = session, !s.isExpired {
                    await MainActor.run {
                        isAuthenticated = true
                        lastAuthError = nil
                        // A fresh sign-in is not proof of owning the phone's old history.
                        RunSmartLocalStore.shared.migrateLegacyHistory(ownerID: nil)
                        Self.notifyRunHistoryAccountChanged()
                    }
                    await loadProfile(userID: s.user.id)
                } else {
                    clearSessionState()
                }
            case .signedOut:
                clearSessionState()
            default:
                break
            }
        }
    }

    func handleAuthCallback(_ url: URL) async {
        guard RunSmartAuthCallback.matches(url) else { return }

        if let message = RunSmartAuthCallback.errorMessage(from: url) {
            lastAuthError = message
            isLoading = false
            return
        }

        do {
            let returnedSession = try await supabase.auth.session(from: url)
            isAuthenticated = true
            lastAuthError = nil
            RunSmartLocalStore.shared.migrateLegacyHistory(ownerID: nil)
            Self.notifyRunHistoryAccountChanged()
            isLoading = false
            await loadProfile(userID: returnedSession.user.id)
        } catch {
            lastAuthError = "CoachRunner could not finish signing you in. Please return to sign in and try again."
            isLoading = false
            print("[SupabaseSession] Auth callback failed:", type(of: error))
        }
    }

    func loadProfile(userID: UUID) async {
        do {
            let rows: [DBProfile] = try await supabase
                .from("profiles")
                .select()
                .eq("auth_user_id", value: userID.uuidString)
                .limit(1)
                .execute()
                .value
            print("[SupabaseSession] loadProfile got \(rows.count) row(s) for uid=\(userID)")
            if let p = rows.first {
                profile = p
                hasCompletedOnboarding = p.onboardingComplete
                displayName = RunnerName.forSaving(p.name)
                lastAuthError = nil
                onboardingProfile = OnboardingProfile(
                    displayName: RunnerName.forSaving(p.name),
                    goal: p.goal.isEmpty ? "" : p.goal,
                    experience: p.experience.isEmpty ? "" : p.experience,
                    age: p.age,
                    averageWeeklyDistanceKm: p.averageWeeklyDistanceKm,
                    trainingDataSource: p.trainingDataSource.flatMap(TrainingDataSource.init(rawValue:)),
                    trainingDataUpdatedAt: p.trainingDataUpdatedAt.flatMap(Self.parseProfileDate),
                    weeklyRunDays: p.daysPerWeek,
                    preferredDays: p.preferredTimes,
                    units: "Metric",
                    coachingTone: CoachingTone.displayLabel(for: p.coachingStyle ?? "Motivating"),
                    notificationsEnabled: UserDefaults.standard.object(forKey: notificationPreferenceKey) as? Bool ?? true,
                    planAdjustmentConfirmationsEnabled: UserDefaults.standard.object(forKey: planAdjustmentConfirmationsKey) as? Bool ?? true
                )
                CoachingToneStore.save(CoachingTone.voiceTone(for: onboardingProfile.coachingTone))
            } else {
                profile = nil
                hasCompletedOnboarding = false
                displayName = appleDisplayNameSeed ?? ""
                onboardingProfile.displayName = appleDisplayNameSeed ?? ""
                lastAuthError = nil
            }
        } catch {
            let message = "Could not load your CoachRunner profile. Check Supabase profiles RLS and auth_user_id linkage."
            lastAuthError = message
            print("[SupabaseSession] loadProfile error:", error)
        }
    }

    func saveCoachingTone(_ raw: String) async {
        let save = CoachingToneSave.make(from: raw, profile: onboardingProfile)
        onboardingProfile = save.profile
        CoachingToneStore.save(save.voiceTone)
        await completeOnboarding(save.profile)
    }

    /// Saves a new name from Settings or Today. Returns false when the name is blank or the
    /// server did not store it; the previous name is then restored.
    @discardableResult
    func saveDisplayName(_ raw: String) async -> Bool {
        guard let name = RunnerName.resolved(raw) else { return false }
        let previousProfile = onboardingProfile
        let previousName = displayName
        var updated = onboardingProfile
        updated.displayName = name
        await completeOnboarding(updated)
#if DEBUG
        if RunSmartDemoMode.isEnabled { return true }
#endif
        guard RunnerName.resolved(profile?.name) == name else {
            onboardingProfile = previousProfile
            displayName = previousName
            return false
        }
        return true
    }

    private func normalizedCoachingTone(_ onboarding: OnboardingProfile) -> OnboardingProfile {
        var copy = onboarding
        copy.coachingTone = CoachingTone.displayLabel(for: onboarding.coachingTone)
        return copy
    }

    func completeOnboarding(_ onboarding: OnboardingProfile) async {
#if DEBUG
        if RunSmartDemoMode.isEnabled {
            let demoProfile = normalizedCoachingTone(onboarding)
            onboardingProfile = demoProfile
            CoachingToneStore.save(CoachingTone.voiceTone(for: demoProfile.coachingTone))
            displayName = demoProfile.displayName.isEmpty ? RunSmartDemoData.runner.name : demoProfile.displayName
            hasCompletedOnboarding = true
            return
        }
#endif
        guard let userID = currentUserID else {
            print("[SupabaseSession] completeOnboarding: no currentUserID")
            return
        }
        var completedOnboarding = normalizedCoachingTone(onboarding)
        completedOnboarding.displayName = RunnerName.resolved(completedOnboarding.displayName)
            ?? RunnerName.forSaving(appleDisplayNameSeed)
        onboardingProfile = completedOnboarding
        CoachingToneStore.save(CoachingTone.voiceTone(for: completedOnboarding.coachingTone))
        UserDefaults.standard.set(onboarding.notificationsEnabled, forKey: notificationPreferenceKey)
        UserDefaults.standard.set(onboarding.planAdjustmentConfirmationsEnabled, forKey: planAdjustmentConfirmationsKey)
        // email comes from the Apple JWT the auth server decoded — always present after sign-in
        let email = supabase.auth.currentUser?.email ?? appleEmailSeed ?? ""
        let insert = DBProfileInsert(
            authUserId: userID.uuidString,
            email: email,
            name: completedOnboarding.displayName,
            goal: completedOnboarding.supabaseGoal,
            experience: completedOnboarding.supabaseExperience,
            age: completedOnboarding.age,
            averageWeeklyDistanceKm: completedOnboarding.averageWeeklyDistanceKm,
            trainingDataSource: completedOnboarding.trainingDataSource?.rawValue,
            trainingDataUpdatedAt: completedOnboarding.trainingDataUpdatedAt.map(Self.profileDateFormatter.string(from:)),
            preferredTimes: completedOnboarding.preferredDays,
            daysPerWeek: completedOnboarding.weeklyRunDays,
            coachingStyle: completedOnboarding.supabaseCoachingStyle,
            onboardingComplete: true
        )
        print("[SupabaseSession] completeOnboarding upsert uid=\(userID) email=\(email)")
        do {
            let rows: [DBProfile] = try await supabase
                .from("profiles")
                .upsert(insert, onConflict: "auth_user_id")
                .select()
                .execute()
                .value
            print("[SupabaseSession] completeOnboarding upserted \(rows.count) row(s)")
            if let p = rows.first {
                profile = p
                hasCompletedOnboarding = true
                displayName = RunnerName.forSaving(p.name ?? completedOnboarding.displayName)
            }
        } catch {
            print("[SupabaseSession] completeOnboarding rich upsert error:", error)
            do {
                let rows: [DBProfile] = try await supabase
                    .from("profiles")
                    .upsert(DBProfileInsertLegacy(
                        authUserId: userID.uuidString,
                        email: email,
                        name: completedOnboarding.displayName,
                        goal: completedOnboarding.supabaseGoal,
                        experience: completedOnboarding.supabaseExperience,
                        preferredTimes: completedOnboarding.preferredDays,
                        daysPerWeek: completedOnboarding.weeklyRunDays,
                        coachingStyle: completedOnboarding.supabaseCoachingStyle,
                        onboardingComplete: true
                    ), onConflict: "auth_user_id")
                    .select()
                    .execute()
                    .value
                if let p = rows.first {
                    profile = p
                    hasCompletedOnboarding = true
                    displayName = RunnerName.forSaving(p.name ?? completedOnboarding.displayName)
                    lastAuthError = nil
                }
            } catch {
                lastAuthError = "Could not save onboarding. Check the profiles auth_user_id unique constraint and RLS policies."
                print("[SupabaseSession] completeOnboarding legacy upsert error:", error)
            }
        }
    }

    func signOut() async {
#if DEBUG
        if RunSmartDemoMode.isEnabled {
            configureDemoSession()
            return
        }
#endif
        // C7.10 AC5: remove only this device's push token while the session can still call the
        // server. Does nothing if this device never registered one (always the case with v2 off).
        await RemotePushRegistrar.shared.signOut()
        try? await supabase.auth.signOut()
        // A different runner may sign in next: the Strava connection belongs to this one.
        StravaConnectionService.shared.forgetTokens()
        StravaUploadCoordinator.shared.clearPending()
    }

    struct AccountDeletionError: LocalizedError {
        let message: String
        var errorDescription: String? { message }
    }

    /// Permanently deletes the user's account and all server-side data via the
    /// `delete_account` edge function (App Store Guideline 5.1.1(v)).
    func deleteAccount() async throws {
#if DEBUG
        if RunSmartDemoMode.isEnabled {
            throw AccountDeletionError(message: "Account deletion is disabled in Demo Mode. No real account or backend data exists in this simulator session.")
        }
#endif
        guard let accessToken = try? await supabase.auth.session.accessToken else {
            throw AccountDeletionError(message: "You need to be signed in to delete your account.")
        }
        // Local history is kept per account; the session is gone by the time it is cleared.
        let deletedAccountID = currentUserID?.uuidString

        struct DeleteAccountResponse: Decodable {
            let success: Bool?
            let error: String?
        }

        let client = URLSessionRunSmartAPIClient(
            baseURL: SupabaseManager.functionsBaseURL,
            accessToken: accessToken,
            additionalHeaders: ["apikey": SupabaseManager.supabasePublishableKey]
        )

        let response: DeleteAccountResponse
        do {
            response = try await client.send(
                RunSmartAPI.Endpoint(path: "delete_account", method: .post, body: Data("{}".utf8)),
                as: DeleteAccountResponse.self
            )
        } catch {
            print("[SupabaseSession] deleteAccount request failed:", error)
            // Network error mid-flight: the server may have deleted the profile anyway.
            // Reload profile — if it's gone, treat as success and sign out cleanly.
            if let uid = currentUserID {
                await loadProfile(userID: uid)
                if profile == nil {
                    await AhaMomentStore.shared.resetOnboardingMoments()
                    try? await supabase.auth.signOut(scope: .local)
                    clearSessionState(clearLocalData: true, deletedAccountID: deletedAccountID)
                    print("[SupabaseSession] deleteAccount: network error but profile gone — signed out")
                    return
                }
            }
            throw AccountDeletionError(message: "Could not reach the server. Check your connection and try again.")
        }

        guard response.success == true else {
            // Edge function returned an error. Check if profile is actually gone before surfacing it.
            if let uid = currentUserID {
                await loadProfile(userID: uid)
                if profile == nil {
                    await AhaMomentStore.shared.resetOnboardingMoments()
                    try? await supabase.auth.signOut(scope: .local)
                    clearSessionState(clearLocalData: true, deletedAccountID: deletedAccountID)
                    print("[SupabaseSession] deleteAccount: error response but profile gone — signed out")
                    return
                }
            }
            throw AccountDeletionError(message: response.error ?? "Account deletion failed. Please try again.")
        }

        await AhaMomentStore.shared.resetOnboardingMoments()

        // The auth user no longer exists server-side; drop the local session.
        try? await supabase.auth.signOut(scope: .local)
        clearSessionState(clearLocalData: true, deletedAccountID: deletedAccountID)
        print("[SupabaseSession] deleteAccount completed — local session cleared")
    }

    func rememberAppleProfile(displayName: String?, email: String?) {
        appleDisplayNameSeed = Self.trimmedNonEmpty(displayName)
        appleEmailSeed = Self.trimmedNonEmpty(email)
    }

    func setNotificationsEnabled(_ enabled: Bool) {
        onboardingProfile.notificationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: notificationPreferenceKey)
        objectWillChange.send()
        if !enabled {
            PushService.shared.cancelAllRunSmartReminders()
        }
    }

    func setPlanAdjustmentConfirmationsEnabled(_ enabled: Bool) {
        onboardingProfile.planAdjustmentConfirmationsEnabled = enabled
        UserDefaults.standard.set(enabled, forKey: planAdjustmentConfirmationsKey)
        objectWillChange.send()
        if !enabled {
            PushService.shared.cancelPlanAdjustmentConfirmation()
        }
    }

    /// Run history is stored per account. Screens, the widget and caches that read it reload
    /// for whichever account is now signed in (or none).
    private static func notifyRunHistoryAccountChanged() {
        NotificationCenter.default.post(name: .runSmartAccountDidChange, object: nil)
        NotificationCenter.default.post(name: .runSmartRunsDidChange, object: nil)
    }

    private func clearSessionState(clearLocalData: Bool = false, deletedAccountID: String? = nil) {
        isAuthenticated = false
        hasCompletedOnboarding = false
        profile = nil
        displayName = ""
        onboardingProfile = .empty
        // The spoken tone must not outlive the account that chose it.
        CoachingToneStore.save(CoachingTone.voiceTone(for: onboardingProfile.coachingTone))
        appleDisplayNameSeed = nil
        appleEmailSeed = nil
        lastAuthError = nil
        // Local history is not deleted on sign-out: unsynced runs wait in this account's store
        // until it signs in again. Any pre-1.3.2 history nobody claimed is set aside.
        // Signed-out screens do not read history, and the shell clears the widget.
        RunSmartLocalStore.shared.migrateLegacyHistory(ownerID: nil)
        // The run recorder hides another account's unfinished run.
        NotificationCenter.default.post(name: .runSmartAccountDidChange, object: nil)
        if clearLocalData {
            RunSmartLocalStore.shared.clearUserData(accountID: deletedAccountID)
            GarminBridge.shared.invalidateActivityCache()
            StravaConnectionService.shared.forgetTokens()
            StravaUploadCoordinator.shared.clearPending()
        }
    }

    private static let profileDateFormatter: ISO8601DateFormatter = {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return formatter
    }()

    private static func parseProfileDate(_ value: String) -> Date? {
        if let date = profileDateFormatter.date(from: value) { return date }
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: value)
    }

    private static func trimmedNonEmpty(_ value: String?) -> String? {
        guard let value else { return nil }
        let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

#if DEBUG
    private func configureDemoSession() {
        isAuthenticated = true
        hasCompletedOnboarding = true
        profile = nil
        displayName = RunSmartDemoData.runner.name
        isLoading = false
        lastAuthError = nil
        onboardingProfile = RunSmartDemoData.onboardingProfile
        // QA: `-RUNSMART_DEMO_NO_NAME` starts the demo as a runner who never gave a name.
        if ProcessInfo.processInfo.arguments.contains("-RUNSMART_DEMO_NO_NAME") {
            displayName = ""
            onboardingProfile.displayName = ""
        }
        CoachingToneStore.save(CoachingTone.voiceTone(for: onboardingProfile.coachingTone))
        appleDisplayNameSeed = RunSmartDemoData.runner.name
        appleEmailSeed = RunSmartDemoMode.email
    }
#endif
}
