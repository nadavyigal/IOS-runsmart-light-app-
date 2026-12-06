import Foundation

/// How the Garmin sign-in sheet recognises the end of the flow.
///
/// Garmin accepts only the registered HTTPS redirect. The web gateway puts it in
/// the authorization URL's `redirect_uri`.
/// - iOS 17.4+: the sheet catches that HTTPS URL directly. This needs the
///   `webcredentials:` associated domain for the host (RunSmart.entitlements) and
///   the matching `webcredentials` entry in the site's AASA file.
/// - iOS 17.0-17.3: the HTTPS callback page hands `code` + `state` to
///   `runsmart://garmin/callback`, which the sheet catches by its scheme.
/// If the gateway still returns a custom-scheme redirect, the scheme path is used.
nonisolated enum GarminOAuthCallback: Equatable, Sendable {
    case https(host: String, path: String)
    case customScheme(String)

    static let appScheme = "runsmart"
    /// The app return URL the web gateway allowlists for the relay.
    static let appReturnURI = "runsmart://garmin/callback"

    static func resolve(authorizationURL: URL, supportsHTTPSCallback: Bool) -> GarminOAuthCallback {
        guard supportsHTTPSCallback,
              let redirect = URLComponents(url: authorizationURL, resolvingAgainstBaseURL: false)?
                .queryItems?
                .first(where: { $0.name == "redirect_uri" })?
                .value,
              let components = URLComponents(string: redirect),
              components.scheme?.lowercased() == "https",
              let host = components.host, !host.isEmpty,
              !components.path.isEmpty
        else {
            return .customScheme(appScheme)
        }
        return .https(host: host, path: components.path)
    }

    func matches(_ url: URL) -> Bool {
        switch self {
        case .https(let host, let path):
            // An HTTPS session can only finish on its own HTTPS URL. The app
            // relay belongs to the custom-scheme session.
            return url.scheme?.lowercased() == "https"
                && url.host?.lowercased() == host.lowercased()
                && url.path == path
        case .customScheme:
            return Self.isAppReturn(url)
        }
    }

    static func isAppReturn(_ url: URL) -> Bool {
        url.scheme?.caseInsensitiveCompare(appScheme) == .orderedSame
            && url.host?.lowercased() == "garmin"
            && (url.path == "/callback" || url.path == "/connected")
    }
}

/// Starts the Garmin sign-in sheet, falling back from the HTTPS callback to the
/// custom-scheme relay when the HTTPS session cannot start.
///
/// Each session gets its own completion, validated against the callback of
/// that session. A completion from a session that did not start, or that was
/// replaced by the fallback, is ignored. At most one outcome is delivered.
nonisolated final class GarminCallbackSessionRunner: @unchecked Sendable {
    typealias Completion = @Sendable (URL?, Error?) -> Void
    /// Creates and starts a session for the callback. Returns whether it started.
    typealias Starter = (_ callback: GarminOAuthCallback, _ completion: @escaping Completion) -> Bool

    enum Outcome {
        case callback(URL)
        case canceled
        case failed(Error)
        case unexpectedCallback
        case couldNotStart
    }

    private let lock = NSLock()
    private var activeAttempt = 0
    private var startedAttempt: Int?
    private var finished = false
    /// Completions that arrived before their session's `start()` returned.
    private var early: [Int: (URL?, Error?)] = [:]
    private let isCancellation: (Error) -> Bool
    private let finish: (Outcome) -> Void

    init(isCancellation: @escaping (Error) -> Bool, finish: @escaping (Outcome) -> Void) {
        self.isCancellation = isCancellation
        self.finish = finish
    }

    func run(primary: GarminOAuthCallback, start: Starter) {
        if attempt(primary, start: start) { return }
        if case .https = primary,
           attempt(.customScheme(GarminOAuthCallback.appScheme), start: start) {
            return
        }
        deliver(.couldNotStart)
    }

    private func attempt(_ callback: GarminOAuthCallback, start: Starter) -> Bool {
        let id: Int = lock.withLock {
            activeAttempt += 1
            return activeAttempt
        }
        let started = start(callback) { url, error in
            self.complete(attempt: id, callback: callback, url: url, error: error)
        }
        let buffered: (URL?, Error?)? = lock.withLock {
            if started { startedAttempt = id }
            return early.removeValue(forKey: id)
        }
        if started, let buffered {
            resolve(callback: callback, url: buffered.0, error: buffered.1)
        }
        return started
    }

    private func complete(attempt id: Int, callback: GarminOAuthCallback, url: URL?, error: Error?) {
        let accept: Bool = lock.withLock {
            guard id == activeAttempt else { return false }
            guard startedAttempt == id else {
                early[id] = (url, error)
                return false
            }
            return true
        }
        if accept { resolve(callback: callback, url: url, error: error) }
    }

    private func resolve(callback: GarminOAuthCallback, url: URL?, error: Error?) {
        if let error {
            deliver(isCancellation(error) ? .canceled : .failed(error))
        } else if let url, callback.matches(url) {
            deliver(.callback(url))
        } else {
            deliver(.unexpectedCallback)
        }
    }

    private func deliver(_ outcome: Outcome) {
        let first: Bool = lock.withLock {
            guard !finished else { return false }
            finished = true
            return true
        }
        if first { finish(outcome) }
    }
}
