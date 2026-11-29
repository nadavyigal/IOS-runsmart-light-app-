import Foundation
import AuthenticationServices
import Supabase
import UIKit

// MARK: - Garmin OAuth bridge

final class GarminBridge: NSObject {
    static let shared = GarminBridge()

    /// Sent to the web gateway, which maps it to Garmin's registered HTTPS
    /// redirect and relays the result back here (see GarminOAuthCallback).
    private static let redirectURI = GarminOAuthCallback.appReturnURI

    private let supabase = SupabaseManager.client
    private var webAuthSession: ASWebAuthenticationSession?

    // Short-lived cache so rapid concurrent calls within one loadData() cycle
    // reuse the same Supabase result instead of firing N parallel queries.
    private var activityCache: [UUID: (rows: [DBGarminActivity], expiry: Date)] = [:]
    private static let cacheTTL: TimeInterval = 60

    private var garminGatewayURL: URL? {
        if let raw = Bundle.main.object(forInfoDictionaryKey: "RUNSMART_GARMIN_GATEWAY_URL") as? String,
           let url = URL(string: raw.trimmingCharacters(in: .whitespacesAndNewlines)),
           !raw.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return url
        }
        return nil
    }

    func connect() async throws {
        guard let authSession = try? await supabase.auth.session, !authSession.isExpired else {
            throw GarminError.notAuthenticated
        }

        guard garminGatewayURL != nil else {
            throw GarminError.gatewayFailed("Garmin gateway URL is not configured.")
        }

        let authUserID = authSession.user.id
        let numericUserID = try await garminUserID(authUserID: authUserID)

        let startURL = try await garminAuthorizationURL(
            authUserID: authUserID,
            numericUserID: numericUserID,
            accessToken: authSession.accessToken
        )

        let callback = GarminOAuthCallback.resolve(
            authorizationURL: startURL,
            supportsHTTPSCallback: Self.supportsHTTPSCallback
        )

        try await withCheckedThrowingContinuation { (rawContinuation: CheckedContinuation<Void, Error>) in
            // Two sessions can be created (HTTPS, then scheme fallback); resume once.
            let continuation = GarminResumeOnce(rawContinuation)
            let completion: ASWebAuthenticationSession.CompletionHandler = { callbackURL, error in
                if let error {
                    if (error as NSError).code == ASWebAuthenticationSessionError.canceledLogin.rawValue {
                        continuation.resume(throwing: GarminError.canceled)
                    } else {
                        continuation.resume(throwing: error)
                    }
                    return
                }
                guard let url = callbackURL, callback.matches(url) else {
                    continuation.resume(throwing: GarminError.gatewayFailed("Garmin authorization returned an unexpected callback."))
                    return
                }
                Task {
                    do {
                        try await self.completeAuthorizationCallback(url, accessToken: authSession.accessToken)
                        continuation.resume()
                    } catch {
                        continuation.resume(throwing: error)
                    }
                }
            }
            var webSession = Self.makeWebAuthSession(url: startURL, callback: callback, completion: completion)
            webSession.presentationContextProvider = self
            webSession.prefersEphemeralWebBrowserSession = true
            self.webAuthSession = webSession
            var started = webSession.start()
            if !started, case .https = callback {
                // HTTPS callback refused (for example, the associated domain is not
                // verified yet): fall back to the custom-scheme relay.
                webSession = Self.makeWebAuthSession(
                    url: startURL,
                    callback: .customScheme(GarminOAuthCallback.appScheme),
                    completion: completion
                )
                webSession.presentationContextProvider = self
                webSession.prefersEphemeralWebBrowserSession = true
                self.webAuthSession = webSession
                started = webSession.start()
            }
            if !started {
                continuation.resume(throwing: GarminError.gatewayFailed("Garmin sign-in could not be opened."))
            }
        }

        try await waitForConnectedAccount(authUserID: authUserID)
    }

    private static var supportsHTTPSCallback: Bool {
        if #available(iOS 17.4, *) { return true }
        return false
    }

    private static func makeWebAuthSession(
        url: URL,
        callback: GarminOAuthCallback,
        completion: @escaping ASWebAuthenticationSession.CompletionHandler
    ) -> ASWebAuthenticationSession {
        if #available(iOS 17.4, *) {
            switch callback {
            case .https(let host, let path):
                return ASWebAuthenticationSession(url: url, callback: .https(host: host, path: path), completionHandler: completion)
            case .customScheme(let scheme):
                return ASWebAuthenticationSession(url: url, callback: .customScheme(scheme), completionHandler: completion)
            }
        }
        return ASWebAuthenticationSession(
            url: url,
            callbackURLScheme: GarminOAuthCallback.appScheme,
            completionHandler: completion
        )
    }

    private func waitForConnectedAccount(authUserID: UUID, attempts: Int = 12) async throws {
        for attempt in 0..<attempts {
            if let connection = await connectionStatus(authUserID: authUserID),
               connection.status == "connected" {
                invalidateActivityCache()
                print("[GarminBridge] connect confirmed status=connected attempt=\(attempt + 1)")
                return
            }
            if attempt < attempts - 1 {
                try await Task.sleep(nanoseconds: 750_000_000)
            }
        }
        throw GarminError.notConnected
    }

    private func completeAuthorizationCallback(_ url: URL, accessToken: String) async throws {
        let components = URLComponents(url: url, resolvingAgainstBaseURL: false)
        let queryItems = components?.queryItems ?? []

        if let oauthError = queryItems.first(where: { $0.name == "error" })?.value, !oauthError.isEmpty {
            throw GarminError.gatewayFailed("Garmin authorization failed: \(oauthError)")
        }

        guard
            let code = queryItems.first(where: { $0.name == "code" })?.value,
            let state = queryItems.first(where: { $0.name == "state" || $0.name == "oauth_state" })?.value
        else {
            throw GarminError.gatewayFailed("Garmin authorization did not return the expected code and state.")
        }

        guard let callbackURL = garminGatewayURL?.garminCallbackEndpoint else {
            throw GarminError.gatewayFailed("Garmin gateway URL is not configured.")
        }

        var request = URLRequest(url: callbackURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")
        request.httpBody = try JSONEncoder().encode(GarminCallbackRequest(code: code, state: state))

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GarminError.gatewayFailed("Garmin callback gateway did not return a valid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GarminError.gatewayFailed(message?.isEmpty == false ? message! : "Garmin callback gateway returned \(http.statusCode).")
        }

        let payload = try JSONDecoder().decode(GarminCallbackResponse.self, from: data)
        guard payload.success else {
            throw GarminError.gatewayFailed(payload.error ?? "Garmin callback gateway did not confirm the connection.")
        }
    }

    private func garminUserID(authUserID: UUID) async throws -> Int? {
        let rows: [GarminProfileIdentity] = try await supabase
            .from("profiles")
            .select("id,auth_user_id")
            .eq("auth_user_id", value: authUserID.uuidString)
            .limit(1)
            .execute()
            .value
        return rows.first?.numericUserID
    }

    private func garminAuthorizationURL(authUserID: UUID, numericUserID: Int?, accessToken: String) async throws -> URL {
        guard let gatewayURL = garminGatewayURL else {
            throw GarminError.gatewayFailed("Garmin gateway URL is not configured.")
        }
        var request = URLRequest(url: gatewayURL)
        request.httpMethod = "POST"
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("Bearer \(accessToken)", forHTTPHeaderField: "Authorization")

        let redirectURI = Self.redirectURI
        request.httpBody = try JSONEncoder().encode(
            GarminConnectRequest(
                userID: numericUserID,
                authUserId: authUserID.uuidString,
                redirectURI: redirectURI
            )
        )

        let (data, response) = try await URLSession.shared.data(for: request)
        guard let http = response as? HTTPURLResponse else {
            throw GarminError.gatewayFailed("Garmin gateway did not return a valid response.")
        }
        guard (200..<300).contains(http.statusCode) else {
            let message = String(data: data, encoding: .utf8)?.trimmingCharacters(in: .whitespacesAndNewlines)
            throw GarminError.gatewayFailed(message?.isEmpty == false ? message! : "Garmin gateway returned \(http.statusCode).")
        }

        let payload = try JSONDecoder().decode(GarminConnectResponse.self, from: data)
        guard payload.success, let authURL = payload.authURL, let url = URL(string: authURL) else {
            throw GarminError.gatewayFailed(payload.error ?? "Garmin gateway did not return an authorization URL.")
        }
        return url
    }

    func recentActivities(authUserID: UUID, limit: Int = 10) async -> [DBGarminActivity] {
        // Serve from cache when fresh — prevents N concurrent queries per loadData() cycle.
        if let cached = activityCache[authUserID], Date() < cached.expiry {
            return Array(Self.uniqueActivities(cached.rows).prefix(limit))
        }

        do {
            let fetchLimit = max(limit, 30) // cache a generous slice to serve all callers
            let rows: [DBGarminActivity] = try await supabase
                .from("garmin_activities_deduped")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .order("start_time", ascending: false)
                .limit(fetchLimit)
                .execute()
                .value
            print("[GarminBridge] recentActivities deduped rows=\(rows.count)")
            activityCache[authUserID] = (rows: rows, expiry: Date().addingTimeInterval(Self.cacheTTL))
            return Array(Self.uniqueActivities(rows).prefix(limit))
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] recentActivities deduped view error:", error)
            }
            return await recentActivitiesFromBaseTable(authUserID: authUserID, limit: limit)
        }
    }

    func invalidateActivityCache() {
        activityCache.removeAll()
    }

    func latestDailyMetrics(authUserID: UUID) async -> DBGarminDailyMetrics? {
        do {
            let rows: [DBGarminDailyMetrics] = try await supabase
                .from("garmin_daily_metrics_deduped")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .order("date", ascending: false)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] latestDailyMetrics deduped view error:", error)
            }
            return await latestDailyMetricsFromBaseTable(authUserID: authUserID)
        }
    }

    func dailyMetrics(authUserID: UUID, lastDays: Int) async -> [DBGarminDailyMetrics] {
        let limit = max(1, lastDays)
        do {
            let rows: [DBGarminDailyMetrics] = try await supabase
                .from("garmin_daily_metrics_deduped")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .order("date", ascending: false)
                .limit(limit)
                .execute()
                .value
            return rows.sorted(by: { $0.date < $1.date })
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] dailyMetrics deduped view error:", error)
            }
            return await dailyMetricsFromBaseTable(authUserID: authUserID, lastDays: limit)
        }
    }

    private func recentActivitiesFromBaseTable(authUserID: UUID, limit: Int) async -> [DBGarminActivity] {
        do {
            let rows: [DBGarminActivity] = try await supabase
                .from("garmin_activities")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .order("start_time", ascending: false)
                .limit(limit * 3)
                .execute()
                .value
            let unique = Self.uniqueActivities(rows)
            print("[GarminBridge] recentActivities base fallback rows=\(rows.count) unique=\(unique.count)")
            return Array(unique.prefix(limit))
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] recentActivities base fallback error:", error)
            }
            return []
        }
    }

    private func latestDailyMetricsFromBaseTable(authUserID: UUID) async -> DBGarminDailyMetrics? {
        do {
            let rows: [DBGarminDailyMetrics] = try await supabase
                .from("garmin_daily_metrics")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .order("date", ascending: false)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] latestDailyMetrics base fallback error:", error)
            }
            return nil
        }
    }

    private func dailyMetricsFromBaseTable(authUserID: UUID, lastDays: Int) async -> [DBGarminDailyMetrics] {
        do {
            let rows: [DBGarminDailyMetrics] = try await supabase
                .from("garmin_daily_metrics")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .order("date", ascending: false)
                .limit(lastDays)
                .execute()
                .value
            return rows.sorted(by: { $0.date < $1.date })
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] dailyMetrics base fallback error:", error)
            }
            return []
        }
    }

    func activityRoutePoints(activityID: String, authUserID: UUID) async -> [RunRoutePoint] {
        do {
            let rows: [DBGarminActivityPoint] = try await supabase
                .from("garmin_activity_points")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .eq("activity_id", value: activityID)
                .order("sequence", ascending: true)
                .execute()
                .value

            return rows.enumerated().map { index, row in
                RunRoutePoint(
                    latitude: row.latitude,
                    longitude: row.longitude,
                    timestamp: row.timestamp.flatMap(Self.parseISO8601) ?? Date().addingTimeInterval(Double(index)),
                    horizontalAccuracy: row.horizontalAccuracy ?? 0,
                    altitude: row.altitude
                )
            }
        } catch {
            if !(error is CancellationError) {
                print("[GarminBridge] activityRoutePoints error:", error)
            }
            return []
        }
    }

    func connectionStatus(authUserID: UUID) async -> DBGarminConnection? {
        do {
            let rows: [DBGarminConnection] = try await supabase
                .from("garmin_connections")
                .select()
                .eq("auth_user_id", value: authUserID.uuidString)
                .limit(1)
                .execute()
                .value
            return rows.first
        } catch { return nil }
    }

    private static func parseISO8601(_ string: String) -> Date? {
        let formatter = ISO8601DateFormatter()
        formatter.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let date = formatter.date(from: string) { return date }
        formatter.formatOptions = [.withInternetDateTime]
        return formatter.date(from: string)
    }

    private static func uniqueActivities(_ rows: [DBGarminActivity]) -> [DBGarminActivity] {
        var seen = Set<String>()
        return rows.filter { activity in
            guard !seen.contains(activity.activityId) else { return false }
            seen.insert(activity.activityId)
            return true
        }
    }
}

private struct DBGarminActivityPoint: Codable {
    let activityId: String
    let sequence: Int?
    let latitude: Double
    let longitude: Double
    let timestamp: String?
    let horizontalAccuracy: Double?
    let altitude: Double?

    enum CodingKeys: String, CodingKey {
        case activityId = "activity_id"
        case sequence
        case latitude
        case longitude
        case timestamp
        case horizontalAccuracy = "horizontal_accuracy"
        case altitude
    }
}

/// Resumes a continuation at most once.
private final class GarminResumeOnce {
    private var continuation: CheckedContinuation<Void, Error>?

    init(_ continuation: CheckedContinuation<Void, Error>) {
        self.continuation = continuation
    }

    func resume() {
        continuation?.resume()
        continuation = nil
    }

    func resume(throwing error: Error) {
        continuation?.resume(throwing: error)
        continuation = nil
    }
}

extension GarminBridge: ASWebAuthenticationPresentationContextProviding {
    func presentationAnchor(for session: ASWebAuthenticationSession) -> ASPresentationAnchor {
        UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first(where: { $0.activationState == .foregroundActive })?
            .keyWindow ?? UIWindow()
    }
}

private struct GarminConnectRequest: Encodable {
    let userID: Int?
    let authUserId: String
    let redirectURI: String

    enum CodingKeys: String, CodingKey {
        case userID = "userId"
        case authUserId
        case redirectURI = "redirectUri"
    }

    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encodeIfPresent(userID, forKey: .userID)
        try container.encode(authUserId, forKey: .authUserId)
        try container.encode(redirectURI, forKey: .redirectURI)
    }
}

private struct GarminConnectResponse: Decodable {
    let success: Bool
    let authURL: String?
    let error: String?

    enum CodingKeys: String, CodingKey {
        case success
        case authURL = "authUrl"
        case error
    }
}

private struct GarminCallbackRequest: Encodable {
    let code: String
    let state: String
}

private struct GarminCallbackResponse: Decodable {
    let success: Bool
    let error: String?
}

private extension URL {
    var garminCallbackEndpoint: URL {
        guard var components = URLComponents(url: self, resolvingAgainstBaseURL: false) else {
            return self
        }
        if components.path.hasSuffix("/connect") {
            components.path = String(components.path.dropLast("/connect".count)) + "/callback"
        } else if !components.path.hasSuffix("/callback") {
            components.path = components.path.trimmingCharacters(in: CharacterSet(charactersIn: "/")) + "/callback"
            if !components.path.hasPrefix("/") {
                components.path = "/" + components.path
            }
        }
        components.query = nil
        components.fragment = nil
        return components.url ?? self
    }
}

private struct GarminProfileIdentity: Decodable {
    let numericUserID: Int?

    enum CodingKeys: String, CodingKey {
        case id
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let int = try? c.decode(Int.self, forKey: .id) {
            numericUserID = int
        } else if let string = try? c.decode(String.self, forKey: .id), let int = Int(string) {
            numericUserID = int
        } else {
            numericUserID = nil
        }
    }
}

enum GarminError: LocalizedError {
    case notAuthenticated
    case missingProfile
    case canceled
    case notConnected
    case gatewayFailed(String)

    var errorDescription: String? {
        switch self {
        case .notAuthenticated: "Sign in before connecting Garmin."
        case .missingProfile: "Finish RunSmart onboarding before connecting Garmin."
        case .canceled: "Garmin connection was canceled."
        case .notConnected: "Garmin authorization finished in the browser, but RunSmart has not received a connected account yet. Return to the app and tap Connect again."
        case .gatewayFailed(let message): message
        }
    }
}
