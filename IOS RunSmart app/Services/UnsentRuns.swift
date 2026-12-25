import Foundation

/// Runs saved in the app that never reached the server. The upload right after a run is tried once,
/// so a run recorded without a connection waits here until the next reconnect or foreground.
enum UnsentRuns {
    /// The same limit as the queue of finished plan workouts.
    static let maxAge: TimeInterval = RunWorkoutLinkOutbox.maxAge

    static func pending(in stored: [RecordedRun], now: Date = Date(), isHidden: (RecordedRun) -> Bool) -> [RecordedRun] {
        stored
            .filter {
                $0.source == .runSmart && $0.syncedAt == nil && !isHidden($0)
                    && now.timeIntervalSince($0.startedAt) <= maxAge
            }
            .sorted { $0.startedAt < $1.startedAt }
    }

    /// Sends them oldest first and stops at the first one that fails: the rest would fail too.
    /// A run an import already stands for is left alone, as the first upload does.
    static func send(
        stored: () -> [RecordedRun],
        now: Date = Date(),
        isHidden: (RecordedRun) -> Bool,
        recent: () async -> [RecordedRun],
        upload: (RecordedRun) async -> Void
    ) async {
        let waiting = pending(in: stored(), now: now, isHidden: isHidden)
        guard !waiting.isEmpty else { return }
        let recent = await recent()
        for run in waiting {
            // The runner may have removed it, or its first upload may have landed, while this waited.
            guard pending(in: stored(), now: now, isHidden: isHidden).contains(where: { $0.id == run.id }) else { continue }
            guard ActivityConsolidationService.canonicalRun(for: run, in: recent).id == run.id else { continue }
            await upload(run)
            guard stored().first(where: { $0.id == run.id })?.syncedAt != nil else { return }
        }
    }
}
