import Foundation
import Supabase

/// What restoring the stored login told us.
enum SessionRestoreResult: Equatable {
    case signedIn(UUID)
    /// No answer: no connection, a timeout or a server problem. The login may still be good.
    case unreachable
    /// The server refused the login, or there is none. Only signing in helps.
    case rejected

    static func failure(_ error: Error) -> SessionRestoreResult {
        guard let error = error as? AuthError else { return .unreachable }
        switch error {
        case .sessionMissing:
            return .rejected
        case .api(_, _, _, let response):
            let status = response.statusCode
            return (400..<500).contains(status) && status != 408 && status != 429 ? .rejected : .unreachable
        default:
            return .unreachable
        }
    }
}

/// What asking the server for the runner's profile told us. "No answer" is never "no profile".
enum ProfileLoadResult: Equatable {
    case found
    case missing
    case failed
}

/// The one screen the app shows for a session state.
enum SessionScreen: Equatable {
    case launch
    case needsConnection
    case signedOut
    case onboarding
    case main

    static func resolve(
        isLoading: Bool,
        needsConnection: Bool,
        isAuthenticated: Bool,
        hasCompletedOnboarding: Bool,
        isSetupConfirmedMissing: Bool
    ) -> SessionScreen {
        if isLoading { return .launch }
        if needsConnection { return .needsConnection }
        guard isAuthenticated else { return .signedOut }
        if hasCompletedOnboarding { return .main }
        // Setup shows only when the server said it was never finished.
        return isSetupConfirmedMissing ? .onboarding : .launch
    }
}

/// Whether this launch is still waiting for the server. While it is, reads use what this phone
/// saved: a request can hang for 60 seconds.
enum RunSmartConnection {
    static var isOffline = false
}

/// Everything the session asks of the outside world, so tests can answer for it.
struct SessionBackend {
    var storedUserID: () -> UUID?
    var restore: () async throws -> UUID
    var fetchProfile: (UUID) async throws -> DBProfile?
    var offlineChanged: (Bool) -> Void
    var reconnected: () -> Void
    /// How long to wait for a silent server before opening from the saved setup.
    var openDelay: Duration = .seconds(3)
    /// How long to wait when there is no saved setup, before asking for a connection.
    var giveUpDelay: Duration = .seconds(12)
    var retryDelay: (Int) -> Duration = SessionBackend.liveRetryDelay

    static func liveRetryDelay(_ attempt: Int) -> Duration {
        let waits: [Duration] = [.seconds(5), .seconds(10), .seconds(20), .seconds(30)]
        return waits[min(max(0, attempt), waits.count - 1)]
    }

    static var live: SessionBackend {
        SessionBackend(
            storedUserID: { SupabaseManager.client.auth.currentUser?.id },
            restore: { try await SupabaseManager.client.auth.session.user.id },
            fetchProfile: { userID in
                let rows: [DBProfile] = try await SupabaseManager.client
                    .from("profiles")
                    .select()
                    .eq("auth_user_id", value: userID.uuidString)
                    .limit(1)
                    .execute()
                    .value
                return rows.first
            },
            offlineChanged: { RunSmartConnection.isOffline = $0 },
            reconnected: {
                SupabaseRunSmartServices.shared.forgetCachedPlan()
                NotificationCenter.default.post(name: .runSmartAccountDidChange, object: nil)
                NotificationCenter.default.post(name: .runSmartRunsDidChange, object: nil)
                NotificationCenter.default.post(name: .runSmartPlanDidChange, object: nil)
            }
        )
    }
}
