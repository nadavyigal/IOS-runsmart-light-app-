import StoreKit
import UIKit

@MainActor
enum AppStoreReviewPrompt {
    private static let prefix = "runsmart.appStoreReview."
    private static let promptedKey = prefix + "promptedAfterFirstRun"
    private static let countKey = prefix + "completedRuns"
    private static let milestoneKey = prefix + "lastMilestone"
    private static let dateKey = prefix + "lastRequestDate"
    private static let cooldown: TimeInterval = 30 * 86_400

    /// Called once per distinct completed run. Only count historical completions on upgrade.
    static func recordCompletion(
        defaults: UserDefaults,
        previousRuns: @autoclosure () -> Int,
        now: Date = Date()
    ) {
        let previous = defaults.object(forKey: countKey) as? Int ?? previousRuns()
        defaults.set(previous + 1, forKey: countKey)

        // Older builds saved no date. Give those users a full quiet period on upgrade.
        if defaults.bool(forKey: promptedKey), defaults.object(forKey: dateKey) == nil {
            defaults.set(1, forKey: milestoneKey)
            defaults.set(now, forKey: dateKey)
        }
    }

    static func scheduleAfterRun(defaults: UserDefaults) {
        Task { @MainActor in
            do {
                try await Task.sleep(for: .milliseconds(1500))
            } catch { return }

            requestIfEligible(defaults: defaults, activeScene: {
                UIApplication.shared.connectedScenes
                    .compactMap { $0 as? UIWindowScene }
                    .first { $0.activationState == .foregroundActive }
            }, request: { AppStore.requestReview(in: $0) })
        }
    }

    static func requestIfEligible<Scene>(
        defaults: UserDefaults,
        now: Date = Date(),
        activeScene: () -> Scene?,
        request: (Scene) -> Void
    ) {
        // Keep a blocked milestone pending until another run. Never queue catch-up requests.
        let count = defaults.integer(forKey: countKey)
        guard let milestone = [1, 3, 6].last(where: { $0 <= count }),
              milestone > defaults.integer(forKey: milestoneKey) else { return }
        if let last = defaults.object(forKey: dateKey) as? Date,
           now.timeIntervalSince(last) < cooldown { return }

        guard let scene = activeScene() else { return }
        request(scene) // StoreKit decides whether to show anything.
        defaults.set(true, forKey: promptedKey)
        defaults.set(milestone, forKey: milestoneKey)
        defaults.set(now, forKey: dateKey)
    }
}
