import Network
import Observation
import SwiftUI

// C8.7: D3 draft review, D4 publish summary, D5 versions (UX spec §C.4, §C.6, §C.10).
// Drafts stay coach-only (INV-5): this file and CoachPlanDraft* are the only app writers.

// MARK: Publish summary math (pure)

nonisolated struct CoachPlanDayDiff: Equatable, Identifiable, Sendable {
    var id: String { dateISO }
    let dateISO: String
    let weekday: String
    let before: String?
    let after: String?

    var line: String {
        let arrow = " → "
        switch (before, after) {
        case (let b?, let a?): return "\(weekday): \(b)\(arrow)\(a)"
        case (nil, let a?): return "\(weekday): —\(arrow)\(a)"
        case (let b?, nil): return "\(weekday): \(b)\(arrow)—"
        case (nil, nil): return "\(weekday): —"
        }
    }

    var accessibilityLine: String {
        switch (before, after) {
        case (let b?, let a?):
            return "\(weekday): was \(b), now \(a)."
        case (nil, let a?):
            return "\(weekday): now \(a)."
        case (let b?, nil):
            return "\(weekday): was \(b), now removed."
        case (nil, nil):
            return "\(weekday): no change."
        }
    }
}

nonisolated enum CoachPlanPublishSummaryBuilder {
    /// Next-7-days before/after lines (§C.4 D4). Max 7 rows; empty when identical.
    static func nextSevenDaysDiff(
        draft: [CoachPlanVersionWorkout],
        live: [CoachPlanVersionWorkout],
        from today: Date,
        calendar: Calendar
    ) -> [CoachPlanDayDiff] {
        let start = calendar.startOfDay(for: today)
        let draftBy = Dictionary(draft.map { ($0.scheduledDate, $0) }, uniquingKeysWith: { _, last in last })
        let liveBy = Dictionary(live.map { ($0.scheduledDate, $0) }, uniquingKeysWith: { _, last in last })
        var rows: [CoachPlanDayDiff] = []
        for offset in 0..<7 {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { continue }
            let iso = CoachReadDay.iso(day, calendar: calendar)
            let before = liveBy[iso].map(label)
            let after = draftBy[iso].map(label)
            if before == after { continue }
            let weekday = day.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated))
            rows.append(CoachPlanDayDiff(dateISO: iso, weekday: weekday, before: before, after: after))
        }
        return rows
    }

    static func label(_ workout: CoachPlanVersionWorkout) -> String {
        let kind = CoachWorkoutKind(dbType: workout.type)?.label ?? workout.type.capitalized
        let km = CoachWorkoutFormat.distance((workout.distance * 10).rounded() / 10)
        return "\(kind) \(km) km"
    }

    /// Upcoming live rows publish will replace: not completed, dated today or later.
    static func upcomingLive(
        _ live: [CoachPlanVersionWorkout], from today: Date, calendar: Calendar
    ) -> [CoachPlanVersionWorkout] {
        let start = calendar.startOfDay(for: today)
        return live.filter { workout in
            guard !workout.completed,
                  let date = CoachWorkoutDraft.date(workout.scheduledDate, calendar: calendar) else { return false }
            return date >= start
        }
    }

    static func startsLabel(iso: String?, calendar: Calendar) -> String {
        guard let iso, let date = CoachWorkoutDraft.date(iso, calendar: calendar) else { return "—" }
        return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day().month(.abbreviated))
    }

    static func publishedLabel(iso: String?, calendar: Calendar) -> String {
        guard let iso, let date = ISO8601DateFormatter.coachInstant.date(from: iso)
                ?? CoachWorkoutDraft.date(String(iso.prefix(10)), calendar: calendar) else {
            return "—"
        }
        return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone)
            .weekday(.abbreviated).day().month(.abbreviated))
    }
}

private extension ISO8601DateFormatter {
    static let coachInstant: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()
}

// MARK: D3 model

@MainActor
@Observable
final class CoachPlanDraftReviewModel {
    let versionID: UUID
    let athleteID: UUID?
    let athleteName: String
    let calendar: Calendar
    let today: Date
    var isOnline = true
    private(set) var version: CoachPlanVersion?
    private(set) var liveWorkouts: [CoachPlanVersionWorkout] = []
    private(set) var weeks: [CoachPlanDraftWeek] = []
    private(set) var didLoad = false
    private(set) var failed = false
    private(set) var isPublishing = false
    var publishError: String?
    /// True after edit_conflict until Load latest reloads the draft.
    var staleRevision = false
    var publishedToast: String?
    private(set) var stalePlan = false
    var selectedWeek: CoachPlanDraftWeek?
    var showsPublishSheet = false
    var confirmsRedraft = false
    var confirmsDiscard = false
    var editingDay: CoachPlanVersionWorkout?

    @ObservationIgnored private let service: any CoachPlanDraftServing
    @ObservationIgnored private let center: CoachPlanDraftCenter
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    @ObservationIgnored private let loadLive: @MainActor () async -> [CoachPlanVersionWorkout]

    init(versionID: UUID, athleteName: String, athleteID: UUID? = nil,
         today: Date = .now, calendar: Calendar = .current,
         service: any CoachPlanDraftServing = SupabaseCoachPlanDraftService(),
         center: CoachPlanDraftCenter = .shared,
         tracker: (any AnalyticsTracking)? = nil,
         loadLive: (@MainActor () async -> [CoachPlanVersionWorkout])? = nil) {
        self.versionID = versionID
        self.athleteID = athleteID
        self.athleteName = athleteName
        self.today = today
        self.calendar = calendar
        self.service = service
        self.center = center
        self.tracker = tracker
        self.loadLive = loadLive ?? { [] }
    }

    nonisolated deinit {}

    var revision: Int { version?.revision ?? 1 }
    var editsInDraft: Int { version?.workouts.filter(\.coachChanged).count ?? 0 }
    var canPublish: Bool {
        isOnline && !isPublishing && !staleRevision && (version?.workouts.isEmpty == false)
    }
    var offlineNotice: String? { isOnline ? nil : CoachPlanDraftCopy.offlineEdit }

    /// Optional preview counts from the last publish result (Including / athlete-changed lines).
    var lastPublishPreview: CoachPlanPublishResult?

    var publishSummaryLines: [String] {
        guard let version else { return [] }
        let weeks = version.totalWeeks(calendar: calendar)
        let workouts = version.workouts.count
        let starts = CoachPlanPublishSummaryBuilder.startsLabel(iso: version.startDateISO
            ?? version.workouts.map(\.scheduledDate).sorted().first, calendar: calendar)
        var lines = [CoachPlanDraftCopy.scopeLine(weeks: weeks, workouts: workouts, starts: starts)]
        let upcoming = CoachPlanPublishSummaryBuilder.upcomingLive(liveWorkouts, from: today, calendar: calendar)
        let replaced = lastPublishPreview?.replaced ?? upcoming.count
        lines.append(CoachPlanDraftCopy.replaces(replaced))
        let coachSet = lastPublishPreview?.replacedCoachSet
            ?? upcoming.filter { $0.source == "coach" }.count
        if coachSet > 0 { lines.append(CoachPlanDraftCopy.includingCoachSet(coachSet)) }
        lines.append(CoachPlanDraftCopy.completedStay)
        let athleteChanged = lastPublishPreview?.replacedAthleteChanged
            ?? upcoming.filter { $0.athleteChange != nil }.count
        if athleteChanged > 0 {
            lines.append(CoachPlanDraftCopy.athleteChangedReplaced(count: athleteChanged, athlete: athleteName))
        }
        // Publish queues athletePlanPublished; coach_notify sends it. Hide the line
        // when the last publish result says no notification was queued.
        if lastPublishPreview?.pushQueued != false {
            lines.append(CoachPlanDraftCopy.notifyLine(athlete: athleteName))
        }
        return lines
    }

    var nextSevenDiff: [CoachPlanDayDiff] {
        guard let version else { return [] }
        return CoachPlanPublishSummaryBuilder.nextSevenDaysDiff(
            draft: version.workouts, live: liveWorkouts, from: today, calendar: calendar)
    }

    func load() async {
        failed = false
        do {
            let version = try await service.version(id: versionID)
            self.version = version
            weeks = CoachPlanDraftWeek.weeks(from: version.workouts, calendar: calendar)
            liveWorkouts = await loadLive()
            stalePlan = await detectStalePlan(version)
            didLoad = true
            staleRevision = false
            publishError = nil
        } catch is CancellationError {
            return
        } catch {
            failed = true
            if CoachPlanDraftCenter.isConnectionLoss(error) { isOnline = false }
        }
    }

    func openWeek(_ week: CoachPlanDraftWeek) { selectedWeek = week }

    func saveDay(_ update: CoachPlanDraftWorkoutUpdate) async {
        guard isOnline, let version else { return }
        do {
            let refreshed = try await service.updateDraftWorkout(
                versionID: version.id, revision: revision, update: update)
            self.version = refreshed
            weeks = CoachPlanDraftWeek.weeks(from: refreshed.workouts, calendar: calendar)
            if let selected = selectedWeek {
                selectedWeek = weeks.first { $0.number == selected.number }
            }
            editingDay = nil
        } catch {
            let failure = CoachPlanPublishFailure.map(error)
            staleRevision = failure == .staleRevision
            publishError = failure.copy(athlete: athleteName)
        }
    }

    /// Reloads the draft after a stale revision and clears the publish error.
    func loadLatest() async {
        await load()
    }

    func publish() async -> Bool {
        guard canPublish, let version else { return false }
        isPublishing = true
        publishError = nil
        defer { isPublishing = false }
        do {
            let result = try await service.publish(versionID: version.id, revision: revision)
            let edits = editsInDraft
            track(.planPublished(weeks: version.totalWeeks(calendar: calendar),
                                 workouts: version.workouts.count, editsInDraft: edits))
            if let athleteID { center.clear(athleteID) }
            publishedToast = CoachPlanDraftCopy.publishSuccess(athlete: athleteName)
            showsPublishSheet = false
            _ = result
            return true
        } catch {
            let failure = CoachPlanPublishFailure.map(error)
            staleRevision = failure == .staleRevision
            publishError = failure.copy(athlete: athleteName)
            return false
        }
    }

    func discard() async -> Bool {
        do {
            try await service.discard(versionID: versionID)
            track(.planDraftDiscarded)
            if let athleteID { center.clear(athleteID) }
            return true
        } catch {
            publishError = CoachPlanDraftCopy.loadFailed
            return false
        }
    }

    private func detectStalePlan(_ version: CoachPlanVersion) async -> Bool {
        // Banner when the live upcoming set no longer matches the draft's days (goal change / extra runs).
        guard !liveWorkouts.isEmpty, version.origin == "ai" else { return false }
        let draftDates = Set(version.workouts.map(\.scheduledDate))
        let liveUpcoming = liveWorkouts.filter {
            guard let d = CoachWorkoutDraft.date($0.scheduledDate, calendar: calendar) else { return false }
            return d >= calendar.startOfDay(for: today)
        }
        return liveUpcoming.contains { !draftDates.contains($0.scheduledDate) }
    }

    private func track(_ event: CoachV2Analytics.Event) {
        if let tracker { CoachV2Analytics.track(event, to: tracker) } else { CoachV2Analytics.track(event) }
    }
}

// MARK: D3 view

struct CoachPlanDraftReviewView: View {
    @State var model: CoachPlanDraftReviewModel
    var onFinished: () -> Void = {}
    @Environment(\.dismiss) private var dismiss
    @State private var pathMonitor: NWPathMonitor?
    @State private var showsRedraftSetup = false

    var body: some View {
        NavigationStack {
            CoachPlanDraftReviewContent(model: model)
                .navigationTitle(Text(verbatim: CoachPlanDraftCopy.reviewTitle(athlete: model.athleteName)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { toolbar }
                .safeAreaInset(edge: .bottom) { bottomBar }
        }
        .task { await model.load() }
        .task(id: model.athleteName) {
            UIAccessibility.post(notification: .announcement,
                                 argument: BidiText.fill("Draft. {Athlete} can't see this.",
                                                         ["Athlete": model.athleteName]))
        }
        .onAppear(perform: startReachability)
        .onDisappear {
            pathMonitor?.cancel()
            pathMonitor = nil
        }
        .sheet(isPresented: $model.showsPublishSheet) {
            CoachPlanPublishSheet(model: model) {
                dismiss()
                onFinished()
            }
        }
        .sheet(item: $model.selectedWeek) { week in
            CoachPlanDraftWeekDetail(model: model, week: week)
        }
        .confirmationDialog(CoachPlanDraftCopy.redraftConfirmTitle, isPresented: $model.confirmsRedraft) {
            Button(CoachPlanDraftCopy.redraftWithAI, role: .destructive) {
                Task {
                    if await model.discard() {
                        showsRedraftSetup = true
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(CoachPlanDraftCopy.redraftConfirmBody)
        }
        .confirmationDialog(CoachPlanDraftCopy.discardDraft, isPresented: $model.confirmsDiscard) {
            Button(CoachPlanDraftCopy.discardDraft, role: .destructive) {
                Task {
                    if await model.discard() {
                        dismiss()
                        onFinished()
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(verbatim: CoachPlanDraftCopy.discardConfirm(athlete: model.athleteName))
        }
        .sheet(isPresented: $showsRedraftSetup) {
            if let athleteID = model.athleteID {
                CoachPlanDraftSetupView(
                    model: CoachPlanDraftSetupModel(athleteID: athleteID, athleteName: model.athleteName,
                                                    calendar: model.calendar),
                    onOpenDraft: { _ in }
                )
            }
        }
        .alert("Published", isPresented: Binding(
            get: { model.publishedToast != nil },
            set: { if !$0 { model.publishedToast = nil } }
        )) {
            Button("OK") {
                dismiss()
                onFinished()
            }
        } message: {
            Text(verbatim: model.publishedToast ?? "")
        }
    }

    @ToolbarContentBuilder
    private var toolbar: some ToolbarContent {
        ToolbarItem(placement: .cancellationAction) {
            Button("Done") { dismiss() }
        }
        ToolbarItem(placement: .primaryAction) {
            Menu {
                Button(CoachPlanDraftCopy.redraftWithAI) { model.confirmsRedraft = true }
                    .disabled(!model.isOnline)
                Button(CoachPlanDraftCopy.discardDraft, role: .destructive) { model.confirmsDiscard = true }
            } label: {
                Image(systemName: "ellipsis.circle").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Draft actions")
            .accessibilityIdentifier("planDraft.menu")
        }
    }

    @ViewBuilder
    private var bottomBar: some View {
        VStack(spacing: 8) {
            if let notice = model.offlineNotice {
                Text(verbatim: notice)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.accentEnergyText)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .accessibilityIdentifier("planDraft.offline")
            }
            Button {
                model.showsPublishSheet = true
            } label: {
                Text(CoachPlanDraftCopy.reviewAndPublish).frame(maxWidth: .infinity, minHeight: 20)
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(!model.canPublish)
            .accessibilityIdentifier("planDraft.reviewPublish")
        }
        .padding()
        .background(Color.surfaceBase.opacity(0.96))
    }

    private func startReachability() {
        let monitor = NWPathMonitor()
        let model = model
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                let online = path.status == .satisfied
                let reconnected = online && !model.isOnline
                model.isOnline = online
                if reconnected { await model.load() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "plan-review-path"))
        pathMonitor = monitor
    }
}

struct CoachPlanDraftReviewContent: View {
    @Bindable var model: CoachPlanDraftReviewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                draftStrip
                if let notice = model.offlineNotice {
                    Text(verbatim: notice)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentEnergyText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("planDraft.offline")
                }
                if model.stalePlan {
                    Text(verbatim: CoachPlanDraftCopy.stalePlanBanner(athlete: model.athleteName))
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.accentEnergyText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("planDraft.staleBanner")
                }
                if let error = model.publishError {
                    Text(verbatim: error)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                    if model.staleRevision {
                        Button(CoachWorkoutCopy.loadLatest) { Task { await model.loadLatest() } }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("planDraft.loadLatest")
                    }
                }
                if model.failed {
                    ContentCard {
                        VStack(alignment: .leading, spacing: 10) {
                            Text(verbatim: CoachPlanDraftCopy.loadFailed).foregroundStyle(Color.textPrimary)
                            Button(CoachPlanDraftCopy.retry) { Task { await model.load() } }
                                .buttonStyle(NeonButtonStyle())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                } else if !model.didLoad {
                    ProgressView().frame(maxWidth: .infinity).padding(.vertical, 24)
                } else {
                    ForEach(model.weeks) { week in
                        Button { model.openWeek(week) } label: {
                            weekCard(week)
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("planDraft.week.\(week.number)")
                    }
                }
            }
            .padding()
        }
        .background(Color.surfaceBase.ignoresSafeArea())
    }

    private var draftStrip: some View {
        Label { Text(verbatim: CoachPlanDraftCopy.draftStrip(athlete: model.athleteName)) } icon: {
            Image(systemName: "eye.slash")
        }
        .font(.bodyMDScaled.weight(.semibold))
        .foregroundStyle(Color.textPrimary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(BidiText.fill("Draft. {Athlete} can't see this.", ["Athlete": model.athleteName]))
        .accessibilityIdentifier("planDraft.strip")
    }

    private func weekCard(_ week: CoachPlanDraftWeek) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 4) {
                if let phase = week.phase {
                    Text(verbatim: phase)
                        .font(.labelLGScaled.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
                Text(verbatim: week.line(calendar: model.calendar))
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                if week.coachChanges > 0 {
                    Text(verbatim: week.coachChanges == 1
                         ? CoachPlanDraftCopy.yourChange
                         : "\(week.coachChanges) \(CoachPlanDraftCopy.yourChangesWord)")
                        .font(.labelSMScaled.weight(.semibold))
                        .foregroundStyle(Color.accentPrimary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(week.accessibilityLabel(calendar: model.calendar))
    }
}

// MARK: Week detail + day editor

struct CoachPlanDraftWeekDetail: View {
    @Bindable var model: CoachPlanDraftReviewModel
    let week: CoachPlanDraftWeek
    @Environment(\.dismiss) private var dismiss

    private var days: [CoachPlanVersionWorkout] {
        (model.version?.workouts ?? []).filter { workout in
            guard let date = CoachWorkoutDraft.date(workout.scheduledDate, calendar: model.calendar) else { return false }
            return date >= week.start && date <= week.end
        }.sorted { $0.scheduledDate < $1.scheduledDate }
    }

    var body: some View {
        NavigationStack {
            List {
                if let notice = model.offlineNotice {
                    Text(verbatim: notice).foregroundStyle(Color.accentEnergyText)
                }
                ForEach(days) { day in
                    Button {
                        guard model.isOnline else { return }
                        model.editingDay = day
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 4) {
                                Text(verbatim: dayTitle(day)).font(.bodyLGScaled).foregroundStyle(Color.textPrimary)
                                if day.coachChanged {
                                    Text(CoachPlanDraftCopy.yourChange)
                                        .font(.labelSMScaled.weight(.semibold))
                                        .foregroundStyle(Color.accentPrimary)
                                        .accessibilityIdentifier("planDraft.yourChange")
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").foregroundStyle(Color.textSecondary)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(!model.isOnline)
                }
            }
            .navigationTitle(Text(verbatim: "Week \(week.number)"))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
            }
            .sheet(item: $model.editingDay) { day in
                CoachPlanDraftDayEditor(model: model, day: day)
            }
        }
    }

    private func dayTitle(_ day: CoachPlanVersionWorkout) -> String {
        let label = CoachPlanPublishSummaryBuilder.label(day)
        guard let date = CoachWorkoutDraft.date(day.scheduledDate, calendar: model.calendar) else { return label }
        let weekday = date.formatted(Date.FormatStyle(calendar: model.calendar, timeZone: model.calendar.timeZone).weekday(.abbreviated))
        return "\(weekday): \(label)"
    }
}

struct CoachPlanDraftDayEditor: View {
    @Bindable var model: CoachPlanDraftReviewModel
    let day: CoachPlanVersionWorkout
    @Environment(\.dismiss) private var dismiss
    @State private var kind: CoachWorkoutKind
    @State private var distance: String
    @State private var notes: String

    init(model: CoachPlanDraftReviewModel, day: CoachPlanVersionWorkout) {
        self.model = model
        self.day = day
        _kind = State(initialValue: CoachWorkoutKind(dbType: day.type) ?? .easy)
        _distance = State(initialValue: String(format: "%g", day.distance))
        _notes = State(initialValue: day.notes ?? "")
    }

    var body: some View {
        NavigationStack {
            Form {
                Picker("Type", selection: $kind) {
                    ForEach(CoachWorkoutKind.menu) { item in
                        Text(item.label).tag(item)
                    }
                }
                TextField("Distance (km)", text: $distance)
                    .keyboardType(.decimalPad)
                TextField("Notes", text: $notes, axis: .vertical)
                    .lineLimit(2...4)
                if day.coachChanged {
                    Text(CoachPlanDraftCopy.yourChange)
                        .foregroundStyle(Color.accentPrimary)
                }
            }
            .navigationTitle("Edit day")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(!model.isOnline)
                }
                ToolbarItem(placement: .bottomBar) {
                    Button("Remove day", role: .destructive) { Task { await remove() } }
                        .disabled(!model.isOnline)
                }
            }
        }
    }

    private func save() async {
        let km = Double(distance.replacingOccurrences(of: ",", with: ".")) ?? day.distance
        await model.saveDay(CoachPlanDraftWorkoutUpdate(
            scheduledDate: day.scheduledDate, type: kind.dbType, distance: km,
            duration: day.duration, notes: notes, trainingPhase: day.trainingPhase
        ))
        dismiss()
    }

    private func remove() async {
        await model.saveDay(CoachPlanDraftWorkoutUpdate(
            scheduledDate: day.scheduledDate, type: day.type, distance: day.distance, delete: true
        ))
        dismiss()
    }
}

// MARK: D4 publish sheet

struct CoachPlanPublishSheet: View {
    @Bindable var model: CoachPlanDraftReviewModel
    var onPublished: () -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        NavigationStack {
            CoachPlanPublishSummaryContent(model: model, onPublished: onPublished, onKeepEditing: { dismiss() })
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Close") { dismiss() }
                    }
                }
        }
        .presentationDetents(typeSize.isAccessibilitySize ? [.large] : [.medium, .large])
    }
}

/// D4 body, also used by screenshot tests (NavigationStack sheets render blank off-screen).
struct CoachPlanPublishSummaryContent: View {
    @Bindable var model: CoachPlanDraftReviewModel
    var onPublished: () -> Void = {}
    var onKeepEditing: () -> Void = {}

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Text(verbatim: CoachPlanDraftCopy.publishTitle(athlete: model.athleteName))
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(model.publishSummaryLines.enumerated()), id: \.offset) { _, line in
                    Text(verbatim: line)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                diffSection
                if !model.isOnline {
                    Text(verbatim: CoachPlanDraftCopy.offlinePublish)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentEnergyText)
                }
                if let error = model.publishError {
                    Text(verbatim: error)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .accessibilityIdentifier("planDraft.publishError")
                    if model.staleRevision {
                        Button(CoachWorkoutCopy.loadLatest) { Task { await model.loadLatest() } }
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .accessibilityIdentifier("planDraft.loadLatest")
                    }
                }
                Button {
                    Task {
                        if await model.publish() {
                            UINotificationFeedbackGenerator().notificationOccurred(.success)
                            onPublished()
                        }
                    }
                } label: {
                    Group {
                        if model.isPublishing {
                            ProgressView().tint(.white)
                        } else {
                            Text(verbatim: CoachPlanDraftCopy.publishButton(athlete: model.athleteName))
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 20)
                }
                .buttonStyle(NeonButtonStyle())
                .disabled(!model.canPublish || model.isPublishing)
                .accessibilityIdentifier("planDraft.publish")
                Button(CoachPlanDraftCopy.keepEditing, action: onKeepEditing)
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding()
        }
        .background(Color.surfaceBase)
    }

    @ViewBuilder
    private var diffSection: some View {
        Text(verbatim: BidiText.fill("This week for {Athlete}", ["Athlete": model.athleteName]))
            .font(.labelLGScaled.weight(.semibold))
            .foregroundStyle(Color.textSecondary)
        let rows = model.nextSevenDiff
        if rows.isEmpty {
            Text(CoachPlanDraftCopy.noChangesThisWeek)
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textPrimary)
        } else {
            ForEach(rows) { row in
                Text(verbatim: row.line)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityLabel(row.accessibilityLine)
            }
        }
    }
}

// MARK: D5 versions

@MainActor
@Observable
final class CoachPlanVersionsModel {
    let athleteID: UUID
    let athleteName: String
    let calendar: Calendar
    private(set) var rows: [CoachPlanListedVersion] = []
    private(set) var failed = false
    private(set) var didLoad = false
    @ObservationIgnored private let service: any CoachPlanDraftServing

    init(athleteID: UUID, athleteName: String, calendar: Calendar = .current,
         service: any CoachPlanDraftServing = SupabaseCoachPlanDraftService()) {
        self.athleteID = athleteID
        self.athleteName = athleteName
        self.calendar = calendar
        self.service = service
    }

    nonisolated deinit {}

    func load() async {
        failed = false
        do {
            rows = try await service.listVersions(athleteID: athleteID)
            didLoad = true
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
    }

    func line(for row: CoachPlanListedVersion) -> String {
        let published = CoachPlanPublishSummaryBuilder.publishedLabel(iso: row.publishedAt, calendar: calendar)
        let number = row.revision ?? 1
        if row.live == true || row.status == "published" {
            return CoachPlanDraftCopy.versionLive(number: number, published: published)
        }
        return CoachPlanDraftCopy.versionReplaced(number: number, published: published)
    }
}

struct CoachPlanVersionsView: View {
    @State var model: CoachPlanVersionsModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CoachPlanVersionsContent(model: model)
                .navigationTitle(CoachPlanDraftCopy.versions)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                }
        }
        .task { await model.load() }
    }
}

struct CoachPlanVersionsContent: View {
    let model: CoachPlanVersionsModel

    var body: some View {
        Group {
            if model.failed {
                ContentCard {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(CoachPlanDraftCopy.loadFailed)
                        Button(CoachPlanDraftCopy.retry) { Task { await model.load() } }
                            .buttonStyle(NeonButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
            } else if !model.didLoad {
                ProgressView().frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if model.rows.isEmpty {
                Text("No published versions yet.")
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                VStack(alignment: .leading, spacing: 12) {
                    ForEach(model.rows) { row in
                        Text(verbatim: model.line(for: row))
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("planDraft.version.\(row.id.uuidString)")
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .background(Color.surfaceBase.ignoresSafeArea())
    }
}
