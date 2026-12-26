import Combine
import Foundation

/// The reminder choice on the first-run sheet. The sheet closes only when the reminder is set
/// or the runner says "Not now".
@MainActor
final class FirstRunActivationModel: ObservableObject {
    @Published private(set) var problem: FirstRunReminderResult?
    @Published private(set) var isAsking = false

    private let schedule: () async -> FirstRunReminderResult
    private let isAllowed: () async -> Bool
    private let onScheduled: () -> Void
    private let onNotNow: () -> Void

    init(
        schedule: @escaping () async -> FirstRunReminderResult,
        isAllowed: @escaping () async -> Bool,
        onScheduled: @escaping () -> Void,
        onNotNow: @escaping () -> Void
    ) {
        self.schedule = schedule
        self.isAllowed = isAllowed
        self.onScheduled = onScheduled
        self.onNotNow = onNotNow
    }

    func remindMe() async {
        guard !isAsking else { return }
        isAsking = true
        problem = nil
        let result = await schedule()
        isAsking = false
        if result == .scheduled {
            onScheduled()
        } else {
            problem = result
        }
    }

    func notNow() {
        onNotNow()
    }

    /// The runner may have turned notifications on in iPhone Settings.
    func returnedToApp() async {
        guard problem == .notAllowed, await isAllowed() else { return }
        problem = nil
    }
}
