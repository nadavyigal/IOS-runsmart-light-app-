import Observation
import SwiftUI

// C8.2: the B2 workout editor sheet (UX spec §B.4, §B.8 B2 row, §B.9). Create only:
// editing an existing workout is C8.4, steps are C8.3.

/// How a save ended for the screen that opened the editor.
enum CoachWorkoutEditorResult: Equatable {
    /// On the server. The athlete sees it on their next refresh.
    case saved
    /// Kept on this phone (offline). The opener shows the offline toast.
    case queued
}

@MainActor
@Observable
final class CoachWorkoutEditorModel {
    var draft: CoachWorkoutDraft
    let athleteID: UUID
    let athleteName: String
    /// The coach's "today" (the read screens use the coach's days; the server re-checks in the athlete's zone).
    let today: Date
    let calendar: Calendar
    /// Days that already have a workout (loaded or queued). Occupied days get Edit in C8.4, not a second workout.
    let takenDates: Set<String>
    private(set) var isSaving = false
    /// A refused save, shown above Save. The draft is kept.
    private(set) var serverMessage: String?
    /// AC6: the link ended. The banner offers only Discard.
    private(set) var linkEnded = false

    @ObservationIgnored private let initialDraft: CoachWorkoutDraft
    @ObservationIgnored private let service: any CoachWorkoutServing
    @ObservationIgnored private let outbox: CoachWorkoutOutbox
    @ObservationIgnored private let coachID: @MainActor () -> UUID?
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    /// One id per editor, so a retried Save can never add the workout twice.
    @ObservationIgnored private let workoutID = UUID()

    init(athleteID: UUID, athleteName: String, date: Date, today: Date = .now, calendar: Calendar,
         takenDates: Set<String> = [], service: any CoachWorkoutServing = SupabaseCoachWorkoutService(),
         outbox: CoachWorkoutOutbox? = nil,
         coachID: @escaping @MainActor () -> UUID? = CoachFeedbackSession.currentCoachID,
         tracker: (any AnalyticsTracking)? = nil) {
        let start = calendar.startOfDay(for: max(date, today))
        let draft = CoachWorkoutDraft(date: start)
        self.draft = draft
        self.initialDraft = draft
        self.athleteID = athleteID
        self.athleteName = athleteName
        self.today = today
        self.calendar = calendar
        self.takenDates = takenDates
        self.service = service
        self.outbox = outbox ?? .shared
        self.coachID = coachID
        self.tracker = tracker
    }

    nonisolated deinit {}

    var dateRange: ClosedRange<Date> {
        let start = calendar.startOfDay(for: today)
        return start...(calendar.date(byAdding: .day, value: CoachWorkoutDraft.maxDaysAhead, to: start) ?? start)
    }

    var errors: [CoachWorkoutField: String] {
        var result = draft.errors(today: today, calendar: calendar)
        if result[.date] == nil, takenDates.contains(CoachReadDay.iso(draft.date, calendar: calendar)) {
            result[.date] = CoachWorkoutCopy.dateTaken
        }
        return result
    }

    var canSave: Bool { errors.isEmpty && !isSaving && !linkEnded }
    var hasChanges: Bool { draft != initialDraft }
    var isToday: Bool { calendar.isDate(draft.date, inSameDayAs: today) }
    var showsNoteCounter: Bool { draft.note.count >= CoachWorkoutDraft.noteCounterFrom }

    /// Any field change clears the last server message, so it never describes an older draft.
    func edited() { serverMessage = nil }

    /// Nil: the editor stays open (a message or the link banner explains why).
    func save() async -> CoachWorkoutEditorResult? {
        guard canSave else { return nil }
        guard let coachID = coachID() else {
            serverMessage = CoachWorkoutCopy.couldNotSave
            return nil
        }
        isSaving = true
        defer { isSaving = false }
        serverMessage = nil
        let item = PendingCoachWorkout(
            id: workoutID, coachID: coachID, athleteID: athleteID,
            params: draft.params(athleteID: athleteID, workoutID: workoutID, calendar: calendar),
            title: draft.kind.title, summary: draft.summary, createdAt: .now
        )
        switch await outbox.send(item, using: service) {
        case .saved:
            track()
            return .saved
        case .queued:
            track()
            return .queued
        case .failed(.linkEnded):
            linkEnded = true
            return nil
        case .failed(let failure):
            serverMessage = failure.message(athlete: athleteName) ?? CoachWorkoutCopy.couldNotSave
            return nil
        case .skipped:
            serverMessage = CoachWorkoutCopy.couldNotSave
            return nil
        }
    }

    /// v1.3 §3.8. A queued save counts too: the coach saved it, and the queue sends it later.
    private func track() {
        CoachV2Analytics.track(.coachWorkoutSaved(action: "create", sourceBefore: "none", hasSteps: false),
                               to: tracker ?? Analytics.shared)
    }
}

struct CoachWorkoutEditorView: View {
    @State var model: CoachWorkoutEditorModel
    var onFinish: (CoachWorkoutEditorResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDiscard = false
    @FocusState private var focusedField: CoachWorkoutField?

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if model.linkEnded { linkEndedBanner }
                    dateSection
                    typeSection
                    if model.draft.showsTarget {
                        targetSection
                        paceSection
                    }
                    noteSection
                    if let message = model.serverMessage {
                        Text(message)
                            .font(.bodyMD)
                            .foregroundStyle(Color.accentHeart)
                            .accessibilityIdentifier("coachWorkout.serverMessage")
                    }
                    saveButton
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
                .disabled(model.isSaving)
            }
            .background(Color.surfaceBase.ignoresSafeArea())
            .navigationTitle(Text(verbatim: CoachWorkoutCopy.header(athlete: model.athleteName)))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") {
                        if model.hasChanges && !model.linkEnded { confirmsDiscard = true } else { dismiss() }
                    }
                    .frame(minWidth: 44, minHeight: 44)
                    .disabled(model.isSaving)
                    .accessibilityIdentifier("coachWorkout.cancel")
                }
                ToolbarItem(placement: .keyboard) {
                    HStack {
                        Spacer()
                        Button("Done") { focusedField = nil }
                    }
                }
            }
            .confirmationDialog(CoachWorkoutCopy.discardChanges, isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button(CoachWorkoutCopy.discard, role: .destructive) { dismiss() }
                Button(CoachWorkoutCopy.keepEditing, role: .cancel) {}
            }
        }
        .preferredColorScheme(.dark)
        // Swipe-down with unsaved changes goes through Cancel's "Discard changes?" (MVP sheet rule).
        .interactiveDismissDisabled(model.isSaving || (model.hasChanges && !model.linkEnded))
    }

    // MARK: Sections

    private var dateSection: some View {
        fieldCard(error: model.errors[.date]) {
            DatePicker(selection: binding(\.date), in: model.dateRange, displayedComponents: .date) {
                Text("Date").font(.bodyLG)
            }
            .environment(\.calendar, model.calendar)
            .frame(minHeight: 44)
            .accessibilityIdentifier("coachWorkout.date")
            if model.isToday {
                Text(verbatim: CoachWorkoutCopy.todayWarning(athlete: model.athleteName))
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachWorkout.todayWarning")
            }
        }
    }

    private var typeSection: some View {
        fieldCard(error: nil) {
            HStack {
                // A menu picker hides its own label, so the field name is drawn beside it.
                Text("Type").font(.bodyLG).accessibilityHidden(true)
                Spacer()
                Picker("Type", selection: binding(\.kind)) {
                    ForEach(CoachWorkoutKind.allCases) { kind in
                        Text(kind.label).tag(kind)
                    }
                }
                .pickerStyle(.menu)
                .tint(Color.accentPrimary)
                .accessibilityIdentifier("coachWorkout.type")
            }
            .frame(minHeight: 44)
        }
    }

    private var targetSection: some View {
        fieldCard(error: model.errors[.target]) {
            Picker("Target", selection: binding(\.target)) {
                ForEach(CoachWorkoutTarget.allCases) { target in
                    Text(target.label).tag(target)
                }
            }
            .pickerStyle(.segmented)
            .frame(minHeight: 44)
            .accessibilityIdentifier("coachWorkout.target")
            HStack {
                if model.draft.target == .distance {
                    TextField("Distance", text: binding(\.distanceText))
                        .keyboardType(.decimalPad)
                        .focused($focusedField, equals: .target)
                        .accessibilityLabel("Distance in kilometers")
                        .accessibilityIdentifier("coachWorkout.distance")
                    Text("km").foregroundStyle(Color.textSecondary)
                } else {
                    TextField("Time", text: binding(\.minutesText))
                        .keyboardType(.numberPad)
                        .focused($focusedField, equals: .target)
                        .accessibilityLabel("Time in minutes")
                        .accessibilityIdentifier("coachWorkout.minutes")
                    Text("min").foregroundStyle(Color.textSecondary)
                }
            }
            .font(.bodyLG)
            .padding(12)
            .frame(minHeight: 44)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var paceSection: some View {
        fieldCard(error: model.errors[.pace]) {
            Toggle(isOn: binding(\.usesPace)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pace").font(.bodyLG)
                    if !model.draft.usesPace {
                        Text(CoachWorkoutCopy.anyPace).font(.bodyMD).foregroundStyle(Color.textSecondary)
                    }
                }
            }
            .tint(Color.accentPrimary)
            .frame(minHeight: 44)
            .accessibilityIdentifier("coachWorkout.paceToggle")
            if model.draft.usesPace {
                HStack(spacing: 8) {
                    paceWheel("From", keyPath: \.paceFrom)
                    Text("–").foregroundStyle(Color.textSecondary).accessibilityHidden(true)
                    paceWheel("To", keyPath: \.paceTo)
                    Text("/km").foregroundStyle(Color.textSecondary)
                }
            }
        }
    }

    private func paceWheel(_ title: String, keyPath: WritableKeyPath<CoachWorkoutDraft, Int>) -> some View {
        Picker(title, selection: binding(keyPath)) {
            ForEach(CoachWorkoutFormat.paceOptions, id: \.self) { seconds in
                Text(CoachWorkoutFormat.pace(seconds))
                    .monospacedDigit()
                    .environment(\.layoutDirection, .leftToRight)
                    .tag(seconds)
            }
        }
        .pickerStyle(.wheel)
        .frame(maxWidth: .infinity, maxHeight: 120)
        .clipped()
        .accessibilityLabel("\(title) pace")
        .accessibilityValue(CoachWorkoutFormat.spokenPace(model.draft[keyPath: keyPath]))
        .accessibilityIdentifier("coachWorkout.pace\(title)")
    }

    private var noteSection: some View {
        fieldCard(error: model.errors[.note]) {
            Text(verbatim: CoachWorkoutCopy.noteLabel(athlete: model.athleteName) + " (optional)")
                .font(.bodyLG)
            TextEditor(text: binding(\.note))
                .focused($focusedField, equals: .note)
                .frame(minHeight: 100)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(Text(verbatim: CoachWorkoutCopy.noteLabel(athlete: model.athleteName)))
                .accessibilityIdentifier("coachWorkout.note")
            if model.showsNoteCounter {
                Text("\(model.draft.note.count)/\(CoachWorkoutDraft.noteLimit)")
                    .font(.labelSM)
                    .monospacedDigit()
                    .foregroundStyle(model.draft.note.count > CoachWorkoutDraft.noteLimit ? Color.accentHeart : Color.textSecondary)
                    .frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
    }

    private var saveButton: some View {
        Button {
            focusedField = nil
            Task {
                guard let result = await model.save() else { return }
                onFinish(result)
                dismiss()
            }
        } label: {
            Group {
                if model.isSaving {
                    ProgressView().accessibilityLabel("Saving workout")
                } else {
                    Text("Save")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 20)
        }
        .buttonStyle(NeonButtonStyle())
        .disabled(!model.canSave)
        .accessibilityIdentifier("coachWorkout.save")
    }

    private var linkEndedBanner: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: CoachWorkoutCopy.linkEnded(athlete: model.athleteName))
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(CoachWorkoutCopy.discard) { dismiss() }
                    .buttonStyle(NeonButtonStyle(isDestructive: true))
                    .accessibilityIdentifier("coachWorkout.discard")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("coachWorkout.linkEnded")
    }

    // MARK: Helpers

    private func fieldCard<Content: View>(error: String?, @ViewBuilder content: () -> Content) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                content()
                if let error {
                    Text(error)
                        .font(.bodyMD)
                        .foregroundStyle(Color.accentHeart)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func binding<Value>(_ keyPath: WritableKeyPath<CoachWorkoutDraft, Value>) -> Binding<Value> {
        Binding(get: { model.draft[keyPath: keyPath] }, set: { value in
            model.draft[keyPath: keyPath] = value
            model.edited()
        })
    }
}

/// What a screen needs to open the editor for one athlete. Built by the athlete detail.
struct CoachAddWorkoutContext {
    let athleteID: UUID
    let athleteName: String
    let calendar: Calendar
    /// Days (`yyyy-MM-dd`) with a loaded or queued workout.
    let takenDates: Set<String>
    /// AC7: the athlete's app isn't v2 yet.
    let needsLatestApp: Bool
    let onFinish: (CoachWorkoutEditorResult) -> Void

    /// The first free day from today on, within the picker's reach. Today when all are taken.
    func firstFreeDay(from today: Date = .now) -> Date {
        let start = calendar.startOfDay(for: today)
        for offset in 0...CoachWorkoutDraft.maxDaysAhead {
            guard let day = calendar.date(byAdding: .day, value: offset, to: start) else { break }
            if !takenDates.contains(CoachReadDay.iso(day, calendar: calendar)) { return day }
        }
        return start
    }

    /// AC1: "Add workout" belongs on an empty day from today on. Occupied days get Edit in C8.4.
    func offersAdd(on date: Date, isEmpty: Bool, today: Date = .now) -> Bool {
        isEmpty && calendar.startOfDay(for: date) >= calendar.startOfDay(for: today)
            && !takenDates.contains(CoachReadDay.iso(date, calendar: calendar))
    }
}

/// The editor's opening request. A new id per tap, so each open starts a fresh draft.
struct CoachWorkoutEditorRequest: Identifiable {
    let id = UUID()
    let date: Date
}

/// "Add workout", disabled with the AC7 line when the athlete's app isn't v2.
struct CoachAddWorkoutButton: View {
    let context: CoachAddWorkoutContext
    let open: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button(action: open) {
                Label(CoachWorkoutCopy.addWorkout, systemImage: "plus")
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(context.needsLatestApp)
            .accessibilityIdentifier("coachWorkout.add")
            if context.needsLatestApp {
                Text(verbatim: CoachWorkoutCopy.needsLatestApp(athlete: context.athleteName))
                    .font(.bodyMD)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("coachWorkout.needsLatestApp")
            }
        }
    }
}

/// AC3 / AC6: workouts saved on this phone that haven't reached the server yet.
struct CoachPendingWorkoutsList: View {
    let items: [PendingCoachWorkout]
    let athleteName: String
    let calendar: Calendar
    let onDiscard: (UUID) -> Void

    var body: some View {
        if !items.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                ForEach(items) { item in row(item) }
            }
        }
    }

    private func row(_ item: PendingCoachWorkout) -> some View {
        CompactCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Image(systemName: item.status == .waiting ? "clock" : "exclamationmark.circle")
                        .foregroundStyle(item.status == .waiting ? Color.textSecondary : Color.accentHeart)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dayText(item.dateISO) + " · " + item.summary)
                            .font(.bodyMD)
                            .foregroundStyle(Color.textPrimary)
                        Text(verbatim: statusText(item))
                            .font(.bodyMD)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                }
                if item.status != .waiting {
                    Button(CoachWorkoutCopy.discard) { onDiscard(item.id) }
                        .frame(minHeight: 44)
                        .tint(Color.accentPrimary)
                        .accessibilityIdentifier("coachWorkout.pendingDiscard")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coachWorkout.pending")
    }

    private func statusText(_ item: PendingCoachWorkout) -> String {
        switch item.status {
        case .waiting: CoachWorkoutCopy.waitingToSync
        case .linkEnded: CoachWorkoutCopy.linkEnded(athlete: athleteName)
        case .failed: item.failure?.message(athlete: athleteName) ?? CoachWorkoutCopy.couldNotSave
        }
    }

    private func dayText(_ iso: String) -> String {
        let parser = DateFormatter()
        parser.calendar = calendar
        parser.timeZone = calendar.timeZone
        parser.locale = Locale(identifier: "en_US_POSIX")
        parser.dateFormat = "yyyy-MM-dd"
        guard let date = parser.date(from: iso) else { return iso }
        return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.abbreviated).day().month(.abbreviated))
    }
}

#if DEBUG
#Preview("New workout") {
    CoachWorkoutEditorView(
        model: CoachWorkoutEditorModel(
            athleteID: UUID(), athleteName: "Yoni", date: .now, calendar: .current,
            service: MockCoachWorkoutService(), outbox: CoachWorkoutOutbox(defaults: UserDefaults(suiteName: "preview")!),
            coachID: { UUID() }
        ),
        onFinish: { _ in }
    )
}
#endif
