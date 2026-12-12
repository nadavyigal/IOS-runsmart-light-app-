import Foundation

/// Which app recorded a workout that reached us through Apple Health.
///
/// Local and analytics only: it is never uploaded and never shown in the UI.
/// Attribution stays "Apple Health" for every HealthKit row (decision
/// 2026-06-22; see the policy note in HealthKitSyncService). We use it to
/// learn how many runners already sync Garmin, Strava or Apple Watch runs
/// through Health, and later for cross-source dedupe.
nonisolated enum HealthKitSourceApp: String, Codable, Sendable, CaseIterable {
    case appleWatch = "apple_watch"
    case garminConnect = "garmin_connect"
    case strava
    case runsmart
    case other

    static func classify(bundleIdentifier: String?, appBundleIdentifier: String? = Bundle.main.bundleIdentifier) -> HealthKitSourceApp {
        guard let raw = bundleIdentifier?.trimmingCharacters(in: .whitespacesAndNewlines).lowercased(),
              !raw.isEmpty else { return .other }

        if let app = appBundleIdentifier?.lowercased(), !app.isEmpty,
           raw == app || raw.hasPrefix(app + ".") {
            return .runsmart
        }
        // Apple Watch and iPhone Workout write as com.apple.health.<device UUID>.
        // Plain com.apple.Health is a workout typed into the Health app by hand: other.
        if raw.hasPrefix("com.apple.health.") || raw.hasPrefix("com.apple.workout") {
            return .appleWatch
        }
        if raw.hasPrefix("com.garmin.") { return .garminConnect }
        if raw.hasPrefix("com.strava.") { return .strava }
        return .other
    }
}
