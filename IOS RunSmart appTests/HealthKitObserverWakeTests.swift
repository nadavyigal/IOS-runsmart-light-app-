import XCTest
@testable import IOS_RunSmart_app

final class HealthKitObserverWakeTests: XCTestCase {
    nonisolated private final class Counter: @unchecked Sendable {
        private let lock = NSLock()
        private var value = 0
        func increment() { lock.lock(); value += 1; lock.unlock() }
        var count: Int { lock.lock(); defer { lock.unlock() }; return value }
    }

    private struct ObserverFailure: Error {}

    func testCompletionIsCalledOnceAfterASuccessfulSync() async {
        let completions = Counter()
        let syncs = Counter()

        await HealthKitObserverWake.handle(
            observerError: nil,
            budget: .seconds(5),
            sync: { syncs.increment() },
            completion: { completions.increment() }
        )

        XCTAssertEqual(syncs.count, 1)
        XCTAssertEqual(completions.count, 1)
    }

    func testCompletionIsCalledWithoutSyncingWhenTheObserverFails() async {
        let completions = Counter()
        let syncs = Counter()

        await HealthKitObserverWake.handle(
            observerError: ObserverFailure(),
            sync: { syncs.increment() },
            completion: { completions.increment() }
        )

        XCTAssertEqual(syncs.count, 0)
        XCTAssertEqual(completions.count, 1)
    }

    func testCompletionIsCalledWhenTheSyncRunsPastTheBudget() async {
        let completions = Counter()
        let started = Date()

        await HealthKitObserverWake.handle(
            observerError: nil,
            budget: .milliseconds(50),
            sync: { try? await Task.sleep(for: .seconds(2)) },
            completion: { completions.increment() }
        )

        XCTAssertEqual(completions.count, 1)
        XCTAssertLessThan(Date().timeIntervalSince(started), 1.5)
    }

    func testCompletionIsNeverCalledTwice() async {
        let completions = Counter()

        await HealthKitObserverWake.handle(
            observerError: nil,
            budget: .milliseconds(20),
            sync: { try? await Task.sleep(for: .milliseconds(80)) },
            completion: { completions.increment() }
        )
        try? await Task.sleep(for: .milliseconds(150))

        XCTAssertEqual(completions.count, 1)
    }
}
