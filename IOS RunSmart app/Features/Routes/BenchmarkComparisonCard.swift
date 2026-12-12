import SwiftUI

struct BenchmarkComparisonLoaderView: View {
    @Environment(\.runSmartServices) private var services
    var run: RecordedRun?

    @State private var state: BenchmarkComparisonLoadState = .loading
    @State private var refreshRevision = 0

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            switch state {
            case .loading:
                ProgressView("Loading route comparison…")
                    .frame(maxWidth: .infinity)
            case .comparison(let comparison):
                BenchmarkComparisonCard(comparison: comparison)
            case .status(let status):
                BenchmarkComparisonStatusCard(status: status)
            }
        }
        .task(id: LoadID(run: run, revision: refreshRevision)) {
            let loaded = await BenchmarkComparisonLoading.load(
                run: run,
                matchRoute: { await services.matchRoute(for: $0) },
                comparison: { await services.benchmarkComparison(for: $0) }
            )
            guard !Task.isCancelled else { return }
            state = loaded
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRoutesDidChange)) { _ in
            refreshRevision += 1
        }
        .onReceive(NotificationCenter.default.publisher(for: .runSmartRunsDidChange)) { _ in
            refreshRevision += 1
        }
    }

    private struct LoadID: Hashable {
        var run: RecordedRun?
        var revision: Int
    }
}

/// Read-only loading keeps route/run notifications from producing a notification loop.
/// Matching is refreshed every time: a previous no-match can become a benchmark after saving
/// a route, and a previous match can disappear when that route is deleted.
enum BenchmarkComparisonLoading {
    static func load(
        run: RecordedRun?,
        matchRoute: (RecordedRun) async -> RouteMatchResult?,
        comparison: (RecordedRun) async -> BenchmarkRouteComparison?
    ) async -> BenchmarkComparisonLoadState {
        guard var run else {
            return .status(.runUnavailable)
        }

        if run.routePoints.isEmpty {
            return .status(.noRouteData)
        }

        if run.routePoints.count < RouteMatchingService.minimumRoutePoints {
            return .status(.weakGPS)
        }

        run.routeMatchResult = await matchRoute(run)

        guard let match = run.routeMatchResult else {
            return .status(.noBenchmark)
        }

        switch match.confidence {
        case .possibleMatch:
            return .status(.weakGPS)
        case .noMatch:
            return .status(.noBenchmark)
        case .matched, .routeVariant:
            break
        }

        if let loaded = await comparison(run) {
            return .comparison(loaded)
        }
        return .status(.noBenchmark)
    }
}

enum BenchmarkComparisonLoadState: Hashable {
    case loading
    case comparison(BenchmarkRouteComparison)
    case status(BenchmarkComparisonStatus)
}

enum BenchmarkComparisonStatus: Hashable {
    case runUnavailable
    case noRouteData
    case weakGPS
    case noBenchmark

    var title: String {
        switch self {
        case .runUnavailable:
            return "Route comparison unavailable"
        case .noRouteData:
            return "No benchmark comparison"
        case .weakGPS:
            return "Benchmark confidence is low"
        case .noBenchmark:
            return "No benchmark route matched"
        }
    }

    var message: String {
        switch self {
        case .runUnavailable:
            return "The report is saved, but its original run could not be loaded. Route comparisons need the recorded GPS route."
        case .noRouteData:
            return "This activity does not include enough map data for route matching. The run is saved, but CoachRunner will not compare it to a benchmark."
        case .weakGPS:
            return "GPS shape was not strong enough for a trustworthy benchmark comparison, so CoachRunner is not showing pace or PB deltas."
        case .noBenchmark:
            return "Save this route as a benchmark, or run an existing benchmark route, to unlock repeatable comparisons."
        }
    }

    var symbol: String {
        switch self {
        case .runUnavailable:
            return "map"
        case .noRouteData:
            return "map"
        case .weakGPS:
            return "location.slash"
        case .noBenchmark:
            return "flag"
        }
    }

    var tint: Color {
        switch self {
        case .weakGPS:
            return .accentEnergy
        case .runUnavailable, .noRouteData, .noBenchmark:
            return .textSecondary
        }
    }
}

private struct BenchmarkComparisonStatusCard: View {
    var status: BenchmarkComparisonStatus

    var body: some View {
        RunSmartPanel(cornerRadius: 22, padding: 16, accent: status.tint) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: status.symbol)
                    .font(.title3.weight(.bold))
                    .foregroundStyle(status.tint)
                    .frame(width: 34, height: 34)
                    .background(status.tint.opacity(0.12), in: Circle())

                VStack(alignment: .leading, spacing: 5) {
                    Text(status.title)
                        .font(.headingMD)
                        .foregroundStyle(Color.textPrimary)
                    Text(status.message)
                        .font(.bodyMD)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

struct BenchmarkComparisonCard: View {
    var comparison: BenchmarkRouteComparison

    private var insights: [String] {
        BenchmarkComparisonPresentation.insights(for: comparison)
    }

    var body: some View {
        RunSmartPanel(cornerRadius: 22, padding: 16, accent: .accentPrimary) {
            VStack(alignment: .leading, spacing: 14) {
                header

                LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 10) {
                    BenchmarkMetricTile(
                        title: "Previous",
                        value: previousValue,
                        detail: previousDetail,
                        symbol: "clock.arrow.circlepath",
                        tint: .accentRecovery
                    )
                    BenchmarkMetricTile(
                        title: comparison.currentPerformance.isRouteVariant ? "Best Pace" : "Route PB",
                        value: pbValue,
                        detail: pbDetail,
                        symbol: "flag.checkered",
                        tint: .accentPrimary
                    )
                    BenchmarkMetricTile(
                        title: "Month Avg",
                        value: BenchmarkComparisonPresentation.paceLabel(comparison.monthlyAverage.averagePaceSecondsPerKm),
                        detail: monthlyDetail,
                        symbol: "calendar",
                        tint: .accentEnergy
                    )
                    BenchmarkMetricTile(
                        title: "Trend",
                        value: BenchmarkComparisonPresentation.trendLabel(comparison.recentTrend),
                        detail: trendDetail,
                        symbol: "chart.line.uptrend.xyaxis",
                        tint: trendTint
                    )
                }

                VStack(alignment: .leading, spacing: 8) {
                    ForEach(insights, id: \.self) { insight in
                        Label(insight, systemImage: "sparkle")
                            .font(.bodyMD)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }

                if !comparison.hasEnoughHistory {
                    Text("Comparisons get sharper after one more matched run on this benchmark route.")
                        .font(.caption)
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }

                ProgressShareButton(payload: .benchmark(comparison))
            }
        }
        .onAppear {
            Analytics.trackBenchmarkViewed(
                hasHistory: comparison.hasEnoughHistory,
                comparisonType: BenchmarkComparisonPresentation.confidenceLabel(comparison.matchConfidence)
            )
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("Benchmark comparison for \(comparison.routeName)")
    }

    private var header: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "chart.line.uptrend.xyaxis.circle.fill")
                .font(.title2)
                .foregroundStyle(Color.accentPrimary)
                .frame(width: 34, height: 34)
                .background(Color.accentPrimary.opacity(0.12), in: Circle())

            VStack(alignment: .leading, spacing: 4) {
                Text("Benchmark Route")
                    .font(.labelLG)
                    .foregroundStyle(Color.accentPrimary)
                Text(comparison.routeName)
                    .font(.headingMD)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Spacer(minLength: 8)

            StatusChip(
                text: chipText,
                tint: .accentPrimary
            )
        }
    }

    private var chipText: String {
        if comparison.matchConfidence == .routeVariant, let delta = comparison.currentDistanceDeltaMeters {
            return "Variant \(BenchmarkComparisonPresentation.distanceDeltaLabel(delta))"
        }
        return BenchmarkComparisonPresentation.confidenceLabel(comparison.matchConfidence)
    }

    private var previousValue: String {
        guard let previous = comparison.previousPerformance else { return "First run" }
        if comparison.comparesPace {
            return BenchmarkComparisonPresentation.paceDeltaLabel(
                current: comparison.currentPerformance.paceSecondsPerKm,
                baseline: previous.paceSecondsPerKm
            )
        }
        return BenchmarkComparisonPresentation.deltaLabel(
            current: comparison.currentPerformance.durationSeconds,
            baseline: previous.durationSeconds
        )
    }

    private var previousDetail: String {
        guard let previous = comparison.previousPerformance else { return "No prior route match" }
        if comparison.comparesPace {
            return "vs \(BenchmarkComparisonPresentation.paceLabel(previous.paceSecondsPerKm)) /km"
        }
        return "vs \(BenchmarkComparisonPresentation.durationLabel(previous.durationSeconds))"
    }

    // Only the run itself being a variant hides route time; a full-route run after a
    // variant still shows its real route PB.
    private var pbValue: String {
        if comparison.currentPerformance.isRouteVariant {
            return BenchmarkComparisonPresentation.paceLabel(comparison.allTimeAverage.bestPaceSecondsPerKm)
        }
        return BenchmarkComparisonPresentation.durationLabel(comparison.personalBest.durationSeconds)
    }

    private var pbDetail: String {
        if comparison.currentPerformance.isRouteVariant {
            let isBest = comparison.currentPerformance.paceSecondsPerKm <= comparison.allTimeAverage.bestPaceSecondsPerKm + 0.5
            return isBest ? "New best" : "Best on route"
        }
        return comparison.personalBest.runID == comparison.currentPerformance.runID ? "New best" : "Best effort"
    }

    private var monthlyDetail: String {
        let count = comparison.monthlyAverage.runCount
        if comparison.monthlyAverage.hasEnoughData {
            return "\(count) runs this month"
        }
        return count == 1 ? "1 run this month" : "Needs more runs"
    }

    private var trendDetail: String {
        switch comparison.recentTrend {
        case .improving: "Recent pace is moving up"
        case .steady: "Recent pace is stable"
        case .slowing: "Recent pace is slower"
        case .notEnoughData: "Needs more history"
        }
    }

    private var trendTint: Color {
        switch comparison.recentTrend {
        case .improving: .accentPrimary
        case .steady: .accentRecovery
        case .slowing: .accentEnergy
        case .notEnoughData: .textSecondary
        }
    }
}

private struct BenchmarkMetricTile: View {
    var title: String
    var value: String
    var detail: String
    var symbol: String
    var tint: Color

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 6) {
                Image(systemName: symbol)
                    .font(.caption.bold())
                    .foregroundStyle(tint)
                Text(title.uppercased())
                    .font(.labelSM)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.76)
            }

            Text(value)
                .font(.metricXS)
                .foregroundStyle(Color.textPrimary)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(0.70)

            Text(detail)
                .font(.caption)
                .foregroundStyle(Color.textTertiary)
                .lineLimit(2)
                .minimumScaleFactor(0.82)
        }
        .frame(maxWidth: .infinity, minHeight: 104, alignment: .topLeading)
        .padding(12)
        .background(Color.surfaceCard.opacity(0.72), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).stroke(Color.border, lineWidth: 1))
    }
}

#if DEBUG
#Preview {
    BenchmarkComparisonCard(
        comparison: BenchmarkRouteComparison(
            routeID: RunSmartPreviewData.savedRouteIDs.0,
            routeName: "Park Loop",
            matchConfidence: .matched,
            currentPerformance: BenchmarkRunPerformance(
                runID: UUID(),
                source: .runSmart,
                startedAt: Date(),
                durationSeconds: 1_545,
                paceSecondsPerKm: 297,
                averageHeartRateBPM: 146
            ),
            previousPerformance: BenchmarkRunPerformance(
                runID: UUID(),
                source: .garmin,
                startedAt: Date().addingTimeInterval(-86_400 * 7),
                durationSeconds: 1_580,
                paceSecondsPerKm: 304,
                averageHeartRateBPM: 149
            ),
            personalBest: BenchmarkRunPerformance(
                runID: UUID(),
                source: .runSmart,
                startedAt: Date().addingTimeInterval(-86_400 * 3),
                durationSeconds: 1_540,
                paceSecondsPerKm: 296,
                averageHeartRateBPM: 145
            ),
            allTimeAverage: BenchmarkPerformanceAverage(
                routeID: RunSmartPreviewData.savedRouteIDs.0,
                runCount: 4,
                averageDurationSeconds: 1_590,
                averagePaceSecondsPerKm: 306,
                bestPaceSecondsPerKm: 296,
                averageHeartRateBPM: 147
            ),
            monthlyAverage: MonthlyBenchmarkAverage(
                routeID: RunSmartPreviewData.savedRouteIDs.0,
                monthStart: Date(),
                runCount: 3,
                averageDurationSeconds: 1_570,
                averagePaceSecondsPerKm: 302,
                bestPaceSecondsPerKm: 296,
                averageHeartRateBPM: 146,
                hasEnoughData: true
            ),
            recentTrend: .improving
        )
    )
    .padding()
    .background(Color.surfaceBase)
    .preferredColorScheme(.light)
}
#endif
