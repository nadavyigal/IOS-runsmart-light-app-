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
            let isExpectedHTTPS = url.scheme?.lowercased() == "https"
                && url.host?.lowercased() == host.lowercased()
                && url.path == path
            return isExpectedHTTPS || Self.isAppReturn(url)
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
