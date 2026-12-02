import Charts
import SwiftUI

/// The training-load timeline: recent load (7-day) against the runner's base
/// (42-day), both exponentially weighted run load (100 = one hour at threshold).
/// Descriptive only: the shaded band is the runner's usual range, not a safe zone.
///
/// Run load is computed on this phone from pace, heart rate or the runner's own
/// effort rating (TrainingLoadCalculator), not imported from a watch.
/// Garmin does not expose acute load or training status through its partner
/// APIs at any scope, and computing it here means it works for runners with no
/// wearable at all. Do not attach Garmin attribution to this screen.
struct TrainingLoadView: View {
    @Environment(\.runSmartServices) private var services

    static let windowDays = 28

    static let acuteWindowDays = 7

    @State private var presentation: TrainingLoadPresentation = .empty
    @State private var sessions: [ExerciseLoadEntry] = []
    @State private var runsInWindow = 0
    @State private var isLoading = true
    @State private var mode: TrainingLoadMode = .acuteLoad
    @State private var thresholds: TrainingThresholds = .none
    @State private var runs: [RecordedRun] = []
    @State private var isEditingThresholds = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HeroCard(accent: .accentPrimary) {
                VStack(alignment: .leading, spacing: 10) {
                    SectionLabel(title: "Training load")
                    Text("\(Self.windowDays)-day timeline")
                        .font(.headingLG)
                    headline
                }
            }

            Picker("Series", selection: $mode) {
                Text("Recent load").tag(TrainingLoadMode.acuteLoad)
                Text("Load ratio").tag(TrainingLoadMode.loadRatio)
            }
            .pickerStyle(.segmented)

            ContentCard {
                VStack(alignment: .leading, spacing: 12) {
                    if presentation.hasChart {
                        switch mode {
                        case .acuteLoad: chart
                        case .loadRatio: ratioChart
                        }
                        legend
                        if mode == .loadRatio {
                            ratioFooter
                        }
                    }
                    if !isLoading {
                        progressNote
                            .font(.caption)
                            .foregroundStyle(Color.textTertiary)
                    }
                }
            }

            if !isLoading, presentation.status != .insufficientData {
                ContentCard {
                    VStack(alignment: .leading, spacing: 6) {
                        statusTitle
                            .font(.headingMD)
                        recommendation
                            .font(.bodyMD)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }

            if !isLoading {
                ThresholdsCard(thresholds: thresholds) { isEditingThresholds = true }
            }

            if !isLoading, !sessions.isEmpty {
                exerciseLoadSection
            }
        }
        .task {
            // 120 days for the base and the 90-day threshold estimate.
            runs = await services.analyticsRuns()
            recompute()
            isLoading = false
        }
        .sheet(isPresented: $isEditingThresholds) {
            ThresholdEditor(estimated: TrainingThresholds.resolve(enteredPaceSecondsPerKm: nil, enteredHR: nil, runs: runs)) {
                recompute()
            }
        }
    }

    private func recompute() {
        thresholds = TrainingThresholdStore.shared.resolved(runs: runs)
        presentation = TrainingLoadPresentation.make(
            from: TrainingLoadCalculator.series(runs: runs, thresholds: thresholds, days: Self.windowDays)
        )
        sessions = ExerciseLoadEntry.acuteWindow(runs: runs, thresholds: thresholds, days: Self.acuteWindowDays)
        runsInWindow = TrainingLoadCalculator.runsInWindow(runs: runs, thresholds: thresholds, days: Self.windowDays)
    }

    // MARK: - Pieces

    @ViewBuilder
    private var headline: some View {
        if let value = headlineValue, presentation.status != .insufficientData {
            HStack(alignment: .firstTextBaseline, spacing: 8) {
                Text(value)
                    .font(.metricSM)
                    .monospacedDigit()
                statusTitle
                    .font(.headingMD)
                    .foregroundStyle(Color.textSecondary)
            }
        } else {
            Text("Not enough history yet")
                .font(.bodyMD)
                .foregroundStyle(Color.textSecondary)
        }
    }

    private var chart: some View {
        Chart {
            ForEach(presentation.points) { point in
                AreaMark(
                    x: .value("Day", point.date),
                    yStart: .value("Usual low", point.usualLow),
                    yEnd: .value("Usual high", point.usualHigh)
                )
                .foregroundStyle(Color.textTertiary.opacity(0.18))
            }
            ForEach(presentation.points) { point in
                LineMark(
                    x: .value("Day", point.date),
                    y: .value("Recent load", point.acuteLoad)
                )
                .foregroundStyle(Color.textPrimary)
                .interpolationMethod(.monotone)
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .frame(height: 200)
        .accessibilityLabel(Text("Recent load over the last \(presentation.windowDays) days"))
    }

    /// The ratio view of the same data. The band is the usual ratio range itself
    /// (0.8...1.3), so it is a flat rail here while the load chart's band moves with base.
    private var ratioChart: some View {
        Chart {
            RectangleMark(
                xStart: .value("Start", presentation.points.first?.date ?? Date()),
                xEnd: .value("End", presentation.points.last?.date ?? Date()),
                yStart: .value("Usual low", TrainingLoadPresentation.usualRatioRange.lowerBound),
                yEnd: .value("Usual high", TrainingLoadPresentation.usualRatioRange.upperBound)
            )
            .foregroundStyle(Color.textTertiary.opacity(0.18))

            ForEach(presentation.points) { point in
                LineMark(
                    x: .value("Day", point.date),
                    y: .value("Load ratio", point.acwr)
                )
                .foregroundStyle(Color.textPrimary)
                .interpolationMethod(.monotone)
            }
        }
        .chartYAxis { AxisMarks(position: .leading) }
        .frame(height: 200)
        .accessibilityLabel(Text("Load ratio over the last \(presentation.windowDays) days"))
    }

    /// Recent load and base, the two numbers behind the ratio.
    @ViewBuilder
    private var ratioFooter: some View {
        if let acute = presentation.currentAcuteLoad, let chronic = presentation.currentChronicLoad {
            HStack(alignment: .top, spacing: 24) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.wholeNumber(acute))
                        .font(.headingLG)
                        .monospacedDigit()
                    Text("Recent load")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(Self.wholeNumber(chronic))
                        .font(.headingLG)
                        .monospacedDigit()
                    Text("Base")
                        .font(.caption)
                        .foregroundStyle(Color.textSecondary)
                }
                Spacer()
            }
        }
    }

    /// The last week's runs and the load each one added, with the method used.
    private var exerciseLoadSection: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "Run load")
                Text("Your runs from the last \(Self.acuteWindowDays) days. 100 points is about one hour at threshold effort.")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)

                ForEach(sessions) { entry in
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(alignment: .firstTextBaseline) {
                            Text(entry.date, format: .dateTime.weekday(.abbreviated).day().month(.abbreviated))
                                .font(.bodyMD)
                            Spacer()
                            Text(entry.load.map { Self.wholeNumber($0) } ?? "--")
                                .font(.headingMD)
                                .monospacedDigit()
                        }
                        HStack(spacing: 6) {
                            Text("\(entry.distanceKm, specifier: "%.1f") km · \(entry.durationMinutes) min")
                                .font(.caption)
                                .foregroundStyle(Color.textSecondary)
                            Text("·")
                                .font(.caption)
                                .foregroundStyle(Color.textTertiary)
                            methodLabel(entry.method)
                                .font(.caption)
                                .foregroundStyle(Color.textTertiary)
                        }
                    }
                    if entry.id != sessions.last?.id {
                        Divider().background(Color.border)
                    }
                }
            }
        }
    }

    /// Names how each run's load was computed. A run with no input gets no load, not a guess.
    @ViewBuilder
    private func methodLabel(_ method: TrainingAnalytics.LoadMethod) -> some View {
        switch method {
        case .pace: Text("from pace")
        case .heartRate: Text("from heart rate")
        case .rpe: Text("your effort rating")
        case .none: Text("no load: rate the run or set a threshold")
        }
    }

    private var legend: some View {
        HStack(spacing: 16) {
            Label {
                Text("Your usual range")
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
            } icon: {
                Circle().fill(Color.textTertiary.opacity(0.35)).frame(width: 10, height: 10)
            }
            Label {
                Group {
                    switch mode {
                    case .acuteLoad: Text("Recent load")
                    case .loadRatio: Text("Load ratio")
                    }
                }
                .font(.caption)
                .foregroundStyle(Color.textSecondary)
            } icon: {
                Circle().fill(Color.textPrimary).frame(width: 10, height: 10)
            }
        }
    }

    /// Same contract as the wellness trends panel: never a bare "no data".
    /// Say why the window is thin and how far along it is.
    @ViewBuilder
    private var progressNote: some View {
        if presentation.daysCollected == 0 {
            // Count the runs already logged rather than implying there are none.
            // The Exercise Load list below is showing them, so "log four runs"
            // on its own reads as the screen contradicting itself.
            if runsInWindow > 0 {
                Text("\(runsInWindow) of \(TrainingLoadCalculator.minimumRunsForScoring) runs with a load this month. The timeline starts once you reach \(TrainingLoadCalculator.minimumRunsForScoring).")
            } else {
                Text("Log \(TrainingLoadCalculator.minimumRunsForScoring) runs with heart rate, pace or an effort rating in a month and your load timeline starts here.")
            }
        } else if presentation.daysCollected < presentation.windowDays {
            Text("Day \(presentation.daysCollected) of \(presentation.windowDays) — this fills in as you run.")
        } else {
            Text("Based on your last \(presentation.windowDays) days of running.")
        }
    }

    @ViewBuilder
    private var statusTitle: some View {
        switch presentation.status {
        case .lowerThanUsual: Text("Lower than usual")
        case .aboutUsual: Text("About usual")
        case .higherThanUsual: Text("Higher than usual")
        case .muchHigherThanUsual: Text("Much higher than usual")
        case .insufficientData: Text("Building")
        }
    }

    @ViewBuilder
    private var recommendation: some View {
        switch presentation.status {
        case .lowerThanUsual:
            Text("Your last week carried less load than your usual training.")
        case .aboutUsual:
            Text("Your last week carried about the same load as your usual training.")
        case .higherThanUsual:
            Text("Your last week carried more load than usual. An easy day fits well.")
        case .muchHigherThanUsual:
            Text("Your last week carried much more load than usual. Plan some easier days before the next hard session.")
        case .insufficientData:
            Text("Keep logging runs to see where your load sits.")
        }
    }

    /// Load reads as a whole number, the ratio to one decimal.
    private var headlineValue: String? {
        switch mode {
        case .acuteLoad:
            return presentation.currentAcuteLoad.map(Self.wholeNumber)
        case .loadRatio:
            return presentation.currentACWR.map(Self.ratioNumber)
        }
    }

    private static func wholeNumber(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(0)))
    }

    private static func ratioNumber(_ value: Double) -> String {
        value.formatted(.number.precision(.fractionLength(1)))
    }
}

// MARK: - Thresholds

/// Threshold pace and heart rate behind run load, with where each value came from.
private struct ThresholdsCard: View {
    let thresholds: TrainingThresholds
    let onEdit: () -> Void

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    SectionLabel(title: "Your thresholds")
                    Spacer()
                    Button("Edit", action: onEdit)
                        .font(.bodyMD.weight(.semibold))
                }
                row(title: Text("Threshold pace"), value: thresholds.paceSecondsPerKm.map { "\(ThresholdFormat.pace($0)) /km" }, source: thresholds.speedSource)
                row(title: Text("Threshold heart rate"), value: thresholds.thresholdHR.map { "\(Int($0.rounded())) bpm" }, source: thresholds.hrSource)
                if thresholds.thresholdSpeed == nil || thresholds.thresholdHR == nil {
                    Text("Estimates need one steady 45-75 minute run (with heart rate for the heart-rate value). You can also enter your own.")
                        .font(.caption)
                        .foregroundStyle(Color.textTertiary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
    }

    private func row(title: Text, value: String?, source: ThresholdSource?) -> some View {
        HStack(alignment: .firstTextBaseline) {
            title.font(.bodyMD)
            Spacer()
            VStack(alignment: .trailing, spacing: 2) {
                Text(value ?? "--")
                    .font(.headingMD)
                    .monospacedDigit()
                switch source {
                case .entered: Text("entered").font(.caption).foregroundStyle(Color.textTertiary)
                case .estimated: Text("estimated").font(.caption).foregroundStyle(Color.textTertiary)
                case nil: EmptyView()
                }
            }
        }
        .accessibilityElement(children: .combine)
    }
}

/// Edits the runner's own threshold values. Stored on this phone only.
private struct ThresholdEditor: View {
    let estimated: TrainingThresholds
    let onSave: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var paceText = ""
    @State private var heartRateText = ""
    @State private var showsInvalid = false

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("m:ss per km", text: $paceText)
                        .keyboardType(.numbersAndPunctuation)
                    if let pace = estimated.paceSecondsPerKm {
                        Button("Use estimate (\(ThresholdFormat.pace(pace)) /km)") { paceText = ThresholdFormat.pace(pace) }
                    }
                } header: {
                    Text("Threshold pace")
                } footer: {
                    Text("The fastest pace you could hold for about an hour.")
                }
                Section {
                    TextField("bpm", text: $heartRateText)
                        .keyboardType(.numberPad)
                    if let hr = estimated.thresholdHR {
                        Button("Use estimate (\(Int(hr.rounded())) bpm)") { heartRateText = String(Int(hr.rounded())) }
                    }
                } header: {
                    Text("Threshold heart rate")
                } footer: {
                    Text("Your average heart rate during that kind of hour-long hard effort. Leave a field empty to use the estimate.")
                }
                if showsInvalid {
                    Text("Check the values: pace as m:ss between 2:30 and 12:00, heart rate between 100 and 220.")
                        .font(.caption)
                        .foregroundStyle(Color.accentHeart)
                }
            }
            .navigationTitle("Your thresholds")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save", action: save) }
            }
            .onAppear {
                let store = TrainingThresholdStore.shared
                paceText = store.enteredPaceSecondsPerKm.map { ThresholdFormat.pace($0) } ?? ""
                heartRateText = store.enteredHeartRate.map(String.init) ?? ""
            }
        }
    }

    private func save() {
        let pace = ThresholdFormat.parsePace(paceText)
        let hr = Int(heartRateText.trimmingCharacters(in: .whitespaces))
        let paceOK = paceText.trimmingCharacters(in: .whitespaces).isEmpty || pace != nil
        let hrOK = heartRateText.trimmingCharacters(in: .whitespaces).isEmpty || (hr.map { (100...220).contains($0) } ?? false)
        guard paceOK, hrOK else {
            showsInvalid = true
            return
        }
        let store = TrainingThresholdStore.shared
        store.enteredPaceSecondsPerKm = pace
        store.enteredHeartRate = hr
        onSave()
        dismiss()
    }
}

/// Pace text helpers for the thresholds UI. Pure so they can be tested.
nonisolated enum ThresholdFormat {
    static func pace(_ secondsPerKm: Double) -> String {
        let total = Int(secondsPerKm.rounded())
        return String(format: "%d:%02d", total / 60, total % 60)
    }

    /// "4:52" -> 292. Nil for anything outside 2:30-12:00 per km.
    static func parsePace(_ text: String) -> Double? {
        let parts = text.trimmingCharacters(in: .whitespaces).split(separator: ":")
        guard parts.count == 2, let minutes = Int(parts[0]), let seconds = Int(parts[1]), (0..<60).contains(seconds) else { return nil }
        let total = Double(minutes * 60 + seconds)
        return (150...720).contains(total) ? total : nil
    }
}

