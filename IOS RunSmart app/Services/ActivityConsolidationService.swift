import Foundation

struct ActivityConsolidationGroup: Hashable {
    var id: String
    var canonicalRun: RecordedRun
    var runs: [RecordedRun]
}

enum ActivityConsolidationService {
    static func consolidatedRuns(_ runs: [RecordedRun], calendar: Calendar = .current) -> [RecordedRun] {
        groups(for: runs, calendar: calendar).map(\.canonicalRun)
    }

    /// Days of history the analytics read. Run load's base needs 120 days
    /// (`TrainingLoadCalculator.historyDays`), which also covers the 90-day
    /// threshold estimate. A shorter list makes missing history read as rest.
    static let analyticsLookbackDays = 120

    /// Consolidated training runs from the analytics window (not the 14-day screen list).
    static func analyticsRuns(
        _ runs: [RecordedRun],
        now: Date = Date(),
        calendar: Calendar = .current
    ) -> [RecordedRun] {
        userVisibleRecentRuns(runs, now: now, lookbackDays: analyticsLookbackDays, calendar: calendar).trainingRuns
    }

    /// The runs a list shows. A run saved in the app is always one of them, however short:
    /// the runner saw it saved. Short or odd imports stay hidden.
    static func userVisibleRecentRuns(
        _ runs: [RecordedRun],
        now: Date = Date(),
        lookbackDays: Int = 14,
        calendar: Calendar = .current
    ) -> [RecordedRun] {
        let start = calendar.date(byAdding: .day, value: -lookbackDays, to: now) ?? now.addingTimeInterval(TimeInterval(-lookbackDays * 86_400))
        let futureTolerance = now.addingTimeInterval(6 * 3_600)

        return groups(for: runs, calendar: calendar)
            .filter { group in
                let run = group.canonicalRun
                return run.startedAt >= start &&
                    run.startedAt <= futureTolerance &&
                    (group.runs.contains { $0.source == .runSmart } || isUserVisibleRun(run))
            }
            .map(\.canonicalRun)
    }

    static func canonicalRun(for target: RecordedRun, in runs: [RecordedRun], calendar: Calendar = .current) -> RecordedRun {
        let allRuns = runs.contains(where: { isSameStoredRun($0, target) }) ? runs : runs + [target]
        let grouped = groups(for: allRuns, calendar: calendar)
        // A heuristic match in an earlier group must never override this exact stored identity.
        let exact = grouped.first { group in group.runs.contains { isSameStoredRun($0, target) } }
        let fallback = grouped.first { group in
            (target.plannedWorkoutID == nil || group.runs.allSatisfy { $0.plannedWorkoutID == nil || $0.plannedWorkoutID == target.plannedWorkoutID }) &&
            group.runs.contains { matches($0, target, calendar: calendar) }
        }
        return (exact ?? fallback)?.canonicalRun
            ?? assignConsolidatedID(to: target, groupID: stableGroupID(for: [target], calendar: calendar))
    }

    static func groups(for runs: [RecordedRun], calendar: Calendar = .current) -> [ActivityConsolidationGroup] {
        var groups: [[RecordedRun]] = []
        let candidates = removingLikelyFragments(from: uniqueStoredRuns(runs), calendar: calendar)

        // App runs first: each opens its own group, then an import joins the one that started closest to it.
        for run in candidates.sorted(by: { ($0.source == .runSmart ? 0 : 1, $0.startedAt) < ($1.source == .runSmart ? 0 : 1, $1.startedAt) }) {
            func startGap(_ index: Int) -> TimeInterval {
                groups[index].map { abs($0.startedAt.timeIntervalSince(run.startedAt)) }.min() ?? .infinity
            }
            let index = groups.indices.filter { index in
                let group = groups[index]
                return (run.plannedWorkoutID == nil || group.allSatisfy { $0.plannedWorkoutID == nil || $0.plannedWorkoutID == run.plannedWorkoutID }) &&
                    group.contains(where: { matches($0, run, calendar: calendar) })
            }.min { startGap($0) < startGap($1) }
            if let index {
                groups[index].append(run)
            } else {
                groups.append([run])
            }
        }

        // The ID rounds the start and distance. When two groups round the same, the first keeps it.
        var usedIDs = Set<String>()
        func firstRun(_ runs: [RecordedRun]) -> RecordedRun { runs.min { $0.startedAt < $1.startedAt } ?? runs[0] }
        return groups.sorted { firstRun($0).startedAt < firstRun($1).startedAt }.map { runs in
            var groupID = stableGroupID(for: runs, calendar: calendar)
            if !usedIDs.insert(groupID).inserted {
                groupID += "-\(firstRun(runs).providerActivityID ?? firstRun(runs).id.uuidString)"
                usedIDs.insert(groupID)
            }
            let canonical = mergedCanonicalRun(from: runs, groupID: groupID)
            return ActivityConsolidationGroup(id: groupID, canonicalRun: canonical, runs: runs)
        }
        .sorted { $0.canonicalRun.startedAt > $1.canonicalRun.startedAt }
    }

    static func matches(_ lhs: RecordedRun, _ rhs: RecordedRun, calendar: Calendar = .current) -> Bool {
        guard !isSameStoredRun(lhs, rhs) else { return true }
        // Two runs saved in the app are two runs, however close. Merging them would leave one off the server.
        if lhs.source == .runSmart, rhs.source == .runSmart { return false }
        if let a = lhs.plannedWorkoutID, let b = rhs.plannedWorkoutID, a != b { return false }
        guard lhs.distanceMeters > 0 || rhs.distanceMeters > 0 else { return false }

        let startDelta = abs(lhs.startedAt.timeIntervalSince(rhs.startedAt))
        let overlap = min(lhs.endedAt, rhs.endedAt).timeIntervalSince(max(lhs.startedAt, rhs.startedAt))
        let distanceTolerance = max(250.0, min(lhs.distanceMeters, rhs.distanceMeters) * 0.08)
        let durationTolerance = max(180.0, min(lhs.movingTimeSeconds, rhs.movingTimeSeconds) * 0.10)
        let distanceDelta = abs(lhs.distanceMeters - rhs.distanceMeters)
        let durationDelta = abs(lhs.movingTimeSeconds - rhs.movingTimeSeconds)
        let sameLocalDay = calendar.isDate(lhs.startedAt, inSameDayAs: rhs.startedAt)

        return sameLocalDay &&
            startDelta <= 30 * 60 &&
            overlap >= -5 * 60 &&
            distanceDelta <= max(distanceTolerance, min(lhs.distanceMeters, rhs.distanceMeters) * 0.10) &&
            durationDelta <= max(durationTolerance, min(lhs.movingTimeSeconds, rhs.movingTimeSeconds) * 0.15)
    }

    /// The old list limits. Imports still need them to be listed, and every training decision reads them.
    static func isUserVisibleRun(_ run: RecordedRun) -> Bool {
        guard run.distanceMeters >= 1_000 else { return false }
        guard run.movingTimeSeconds >= 8 * 60 else { return false }

        let pace = run.averagePaceSecondsPerKm > 0
            ? run.averagePaceSecondsPerKm
            : run.movingTimeSeconds / max(run.distanceMeters / 1_000, 0.1)
        return pace >= 150 && pace <= 1_200
    }

    private static func uniqueStoredRuns(_ runs: [RecordedRun]) -> [RecordedRun] {
        var bestByKey: [String: RecordedRun] = [:]
        for run in runs {
            let key = storedRunKey(run)
            if let current = bestByKey[key] {
                bestByKey[key] = richnessScore(run) > richnessScore(current) ? run : current
            } else {
                bestByKey[key] = run
            }
        }
        return Array(bestByKey.values)
    }

    private static func removingLikelyFragments(from runs: [RecordedRun], calendar: Calendar) -> [RecordedRun] {
        runs.filter { run in
            !runs.contains { longer in
                isLikelyFragment(run, of: longer, calendar: calendar)
            }
        }
    }

    private static func isLikelyFragment(_ candidate: RecordedRun, of longer: RecordedRun, calendar: Calendar) -> Bool {
        guard candidate.source == .garmin, longer.source == .garmin else { return false }
        guard !isSameStoredRun(candidate, longer) else { return false }
        guard calendar.isDate(candidate.startedAt, inSameDayAs: longer.startedAt) else { return false }
        guard longer.distanceMeters >= max(candidate.distanceMeters * 2.5, candidate.distanceMeters + 1_000) else { return false }
        guard longer.movingTimeSeconds >= candidate.movingTimeSeconds * 1.5 else { return false }

        let overlap = min(candidate.endedAt, longer.endedAt).timeIntervalSince(max(candidate.startedAt, longer.startedAt))
        if overlap >= 0 { return true }

        let nearestBoundaryDelta = [
            abs(candidate.startedAt.timeIntervalSince(longer.startedAt)),
            abs(candidate.startedAt.timeIntervalSince(longer.endedAt)),
            abs(candidate.endedAt.timeIntervalSince(longer.startedAt)),
            abs(candidate.endedAt.timeIntervalSince(longer.endedAt))
        ].min() ?? .infinity

        return nearestBoundaryDelta <= 30 * 60
    }

    private static func mergedCanonicalRun(from runs: [RecordedRun], groupID: String) -> RecordedRun {
        var canonical = runs.max { richnessScore($0) < richnessScore($1) } ?? runs[0]
        canonical.consolidatedActivityID = groupID
        canonical.mergedSourceKeys = Array(Set(runs.flatMap { [$0.runSourceKey] + ($0.mergedSourceKeys ?? []) }))
            .sorted { ($0.sourceProvider, $0.sourceActivityID) < ($1.sourceProvider, $1.sourceActivityID) }
        let planIDs = Set(runs.compactMap(\.plannedWorkoutID))
        if planIDs.count == 1 { canonical.plannedWorkoutID = planIDs.first }
        if runs.contains(where: { $0.healthPlanLookupFailed == true }) { canonical.healthPlanLookupFailed = true }

        if canonical.routePoints.isEmpty,
           let routeRun = runs.max(by: { $0.routePoints.count < $1.routePoints.count }),
           !routeRun.routePoints.isEmpty {
            canonical.routePoints = routeRun.routePoints
        }

        if canonical.averageHeartRateBPM == nil,
           let heartRate = runs.compactMap(\.averageHeartRateBPM).first {
            canonical.averageHeartRateBPM = heartRate
        }

        if canonical.distanceMeters <= 0,
           let distance = runs.map(\.distanceMeters).max(), distance > 0 {
            canonical.distanceMeters = distance
        }

        if canonical.movingTimeSeconds <= 0,
           let movingTime = runs.map(\.movingTimeSeconds).max(), movingTime > 0 {
            canonical.movingTimeSeconds = movingTime
        }

        if canonical.averagePaceSecondsPerKm <= 0,
           canonical.distanceMeters > 0,
           canonical.movingTimeSeconds > 0 {
            canonical.averagePaceSecondsPerKm = canonical.movingTimeSeconds / (canonical.distanceMeters / 1_000)
        }

        return canonical
    }

    private static func assignConsolidatedID(to run: RecordedRun, groupID: String) -> RecordedRun {
        var copy = run
        copy.consolidatedActivityID = groupID
        return copy
    }

    private static func richnessScore(_ run: RecordedRun) -> Double {
        var score = 0.0
        if !run.routePoints.isEmpty { score += 5 }
        if run.averageHeartRateBPM != nil { score += 3 }
        if run.providerActivityID?.isEmpty == false { score += 2 }
        if run.distanceMeters > 0 { score += 1 }
        if run.movingTimeSeconds > 0 { score += 1 }
        if run.syncedAt != nil { score += 0.5 }

        switch run.source {
        case .garmin: score += 0.3
        case .healthKit: score += 0.2
        case .runSmart: score += 0.1
        }
        return score
    }

    private static func isSameStoredRun(_ lhs: RecordedRun, _ rhs: RecordedRun) -> Bool {
        if lhs.id == rhs.id { return true }
        guard let lhsProviderID = lhs.providerActivityID,
              let rhsProviderID = rhs.providerActivityID else { return false }
        return lhs.source == rhs.source && lhsProviderID == rhsProviderID
    }

    private static func storedRunKey(_ run: RecordedRun) -> String {
        if let providerID = run.providerActivityID, !providerID.isEmpty {
            return "\(run.source.rawValue)|\(providerID)"
        }
        return "\(run.source.rawValue)|\(run.id.uuidString)"
    }

    private static func stableGroupID(for runs: [RecordedRun], calendar: Calendar) -> String {
        let representative = runs.min(by: { $0.startedAt < $1.startedAt }) ?? runs[0]
        let roundedStart = roundedDate(representative.startedAt, toNearestSeconds: 5 * 60)
        let distanceBucket = Int((representative.distanceMeters / 250).rounded())
        return "activity-\(dateKey(roundedStart, calendar: calendar))-\(distanceBucket)"
    }

    private static func roundedDate(_ date: Date, toNearestSeconds seconds: TimeInterval) -> Date {
        Date(timeIntervalSince1970: (date.timeIntervalSince1970 / seconds).rounded() * seconds)
    }

    private static func dateKey(_ date: Date, calendar: Calendar) -> String {
        let components = calendar.dateComponents([.year, .month, .day, .hour, .minute], from: date)
        return String(
            format: "%04d%02d%02d-%02d%02d",
            components.year ?? 0,
            components.month ?? 0,
            components.day ?? 0,
            components.hour ?? 0,
            components.minute ?? 0
        )
    }
}

extension [RecordedRun] {
    /// The runs that training decisions read: long enough and at a believable pace.
    /// Lists show every run saved in the app; plans, load and Today's state must not react to a 300 m run.
    var trainingRuns: [RecordedRun] {
        filter(ActivityConsolidationService.isUserVisibleRun)
    }
}
