import Foundation

/// Training-load math shared with the web app (spec: web repo
/// `specs/runsmart-training-analytics.md`).
///
/// Reference implementation: web `v0/scripts/analytics/load_vectors.py`.
/// This file and web `v0/lib/analytics/trainingLoad.ts` must reproduce the
/// shared vectors (`IOS RunSmart appTests/Fixtures/load-vectors.json`, a
/// byte-identical copy of the web file). Change the Python first, regenerate,
/// then update both ports.
nonisolated enum TrainingAnalytics {
    enum Constants {
        static let earthRadiusMeters = 6_371_000.0
        static let maxSegmentSeconds = 30.0
        static let maxSpeedMps = 10.0
        static let gradeLimit = 0.45
        static let rollingSeconds = 30
        static let minSeriesSeconds = 60
        static let ratioCap = 1.5
        static let rpeThreshold = 7.0
        static let baseDays = 42.0
        static let recentDays = 7.0
        static let thresholdWindowSeconds = 2_700
        static let thresholdMaxRunSeconds = 4_500.0
    }

    static let bestEffortSeconds = [60, 300, 600, 1_200, 1_800, 3_600]
    static let bestEffortMeters = [1_000, 5_000, 10_000]

    struct Point: Hashable, Sendable {
        /// Seconds from any fixed origin.
        var t: Double
        var lat: Double
        var lon: Double
        var alt: Double?
    }

    enum LoadMethod: String, Codable, Hashable, Sendable {
        case pace
        case heartRate = "heart_rate"
        case rpe
        case none
    }

    struct LoadInput: Hashable, Sendable {
        var movingSeconds: Double
        var hillAdjustedSpeed: Double? = nil
        var thresholdSpeed: Double? = nil
        var averageHR: Double? = nil
        var thresholdHR: Double? = nil
        var rpe: Int? = nil
    }

    struct LoadResult: Hashable, Sendable {
        var load: Double?
        var method: LoadMethod
    }

    struct TrendPoint: Hashable, Sendable {
        var base: Double
        var recent: Double
        var freshness: Double
        var ratio: Double?
        var weeklyRamp: Double?
    }

    struct ThresholdRun: Sendable {
        var movingSeconds: Double
        var distanceMeters: Double
        var averageHR: Double?
        var route: [Point]?
    }

    struct ThresholdEstimate: Hashable, Sendable {
        var thresholdSpeed: Double?
        var thresholdHR: Double?
    }

    struct BestEfforts: Hashable, Sendable {
        var bySeconds: [Int: Double?]
        var byMeters: [Int: Int?]
    }

    // MARK: - Geometry and grade

    static func haversineMeters(_ lat1: Double, _ lon1: Double, _ lat2: Double, _ lon2: Double) -> Double {
        let p1 = lat1 * .pi / 180
        let p2 = lat2 * .pi / 180
        let dp = p2 - p1
        let dl = (lon2 - lon1) * .pi / 180
        let a = pow(sin(dp / 2), 2) + cos(p1) * cos(p2) * pow(sin(dl / 2), 2)
        return 2 * Constants.earthRadiusMeters * asin(sqrt(a))
    }

    /// Energy cost of running on grade `g` relative to flat (Minetti et al. 2002).
    static func gradeCostFactor(_ g: Double) -> Double {
        let cost = 155.4 * pow(g, 5) - 30.4 * pow(g, 4) - 43.3 * pow(g, 3) + 46.3 * pow(g, 2) + 19.5 * g + 3.6
        return cost / 3.6
    }

    /// One value per second of valid movement: grade-adjusted and raw speed (m/s).
    static func perSecondSeries(_ points: [Point]) -> (adjusted: [Double], raw: [Double]) {
        var adjusted: [Double] = []
        var raw: [Double] = []
        guard points.count > 1 else { return (adjusted, raw) }
        for i in 1..<points.count {
            let prev = points[i - 1]
            let cur = points[i]
            let dt = cur.t - prev.t
            if dt <= 0 || dt > Constants.maxSegmentSeconds { continue }
            let d = haversineMeters(prev.lat, prev.lon, cur.lat, cur.lon)
            let v = d / dt
            if v > Constants.maxSpeedMps { continue }
            var g = 0.0
            if let a0 = prev.alt, let a1 = cur.alt, d >= 1 {
                g = max(-Constants.gradeLimit, min(Constants.gradeLimit, (a1 - a0) / d))
            }
            let n = max(1, Int(floor(dt + 0.5)))
            let vAdjusted = v * gradeCostFactor(g)
            adjusted.append(contentsOf: repeatElement(vAdjusted, count: n))
            raw.append(contentsOf: repeatElement(v, count: n))
        }
        return (adjusted, raw)
    }

    // MARK: - Per-run metrics

    /// Hill-adjusted speed in m/s, or nil when there is under a minute of usable GPS.
    static func hillAdjustedSpeed(_ points: [Point]) -> Double? {
        let adjusted = perSecondSeries(points).adjusted
        guard adjusted.count >= Constants.minSeriesSeconds else { return nil }
        let w = Constants.rollingSeconds
        var window = adjusted[0..<w].reduce(0, +)
        var rolling: [Double] = [window / Double(w)]
        rolling.reserveCapacity(adjusted.count - w + 1)
        for i in w..<adjusted.count {
            window += adjusted[i] - adjusted[i - w]
            rolling.append(window / Double(w))
        }
        let sum4 = rolling.reduce(0) { $0 + pow($1, 4) }
        return pow(sum4 / Double(rolling.count), 0.25)
    }

    static func bestWindowSpeed(_ raw: [Double], seconds: Int) -> Double? {
        guard seconds > 0, raw.count >= seconds else { return nil }
        var window = raw[0..<seconds].reduce(0, +)
        var best = window
        if raw.count > seconds {
            for i in seconds..<raw.count {
                window += raw[i] - raw[i - seconds]
                best = max(best, window)
            }
        }
        return best / Double(seconds)
    }

    static func bestDistanceSeconds(_ raw: [Double], meters: Double) -> Int? {
        var cum: [Double] = [0]
        cum.reserveCapacity(raw.count + 1)
        for v in raw { cum.append(cum[cum.count - 1] + v) }
        var best: Int?
        var j = 0
        guard cum.count > 1 else { return nil }
        for k in 1..<cum.count {
            while j < k && cum[k] - cum[j + 1] >= meters { j += 1 }
            if cum[k] - cum[j] >= meters {
                let span = k - j
                best = best.map { min($0, span) } ?? span
            }
        }
        return best
    }

    static func bestEfforts(_ points: [Point]) -> BestEfforts {
        let raw = perSecondSeries(points).raw
        var bySeconds: [Int: Double?] = [:]
        var byMeters: [Int: Int?] = [:]
        for s in bestEffortSeconds { bySeconds[s] = bestWindowSpeed(raw, seconds: s) }
        for m in bestEffortMeters { byMeters[m] = bestDistanceSeconds(raw, meters: Double(m)) }
        return BestEfforts(bySeconds: bySeconds, byMeters: byMeters)
    }

    /// 100 points = one hour at threshold effort. Method order: pace, heart rate, effort rating, none.
    static func runLoad(_ input: LoadInput) -> LoadResult {
        guard input.movingSeconds > 0 else { return LoadResult(load: nil, method: .none) }
        let hours = input.movingSeconds / 3600
        let ratio: Double
        let method: LoadMethod
        if let ts = input.thresholdSpeed, ts > 0, let adj = input.hillAdjustedSpeed, adj > 0 {
            ratio = min(adj / ts, Constants.ratioCap)
            method = .pace
        } else if let thr = input.thresholdHR, thr > 0, let hr = input.averageHR, hr > 0 {
            ratio = min(hr / thr, Constants.ratioCap)
            method = .heartRate
        } else if let rpe = input.rpe, (1...10).contains(rpe) {
            ratio = Double(rpe) / Constants.rpeThreshold
            method = .rpe
        } else {
            return LoadResult(load: nil, method: .none)
        }
        return LoadResult(load: hours * ratio * ratio * 100, method: method)
    }

    // MARK: - Trends

    /// Base (42-day) and recent (7-day) exponentially weighted load, one point per day, oldest first.
    static func loadTrends(_ dailyLoads: [Double]) -> [TrendPoint] {
        var out: [TrendPoint] = []
        out.reserveCapacity(dailyLoads.count)
        var bases: [Double] = []
        var base = 0.0
        var recent = 0.0
        for (i, load) in dailyLoads.enumerated() {
            let prevBase = base
            let prevRecent = recent
            base = prevBase + (load - prevBase) / Constants.baseDays
            recent = prevRecent + (load - prevRecent) / Constants.recentDays
            bases.append(base)
            out.append(TrendPoint(
                base: base,
                recent: recent,
                freshness: prevBase - prevRecent,
                ratio: base > 0 ? recent / base : nil,
                weeklyRamp: i >= 7 ? base - bases[i - 7] : nil
            ))
        }
        return out
    }

    // MARK: - Thresholds

    /// Threshold estimate from the runner's own best ~45-minute efforts. Rough; show as "estimated".
    static func estimateThresholds(_ runs: [ThresholdRun]) -> ThresholdEstimate {
        var speeds: [Double] = []
        var hrs: [Double] = []
        for run in runs {
            let moving = run.movingSeconds
            let wholeRun = moving >= Double(Constants.thresholdWindowSeconds) && moving <= Constants.thresholdMaxRunSeconds
            if let route = run.route, !route.isEmpty,
               let best = bestWindowSpeed(perSecondSeries(route).raw, seconds: Constants.thresholdWindowSeconds), best > 0 {
                speeds.append(best)
            }
            if wholeRun && run.distanceMeters > 0 { speeds.append(run.distanceMeters / moving) }
            if wholeRun, let hr = run.averageHR, hr > 0 { hrs.append(hr) }
        }
        return ThresholdEstimate(thresholdSpeed: speeds.max(), thresholdHR: hrs.max())
    }
}

extension TrainingAnalytics.Point {
    /// Route points as seconds from the run's first fix. A point that starts a new segment
    /// (after a pause) is moved past the 30 s gap rule, so the pause is never counted as movement.
    nonisolated static func from(_ route: [RunRoutePoint]) -> [TrainingAnalytics.Point] {
        guard let origin = route.first?.timestamp else { return [] }
        var pauseOffset = 0.0
        return route.enumerated().map { index, point in
            if index > 0, point.startsNewSegment == true {
                pauseOffset += TrainingAnalytics.Constants.maxSegmentSeconds + 1
            }
            return TrainingAnalytics.Point(
                t: point.timestamp.timeIntervalSince(origin) + pauseOffset,
                lat: point.latitude,
                lon: point.longitude,
                alt: point.altitude
            )
        }
    }
}
