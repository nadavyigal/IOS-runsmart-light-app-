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
    /// The server has not answered since this launch, and the app is open from what this phone saved.
    @Published private(set) var isOffline = false
    /// The server does not answer and this phone has nothing saved to open with.
    @Published private(set) var needsConnection = false
    /// The server said this account never finished setup. Nothing else may show setup.
    @Published private(set) var isSetupConfirmedMissing = false
    /// This launch opened from the saved setup. Stays true after the connection is back.
    @Published private(set) var openedOffline = false
    /// Goes up each time the server answers after a launch that had to wait for it.
    @Published private(set) var reconnectCount = 0

    let supabase = SupabaseManager.client

    private(set) var onboardingProfile: OnboardingProfile = .empty
    private let notificationPreferenceKey = "runsmart.notifications.enabled"
    private let planAdjustmentConfirmationsKey = "runsmart.notifications.planAdjustmentConfirmations"
    private var appleDisplayNameSeed: String?
    private var appleEmailSeed: String?

    private let backend: SessionBackend
    private let store: RunSmartLocalStore
    /// The account the setup in memory belongs to.
    private var setupOwnerID: UUID?
    /// Goes up with every save of the setup, so a profile read that started before it is ignored.
    private var setupRevision = 0
    private var didUseStartupRestore = false
    private var connectTask: Task<Void, Never>?
    private var deadlineTask: Task<Void, Never>?

    var screen: SessionScreen {
        .resolve(
            isLoading: isLoading, needsConnection: needsConnection, isAuthenticated: isAuthenticated,
            hasCompletedOnboarding: hasCompletedOnboarding, isSetupConfirmedMissing: isSetupConfirmedMissing
        )
    }

    /// Starts nothing. Tests call `connect()` themselves.
    init(backend: SessionBackend, store: RunSmartLocalStore) {
        self.backend = backend
        self.store = store
    }

    init() {
        backend = .live
        store = .shared
#if DEBUG
        if RunSmartDemoMode.isEnabled {
            configureDemoSession()
            return
        }
#endif
        // Resolve the checkpoint before any auth callback can replace the stored session.
        if RunCheckpointStore.shared.migrateLegacyCheckpoint(startupOwnerID: supabase.auth.currentUser?.id.uuidString) {
            Self.notifyRunHistoryAccountChanged()
        }
        Task { await initialize() }
    }

    var currentUserID: UUID? {
#if DEBUG
        if RunSmartDemoMode.isEnabled { return RunSmartDemoMode.userID }
#endif
        return backend.storedUserID()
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

    // Share restoration with incoming auth links, without caching the identity
    // across shell instances or letting a link replace the startup session.
    private lazy var startupIdentity = Task<SessionRestoreResult, Never> { @MainActor [store, backend] in
        guard !RunSmartDemoMode.isEnabled else { return .rejected }
        var result = SessionRestoreResult.unreachable
        _ = await store.restoreStartupHistory {
            do {
                let id = try await backend.restore()
                result = .signedIn(id)
                return id
            } catch {
                result = .failure(error)
                return nil
            }
        }
        return result
    }

    func initialize() async {
#if DEBUG
        guard !RunSmartDemoMode.isEnabled else {
            configureDemoSession()
            return
        }
#endif
        connect() // Does not wait, so sign-in and sign-out below are heard during a slow restore.

        for await (event, session) in supabase.auth.authStateChanges {
            switch event {
            case .signedIn:
                if let s = session, !s.isExpired {
                    await MainActor.run {
                        isAuthenticated = true
                        lastAuthError = nil
                        // A fresh sign-in is not proof of owning the phone's old history.
                        store.migrateLegacyHistory(ownerID: nil)
                        Self.notifyRunHistoryAccountChanged()
                        connect()
                    }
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
        _ = await startupIdentity.value

        if let message = RunSmartAuthCallback.errorMessage(from: url) {
            lastAuthError = message
            isLoading = false
            return
        }

        do {
            _ = try await supabase.auth.session(from: url)
            isAuthenticated = true
            lastAuthError = nil
            store.migrateLegacyHistory(ownerID: nil)
            Self.notifyRunHistoryAccountChanged()
            isLoading = false
            connect()
        } catch {
            lastAuthError = "CoachRunner could not finish signing you in. Please return to sign in and try again."
            isLoading = false
            print("[SupabaseSession] Auth callback failed:", type(of: error))
        }
    }

    // MARK: - Connecting

    /// Asks the server for the login and the profile, and keeps asking until it answers.
    /// Returns at once. Without an answer the app opens from the saved setup, if there is one.
    func connect() {
        stopConnecting()
        if let setupOwnerID, setupOwnerID != currentUserID { resetSetup() }
        connectTask = Task { [weak self] in
            var attempt = 0
            while !Task.isCancelled {
                guard let delay = await self?.tryToConnect(attempt: attempt) else { return }
                attempt += 1
                try? await Task.sleep(for: delay)
            }
        }
        deadlineTask = Task { [weak self, openDelay = backend.openDelay, giveUpDelay = backend.giveUpDelay] in
            try? await Task.sleep(for: openDelay)
            guard !Task.isCancelled else { return }
            self?.serverIsSilent(askForConnection: false)
            try? await Task.sleep(for: giveUpDelay - openDelay)
            guard !Task.isCancelled else { return }
            self?.serverIsSilent(askForConnection: true)
        }
    }

    func stopConnecting() {
        connectTask?.cancel()
        connectTask = nil
        deadlineTask?.cancel()
        deadlineTask = nil
    }

    /// One attempt. Returns how long to wait before the next one, or nil when there is an answer.
    private func tryToConnect(attempt: Int) async -> Duration? {
        let restored = await restoreSession()
        guard !Task.isCancelled else { return nil }
        switch restored {
        case .rejected:
            endRejectedSession()
            return nil
        case .unreachable:
            openWithoutServer()
        case .signedIn(let id):
            // Another account signed in meanwhile: its own sign-in event connects again.
            guard currentUserID == id else { break }
            if !isAuthenticated { isAuthenticated = true }
            let loaded = await loadProfile(userID: id)
            guard !Task.isCancelled else { return nil }
            if loaded != .failed {
                finishConnecting()
                return nil
            }
            if currentUserID == id { openWithoutServer() }
        }
        return backend.retryDelay(attempt)
    }

    /// The first restore also decides who owns history from before 1.3.2.
    private func restoreSession() async -> SessionRestoreResult {
        guard didUseStartupRestore else {
            didUseStartupRestore = true
            return await startupIdentity.value
        }
        do { return .signedIn(try await backend.restore()) } catch { return .failure(error) }
    }

    private var isOpen: Bool { hasCompletedOnboarding || isSetupConfirmedMissing }

    private func serverIsSilent(askForConnection: Bool) {
        guard !isOpen else { return }
        openWithoutServer(askForConnection: askForConnection)
    }

    /// Opens from what this phone saved. An app that is already open only learns it is offline.
    private func openWithoutServer(askForConnection: Bool = true) {
        guard !isOpen else {
            setOffline(true)
            return
        }
        guard let userID = currentUserID else {
            if askForConnection { finishLoading() }
            return
        }
        guard var saved = store.loadFinishedSetup(for: userID) else {
            guard askForConnection else { return }
            needsConnection = true
            finishLoading()
            return
        }
        saved.notificationsEnabled = notificationSwitch(notificationPreferenceKey)
        saved.planAdjustmentConfirmationsEnabled = notificationSwitch(planAdjustmentConfirmationsKey)
        setupOwnerID = userID
        onboardingProfile = saved
        displayName = saved.displayName
        CoachingToneStore.save(CoachingTone.voiceTone(for: saved.coachingTone))
        setOffline(true)
        openedOffline = true
        needsConnection = false
        // Signed in first: the shell's tasks start on the setup flag and check this one.
        isAuthenticated = true
        hasCompletedOnboarding = true
        finishLoading()
    }

    private func finishConnecting() {
        let hadToWait = isOffline || needsConnection
        deadlineTask?.cancel()
        needsConnection = false
        setOffline(false)
        finishLoading()
        if hadToWait {
            backend.reconnected()
            reconnectCount += 1
        }
    }

    /// The login is no longer valid. Unlike a sign-out, the stored history keeps its owner and an
    /// error an auth link just reported stays visible.
    private func endRejectedSession() {
        deadlineTask?.cancel()
        if isAuthenticated || setupOwnerID != nil {
            resetSetup()
            isAuthenticated = false
            CoachingToneStore.save(CoachingTone.voiceTone(for: onboardingProfile.coachingTone))
            if !isLoading { Self.notifyRunHistoryAccountChanged() }
        }
        needsConnection = false
        setOffline(false)
        finishLoading()
    }

    private func finishLoading() {
        guard isLoading else { return }
        isLoading = false
        Self.notifyRunHistoryAccountChanged()
    }

    private func setOffline(_ offline: Bool) {
        guard isOffline != offline else { return }
        isOffline = offline
        backend.offlineChanged(offline)
    }

    /// Forgets one account's setup in memory. What the phone saved for it stays.
    private func resetSetup() {
        setupOwnerID = nil
        setupRevision += 1
        hasCompletedOnboarding = false
        isSetupConfirmedMissing = false
        needsConnection = false
        setOffline(false)
        profile = nil
        displayName = ""
        onboardingProfile = .empty
    }

    private func notificationSwitch(_ key: String) -> Bool {
        UserDefaults.standard.object(forKey: key) as? Bool ?? true
    }

    @discardableResult
    func loadProfile(userID: UUID) async -> ProfileLoadResult {
        let revision = setupRevision
        let row: DBProfile?
        do {
            row = try await backend.fetchProfile(userID)
        } catch {
            print("[SupabaseSession] loadProfile error:", error)
            return .failed
        }
        guard currentUserID == userID else { return .failed }
        // The runner saved a newer setup while this read was on its way.
        guard setupRevision == revision else { return hasCompletedOnboarding ? .found : .failed }
        setupOwnerID = userID
        lastAuthError = nil
        guard let p = row else {
            store.clearFinishedSetup(for: userID)
            profile = nil
            isSetupConfirmedMissing = true
            hasCompletedOnboarding = false
            displayName = appleDisplayNameSeed ?? ""
            onboardingProfile.displayName = appleDisplayNameSeed ?? ""
            return .missing
        }
        profile = p
        displayName = RunnerName.forSaving(p.name)
        onboardingProfile = OnboardingProfile(
            displayName: RunnerName.forSaving(p.name),
            goal: p.goal,
            experience: p.experience,
            age: p.age,
            averageWeeklyDistanceKm: p.averageWeeklyDistanceKm,
            trainingDataSource: p.trainingDataSource.flatMap(TrainingDataSource.init(rawValue:)),
            trainingDataUpdatedAt: p.trainingDataUpdatedAt.flatMap(Self.parseProfileDate),
            weeklyRunDays: p.daysPerWeek,
            preferredDays: p.preferredTimes,
            units: "Metric",
            coachingTone: CoachingTone.displayLabel(for: p.coachingStyle ?? "Motivating"),
            notificationsEnabled: notificationSwitch(notificationPreferenceKey),
            planAdjustmentConfirmationsEnabled: notificationSwitch(planAdjustmentConfirmationsKey)
        )
        CoachingToneStore.save(CoachingTone.voiceTone(for: onboardingProfile.coachingTone))
        isSetupConfirmedMissing = !p.onboardingComplete
        hasCompletedOnboarding = p.onboardingComplete
        if p.onboardingComplete {
            store.saveFinishedSetup(onboardingProfile, for: userID)
        } else {
            store.clearFinishedSetup(for: userID)
        }
        return .found
    }

    /// The server saved a finished setup: keep it for the next launch without a connection.
    private func setupWasSaved(_ row: DBProfile, setup: OnboardingProfile, userID: UUID) {
        guard currentUserID == userID else { return }
        setupRevision += 1
        setupOwnerID = userID
        profile = row
        isSetupConfirmedMissing = false
        hasCompletedOnboarding = true
        displayName = RunnerName.forSaving(row.name ?? setup.displayName)
        store.saveFinishedSetup(setup, for: userID)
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
        setupRevision += 1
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
                setupWasSaved(p, setup: completedOnboarding, userID: userID)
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
                    setupWasSaved(p, setup: completedOnboarding, userID: userID)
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
        guard let ownerID = currentUserID, let session = try? await supabase.auth.session,
              session.user.id == ownerID else {
            throw AccountDeletionError(message: "You need to be signed in to delete your account.")
        }
        struct DeleteAccountResponse: Decodable {
            let success: Bool?
            let error: String?
        }

        let client = URLSessionRunSmartAPIClient(
            baseURL: SupabaseManager.functionsBaseURL,
            accessToken: session.accessToken,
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
            if await confirmsAccountIsGone(ownerID: ownerID) {
                await completeAccountDeletion(ownerID: ownerID)
                print("[SupabaseSession] deleteAccount: network error but profile gone — signed out")
                return
            }
            throw AccountDeletionError(message: "Could not reach the server. Check your connection and try again.")
        }

        guard response.success == true else {
            // Edge function returned an error. Check if profile is actually gone before surfacing it.
            if await confirmsAccountIsGone(ownerID: ownerID) {
                await completeAccountDeletion(ownerID: ownerID)
                print("[SupabaseSession] deleteAccount: error response but profile gone — signed out")
                return
            }
            throw AccountDeletionError(message: response.error ?? "Account deletion failed. Please try again.")
        }

        await completeAccountDeletion(ownerID: ownerID)
        print("[SupabaseSession] deleteAccount completed")
    }

    /// True only when the server says the profile is gone. "No answer" must never wipe local data.
    func confirmsAccountIsGone(ownerID: UUID) async -> Bool {
        guard currentUserID == ownerID else { return false }
        let result = await loadProfile(userID: ownerID)
        return result == .missing && currentUserID == ownerID
    }

    private func completeAccountDeletion(ownerID: UUID) async {
        store.clearUserData(accountID: ownerID.uuidString)
        Self.notifyRunHistoryAccountChanged()
        guard currentUserID == nil || currentUserID == ownerID else { return }
        GarminBridge.shared.invalidateActivityCache()
        StravaConnectionService.shared.forgetTokens()
        StravaUploadCoordinator.shared.clearPending()
        await AhaMomentStore.shared.resetOnboardingMoments()
        if currentUserID == ownerID { try? await supabase.auth.signOut(scope: .local) }
        if currentUserID == nil { clearSessionState() }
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

    private func clearSessionState() {
        stopConnecting()
        resetSetup()
        isAuthenticated = false
        // The spoken tone must not outlive the account that chose it.
        CoachingToneStore.save(CoachingTone.voiceTone(for: onboardingProfile.coachingTone))
        appleDisplayNameSeed = nil
        appleEmailSeed = nil
        lastAuthError = nil
        isLoading = false
        // Local history is not deleted on sign-out: unsynced runs wait in this account's store
        // until it signs in again. Any pre-1.3.2 history nobody claimed is set aside.
        // Signed-out screens do not read history, and the shell clears the widget.
        store.migrateLegacyHistory(ownerID: nil)
        Self.notifyRunHistoryAccountChanged()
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
