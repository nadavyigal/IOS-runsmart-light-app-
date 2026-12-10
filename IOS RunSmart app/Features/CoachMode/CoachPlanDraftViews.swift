import Network
import Observation
import SwiftUI

// C8.6: D1 setup sheet, D2 progress card, the in-app "draft is ready" banner, and a read-only
// draft view that C8.7's D3 review replaces (UX spec §C.4, §C.6). No publish here.

// MARK: D1 model

@MainActor
@Observable
final class CoachPlanDraftSetupModel {
    var inputs: CoachPlanDraftInputs
    let athleteID: UUID
    let athleteName: String
    let today: Date
    let calendar: Calendar
    /// Set by the sheet's path monitor. Offline disables Draft plan (AC7).
    var isOnline = true
    private(set) var didLoad = false
    private(set) var loadFailed = false
    /// `coach_v2_ai`. Off shows the §3.7 paused copy.
    private(set) var aiEnabled = true
    private(set) var quota: CoachPlanDraftQuota?
    /// AC5: one open draft per athlete. Set: the sheet offers Open it / Start over.
    private(set) var openDraftID: UUID?
    private(set) var isWorking = false
    private(set) var serverMessage: String?

    @ObservationIgnored private var initialInputs: CoachPlanDraftInputs
    @ObservationIgnored private let service: any CoachPlanDraftServing
    @ObservationIgnored private let center: CoachPlanDraftCenter
    @ObservationIgnored private let loadPrefill: @MainActor () async -> (GroupPlanSettings?, CoachPlanSummary?)

    init(athleteID: UUID, athleteName: String, today: Date = .now, calendar: Calendar = .current,
         service: any CoachPlanDraftServing = SupabaseCoachPlanDraftService(),
         center: CoachPlanDraftCenter = .shared,
         loadPrefill: (@MainActor () async -> (GroupPlanSettings?, CoachPlanSummary?))? = nil) {
        let inputs = CoachPlanDraftInputs.prefill(group: nil, plan: nil, today: today, calendar: calendar)
        self.inputs = inputs
        self.initialInputs = inputs
        self.athleteID = athleteID
        self.athleteName = athleteName
        self.today = today
        self.calendar = calendar
        self.service = service
        self.center = center
        self.loadPrefill = loadPrefill ?? { await Self.defaultPrefill(athleteID: athleteID) }
        self.quota = center.quota
    }

    nonisolated deinit {}

    var errors: [CoachPlanDraftField: String] {
        inputs.errors(today: today, athlete: athleteName, calendar: calendar)
    }

    var capReached: Bool { quota?.isSpent ?? false }

    /// "{k} of {N} AI drafts left today", until the cap copy replaces it.
    var quotaLine: String? {
        guard let quota, !quota.isSpent, aiEnabled else { return nil }
        return CoachPlanDraftCopy.quotaLine(remaining: quota.remaining, limit: quota.limit)
    }

    /// The one line that explains why Draft plan is off: offline, paused, then the cap.
    var notice: String? {
        if !isOnline { return CoachPlanDraftCopy.offline }
        if !aiEnabled { return CoachPlanDraftCopy.paused }
        if let quota, quota.isSpent { return CoachPlanDraftCopy.capReached(limit: quota.limit) }
        return nil
    }

    var showsOpenDraft: Bool { openDraftID != nil && notice == nil }

    var canDraft: Bool {
        didLoad && notice == nil && errors.isEmpty && openDraftID == nil && !isWorking
            && !center.isDrafting(athleteID)
    }

    var canStartOver: Bool { showsOpenDraft && errors.isEmpty && !isWorking && !center.isDrafting(athleteID) }

    var showsNotesCounter: Bool { inputs.notes.count >= CoachPlanDraftInputs.notesCounterFrom }

    var startOptions: [(label: String, date: Date)] {
        let start = calendar.startOfDay(for: today)
        let tomorrow = calendar.date(byAdding: .day, value: 1, to: start) ?? start
        var next = tomorrow
        while calendar.component(.weekday, from: next) != calendar.firstWeekday {
            next = calendar.date(byAdding: .day, value: 1, to: next) ?? next
        }
        let weekday = next.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide))
        var options = [("Tomorrow", tomorrow)]
        if next != tomorrow { options.append(("Next \(weekday)", next)) }
        return options
    }

    var startRange: ClosedRange<Date> {
        let start = calendar.startOfDay(for: today)
        return start...(calendar.date(byAdding: .day, value: 120, to: start) ?? start)
    }

    /// Flags, today's quota, an open draft, then the prefill (kept off once the coach edited).
    func load() async {
        loadFailed = false
        do {
            async let enabled = service.aiDraftingEnabled()
            async let quota = service.quota()
            async let open = service.openDraft(athleteID: athleteID)
            let (aiOn, freshQuota, openID) = try await (enabled, quota, open)
            aiEnabled = aiOn
            self.quota = freshQuota
            center.noteQuota(freshQuota)
            openDraftID = openID
        } catch is CancellationError {
            return
        } catch {
            loadFailed = true
            if CoachPlanDraftCenter.isConnectionLoss(error) { isOnline = false }
        }
        if !didLoad {
            let (group, plan) = await loadPrefill()
            if inputs == initialInputs {
                inputs = .prefill(group: group, plan: plan, today: today, calendar: calendar)
                initialInputs = inputs
            }
        }
        didLoad = true
    }

    /// Hands the draft to the center, so it keeps going after the sheet closes. True: close the sheet.
    func draft() -> Bool {
        guard canDraft, let request = inputs.request(athleteID: athleteID, calendar: calendar) else { return false }
        return center.start(request, athleteID: athleteID, athleteName: athleteName)
    }

    /// "Start over": discards the open draft, then drafts again (one open draft per athlete).
    func startOver() async -> Bool {
        guard canStartOver, let openDraftID else { return false }
        isWorking = true
        do {
            try await service.discard(versionID: openDraftID)
        } catch {
            serverMessage = CoachPlanDraftCopy.failed
            isWorking = false
            return false
        }
        center.clear(athleteID)
        self.openDraftID = nil
        // Clear before draft(): canDraft refuses while isWorking.
        isWorking = false
        return draft()
    }

    private static func defaultPrefill(athleteID: UUID) async -> (GroupPlanSettings?, CoachPlanSummary?) {
        async let setup = try? SupabaseCoachPlanRepository().loadPlanSetup()
        async let plans = try? CoachReadService().plan(for: athleteID)
        let (planSetup, athletePlans) = await (setup, plans)
        let group = planSetup?.mode == .group ? planSetup?.groupPlan : nil
        return (group, athletePlans?.first)
    }
}

// MARK: D1 sheet

struct CoachPlanDraftSetupView: View {
    @State var model: CoachPlanDraftSetupModel
    /// "Open it": the sheet closes and the opener shows the draft.
    var onOpenDraft: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pathMonitor: NWPathMonitor?

    var body: some View {
        NavigationStack {
            CoachPlanDraftSetupForm(model: model, onOpenDraft: { id in
                dismiss()
                onOpenDraft(id)
            }, onStarted: { dismiss() })
                .navigationTitle(Text(verbatim: CoachPlanDraftCopy.setupTitle(athlete: model.athleteName)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .accessibilityIdentifier("planDraft.cancel")
                    }
                }
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(model.isWorking)
        .task { await model.load() }
        .onAppear(perform: startReachability)
        .onDisappear {
            pathMonitor?.cancel()
            pathMonitor = nil
        }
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
        monitor.start(queue: DispatchQueue(label: "plan-draft-path"))
        pathMonitor = monitor
    }
}

/// The sheet's fields and buttons, split out so screenshot tests render them without a sheet.
struct CoachPlanDraftSetupForm: View {
    @Bindable var model: CoachPlanDraftSetupModel
    var onOpenDraft: (UUID) -> Void = { _ in }
    var onStarted: () -> Void = {}
    @Environment(\.dynamicTypeSize) private var typeSize

    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                goalCard
                if model.inputs.goal?.hasRace ?? true { raceDateCard }
                runsCard
                levelCard
                startCard
                notesCard
                footer
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .disabled(model.isWorking)
        }
        .background(Color.surfaceBase.ignoresSafeArea())
    }

    private var goalCard: some View {
        fieldCard(error: model.errors[.goal]) {
            rowLayout {
                Text("Goal").font(.bodyLGScaled).accessibilityHidden(true)
                if !typeSize.isAccessibilitySize { Spacer() }
                Picker("Goal", selection: $model.inputs.goal) {
                    if model.inputs.goal == nil { Text("Pick a goal").tag(CoachPlanDraftGoal?.none) }
                    ForEach(CoachPlanDraftGoal.allCases) { goal in
                        Text(goal.label).tag(CoachPlanDraftGoal?.some(goal))
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.accentPrimary)
                .accessibilityIdentifier("planDraft.goal")
            }
            .frame(minHeight: 44)
        }
    }

    private var raceDateCard: some View {
        fieldCard(error: model.errors[.raceDate]) {
            rowLayout {
                if typeSize.isAccessibilitySize { Text("Race date").font(.bodyLGScaled).accessibilityHidden(true) }
                DatePicker(selection: $model.inputs.raceDate, displayedComponents: .date) {
                    Text("Race date").font(.bodyLGScaled)
                }
                .labelsHidden(typeSize.isAccessibilitySize)
                .environment(\.calendar, model.calendar)
                .frame(minHeight: 44)
                .accessibilityIdentifier("planDraft.raceDate")
            }
            Text(verbatim: CoachPlanDraftCopy.maxWeeks)
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var runsCard: some View {
        fieldCard(error: nil) {
            Stepper(value: $model.inputs.runsPerWeek, in: CoachPlanDraftInputs.runsPerWeekRange) {
                Text("Runs per week: \(model.inputs.runsPerWeek)").font(.bodyLGScaled)
            }
            .frame(minHeight: 44)
            .accessibilityIdentifier("planDraft.runsPerWeek")
        }
    }

    private var levelCard: some View {
        fieldCard(error: nil) {
            rowLayout {
                Text("Level").font(.bodyLGScaled).accessibilityHidden(true)
                if !typeSize.isAccessibilitySize { Spacer() }
                Picker("Level", selection: $model.inputs.level) {
                    ForEach(CoachPlanDraftLevel.allCases) { level in
                        Text(level.label).tag(level)
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.accentPrimary)
                .accessibilityIdentifier("planDraft.level")
            }
            .frame(minHeight: 44)
        }
    }

    private var startCard: some View {
        fieldCard(error: nil) {
            Text("Start").font(.bodyLGScaled)
            ForEach(model.startOptions, id: \.date) { option in
                Button {
                    model.inputs.startDate = option.date
                } label: {
                    HStack {
                        Text(verbatim: option.label).font(.bodyLGScaled)
                        Spacer()
                        if model.calendar.isDate(model.inputs.startDate, inSameDayAs: option.date) {
                            Image(systemName: "checkmark").foregroundStyle(Color.accentPrimary)
                        }
                    }
                    .frame(minHeight: 44)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(model.calendar.isDate(model.inputs.startDate, inSameDayAs: option.date) ? .isSelected : [])
            }
            rowLayout {
                if typeSize.isAccessibilitySize { Text("Pick a date").font(.bodyLGScaled).accessibilityHidden(true) }
                DatePicker(selection: $model.inputs.startDate, in: model.startRange, displayedComponents: .date) {
                    Text("Pick a date").font(.bodyLGScaled)
                }
                .labelsHidden(typeSize.isAccessibilitySize)
                .environment(\.calendar, model.calendar)
                .frame(minHeight: 44)
                .accessibilityIdentifier("planDraft.startDate")
            }
        }
    }

    private var notesCard: some View {
        fieldCard(error: model.errors[.notes]) {
            Text(verbatim: CoachPlanDraftCopy.notesLabel() + " (optional)").font(.bodyLGScaled)
            TextField(CoachPlanDraftCopy.notesPlaceholder, text: $model.inputs.notes, axis: .vertical)
                .lineLimit(2...6)
                .padding(10)
                .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(Text(verbatim: CoachPlanDraftCopy.notesLabel()))
                .accessibilityIdentifier("planDraft.notes")
            if model.showsNotesCounter {
                Text("\(model.inputs.notes.count)/\(CoachPlanDraftInputs.notesLimit)")
                    .font(.labelSMScaled)
                    .monospacedDigit()
                    .foregroundStyle(model.inputs.notes.count > CoachPlanDraftInputs.notesLimit ? Color.accentHeartText : Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    @ViewBuilder
    private var footer: some View {
        if let notice = model.notice {
            Text(verbatim: notice)
                .font(.bodyMDScaled.weight(.semibold))
                .foregroundStyle(Color.accentEnergyText)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("planDraft.notice")
        }
        if let message = model.serverMessage {
            Text(verbatim: message)
                .font(.bodyMDScaled)
                .foregroundStyle(Color.accentHeartText)
        }
        if model.showsOpenDraft, let openID = model.openDraftID {
            Text(verbatim: CoachPlanDraftCopy.openDraftExists(athlete: model.athleteName))
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            buttonsStack {
                Button { onOpenDraft(openID) } label: {
                    Text(CoachPlanDraftCopy.openIt).frame(maxWidth: .infinity, minHeight: 20)
                }
                .buttonStyle(NeonButtonStyle())
                .accessibilityIdentifier("planDraft.openIt")
                Button {
                    Task { if await model.startOver() { onStarted() } }
                } label: {
                    Group {
                        if model.isWorking { ButtonSpinner() } else { Text(CoachPlanDraftCopy.startOver) }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .tint(Color.accentPrimary)
                .disabled(!model.canStartOver)
                .accessibilityIdentifier("planDraft.startOver")
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Button {
                    if model.draft() { onStarted() }
                } label: {
                    Text(CoachPlanDraftCopy.draftPlan).frame(maxWidth: .infinity, minHeight: 20)
                }
                .buttonStyle(NeonButtonStyle())
                .disabled(!model.canDraft)
                .accessibilityIdentifier("planDraft.draft")
                if let line = model.quotaLine {
                    Text(verbatim: line)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .frame(maxWidth: .infinity)
                        .multilineTextAlignment(.center)
                        .accessibilityIdentifier("planDraft.quota")
                }
            }
        }
    }

    @ViewBuilder
    private func buttonsStack<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        if typeSize.isAccessibilitySize {
            VStack(spacing: 12, content: content)
        } else {
            HStack(spacing: 12, content: content)
        }
    }

    private func fieldCard<Content: View>(error: String?, @ViewBuilder content: () -> Content) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                content()
                if let error {
                    Text(verbatim: error)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

private extension View {
    /// Hides the control's own label only at accessibility sizes, where it is drawn above.
    @ViewBuilder
    func labelsHidden(_ hidden: Bool) -> some View {
        if hidden { labelsHidden() } else { self }
    }
}

// MARK: D2 card and the athlete-page entry

/// On the athlete page: the "no plan" line, then the draft's state or "Draft a plan with AI".
struct CoachPlanDraftEntry: View {
    let athleteName: String
    let hasPlan: Bool
    let needsLatestApp: Bool
    let job: CoachPlanDraftCenter.Job?
    var now: Date?
    var onDraft: () -> Void
    var onReview: (UUID) -> Void

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                if !hasPlan {
                    Text(verbatim: CoachPlanDraftCopy.noPlan(athlete: athleteName))
                        .font(.bodyLGScaled)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let job {
                    CoachPlanDraftStatus(job: job, now: now, onDraft: onDraft, onReview: onReview)
                } else {
                    draftButton
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    @ViewBuilder
    private var draftButton: some View {
        Button(action: onDraft) {
            Label(CoachPlanDraftCopy.draftWithAI, systemImage: "sparkles")
                .frame(maxWidth: .infinity, minHeight: 20)
        }
        .buttonStyle(NeonButtonStyle())
        .disabled(needsLatestApp)
        .accessibilityIdentifier("planDraft.entry")
        if needsLatestApp {
            Text(verbatim: CoachWorkoutCopy.needsLatestApp(athlete: athleteName))
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// D2 and what follows it: drafting, lost connection, ready, failed, paused, cap, open draft.
struct CoachPlanDraftStatus: View {
    let job: CoachPlanDraftCenter.Job
    /// Fixed time for screenshots; nil follows the clock.
    var now: Date?
    var onDraft: () -> Void
    var onReview: (UUID) -> Void

    static let slowAfter: TimeInterval = 90

    var body: some View {
        switch job.phase {
        case .drafting(let startedAt):
            TimelineView(.periodic(from: .now, by: 5)) { context in
                progress(lines: [CoachPlanDraftCopy.drafting(athlete: job.athleteName)]
                    + ((now ?? context.date).timeIntervalSince(startedAt) > Self.slowAfter ? [CoachPlanDraftCopy.slow] : []))
            }
        case .waitingForConnection:
            progress(lines: [CoachPlanDraftCopy.drafting(athlete: job.athleteName), CoachPlanDraftCopy.lostConnection])
        case .ready(let versionID):
            VStack(alignment: .leading, spacing: 10) {
                Label { Text(verbatim: CoachPlanDraftCopy.ready(athlete: job.athleteName)) } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentSuccess)
                }
                .font(.bodyLGScaled.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                Button { onReview(versionID) } label: {
                    Text(CoachPlanDraftCopy.review).frame(maxWidth: .infinity, minHeight: 20)
                }
                .buttonStyle(NeonButtonStyle())
                .accessibilityIdentifier("planDraft.review")
            }
        case .failed(let consecutive):
            message(CoachPlanDraftCopy.failure(consecutive: consecutive), action: CoachPlanDraftCopy.retry)
        case .paused:
            message([CoachPlanDraftCopy.paused], action: nil)
        case .capReached(let limit):
            message([limit.map(CoachPlanDraftCopy.capReached(limit:)) ?? CoachPlanDraftCopy.failed], action: nil)
        case .openDraft:
            message([CoachPlanDraftCopy.openDraftExists(athlete: job.athleteName)], action: CoachPlanDraftCopy.draftWithAI)
        }
    }

    private func progress(lines: [String]) -> some View {
        HStack(alignment: .top, spacing: 12) {
            ProgressView().tint(Color.accentPrimary)
            VStack(alignment: .leading, spacing: 6) {
                ForEach(lines, id: \.self) { line in
                    Text(verbatim: line)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("planDraft.progress")
    }

    private func message(_ lines: [String], action: String?) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            ForEach(lines, id: \.self) { line in
                Text(verbatim: line)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let action {
                Button(action: onDraft) {
                    Text(verbatim: action).frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .tint(Color.accentPrimary)
            }
        }
        .accessibilityIdentifier("planDraft.message")
    }
}

// MARK: Ready banner

/// "{Athlete}'s draft is ready · Review", shown anywhere in the app but that athlete's page.
struct CoachDraftReadyBanner: View {
    let athleteName: String
    var onReview: () -> Void
    var onDismiss: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button(action: onReview) {
                HStack(spacing: 8) {
                    Image(systemName: "sparkles").foregroundStyle(Color.accentPrimary).accessibilityHidden(true)
                    Text(verbatim: "\(CoachPlanDraftCopy.ready(athlete: athleteName)) · \(CoachPlanDraftCopy.review)")
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer(minLength: 0)
                }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("planDraft.banner")
            Button(action: onDismiss) {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textSecondary)
            .accessibilityLabel("Dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 4)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .shadow(color: .black.opacity(0.12), radius: 10, y: 4)
    }
}

/// The app shell's overlay: the banner, and the draft it opens.
struct CoachDraftReadyBannerHost: View {
    private let center = CoachPlanDraftCenter.shared
    @State private var reviewing: CoachPlanDraftReviewRequest?

    var body: some View {
        VStack {
            if let job = center.banner, case .ready(let versionID) = job.phase {
                CoachDraftReadyBanner(athleteName: job.athleteName, onReview: {
                    center.dismissBanner(job.athleteID)
                    reviewing = CoachPlanDraftReviewRequest(versionID: versionID, athleteName: job.athleteName)
                }, onDismiss: { center.dismissBanner(job.athleteID) })
                .padding(.horizontal, 16)
                .padding(.top, 8)
                .transition(.move(edge: .top).combined(with: .opacity))
                .task(id: job.athleteID) {
                    UIAccessibility.post(notification: .announcement, argument: CoachPlanDraftCopy.ready(athlete: job.athleteName))
                }
            }
        }
        .animation(.easeOut(duration: 0.25), value: center.banner?.athleteID)
        .sheet(item: $reviewing) { request in
            CoachPlanDraftReviewView(model: CoachPlanDraftReviewModel(versionID: request.versionID, athleteName: request.athleteName))
        }
    }
}

// MARK: Read-only draft (C8.7 replaces this with D3)

struct CoachPlanDraftReviewRequest: Identifiable, Equatable {
    var id: UUID { versionID }
    let versionID: UUID
    let athleteName: String
}

/// One week card: "Week {n} · {dates} · {runs} runs · {km} km", with the phase when the AI set one.
struct CoachPlanDraftWeek: Equatable, Identifiable {
    var id: Int { number }
    let number: Int
    let start: Date
    let end: Date
    let runs: Int
    let km: Double
    let phase: String?

    func line(calendar: Calendar) -> String {
        let style = Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).day().month(.abbreviated)
        let dates = "\(start.formatted(style)) – \(end.formatted(style))"
        let runWord = runs == 1 ? "run" : "runs"
        return "Week \(number) · \(dates) · \(runs) \(runWord) · \(CoachWorkoutFormat.distance((km * 10).rounded() / 10)) km"
    }

    /// Weeks counted from the first workout's day.
    static func weeks(from workouts: [CoachPlanVersionWorkout], calendar: Calendar) -> [CoachPlanDraftWeek] {
        let dated = workouts.compactMap { workout in
            CoachWorkoutDraft.date(workout.scheduledDate, calendar: calendar).map { (date: $0, workout: workout) }
        }.sorted { $0.date < $1.date }
        guard let first = dated.first?.date else { return [] }
        let grouped = Dictionary(grouping: dated) { item in
            (calendar.dateComponents([.day], from: first, to: item.date).day ?? 0) / 7 + 1
        }
        return grouped.keys.sorted().map { number in
            let items = grouped[number] ?? []
            let start = calendar.date(byAdding: .day, value: (number - 1) * 7, to: first) ?? first
            return CoachPlanDraftWeek(
                number: number, start: start, end: calendar.date(byAdding: .day, value: 6, to: start) ?? start,
                runs: items.count, km: items.reduce(0) { $0 + $1.workout.distance },
                phase: items.compactMap(\.workout.trainingPhase).first?.capitalized
            )
        }
    }
}

@MainActor
@Observable
final class CoachPlanDraftReviewModel {
    let versionID: UUID
    let athleteName: String
    let calendar: Calendar
    private(set) var weeks: [CoachPlanDraftWeek] = []
    private(set) var didLoad = false
    private(set) var failed = false
    @ObservationIgnored private let service: any CoachPlanDraftServing

    init(versionID: UUID, athleteName: String, calendar: Calendar = .current,
         service: any CoachPlanDraftServing = SupabaseCoachPlanDraftService()) {
        self.versionID = versionID
        self.athleteName = athleteName
        self.calendar = calendar
        self.service = service
    }

    nonisolated deinit {}

    func load() async {
        failed = false
        do {
            let version = try await service.version(id: versionID)
            weeks = CoachPlanDraftWeek.weeks(from: version.workouts, calendar: calendar)
            didLoad = true
        } catch is CancellationError {
            return
        } catch {
            failed = true
        }
    }
}

struct CoachPlanDraftReviewView: View {
    @State var model: CoachPlanDraftReviewModel
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            CoachPlanDraftReviewContent(model: model)
                .navigationTitle(Text(verbatim: CoachPlanDraftCopy.setupTitle(athlete: model.athleteName)))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Done") { dismiss() }
                    }
                }
        }
        .task { await model.load() }
    }
}

struct CoachPlanDraftReviewContent: View {
    let model: CoachPlanDraftReviewModel

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                // §C.4 D3: persistent, not color-only, with the eye-slash glyph.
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
                    ProgressView().frame(maxWidth: .infinity)
                } else {
                    ForEach(model.weeks) { week in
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
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                        .accessibilityElement(children: .combine)
                    }
                    Text(verbatim: CoachPlanDraftCopy.reviewComingSoon)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding()
        }
        .background(Color.surfaceBase.ignoresSafeArea())
    }
}
