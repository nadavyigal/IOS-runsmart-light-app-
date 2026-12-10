import Observation
import SwiftUI

// C8.2: the B2 workout editor sheet (UX spec §B.4, §B.8 B2 row, §B.9).
// C8.4: the same sheet edits an existing workout (`coach_update_workout`, with its revision).
// C8.3: the B3 step builder (`CoachWorkoutStepsSection`), behind `coachV2Enabled`.
// C8.10: "Save as template" in the ⋯ menu, and the same form edits a template (B8), behind `coachV2Enabled`.

/// How a save ended for the screen that opened the editor.
enum CoachWorkoutEditorResult: Equatable {
    /// On the server. The athlete sees it on their next refresh.
    case saved
    /// Kept on this phone (offline). The opener shows the offline toast.
    case queued
}

/// The row a C8.4 edit starts from, and how to read it again for B11.
struct CoachWorkoutEditTarget {
    let workout: CoachWorkoutSummary
    /// Reads the row again (B11 "Load latest" / "Keep mine"). Nil when it is gone.
    let reload: @MainActor () async throws -> CoachWorkoutSummary?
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
    /// Days that already have a workout (loaded or queued). Occupied days get Edit, not a second workout.
    let takenDates: Set<String>
    /// C8.4: rest rows by day. Adding on such a day replaces the rest row (`coach_update_workout`),
    /// since the server keeps one row per day and a rest row is a row.
    let restRows: [String: CoachWorkoutSummary]
    /// C8.4: the row being edited. Nil for a new workout.
    private(set) var editing: CoachWorkoutSummary?
    private(set) var isSaving = false
    /// A refused save, shown above Save. The draft is kept.
    private(set) var serverMessage: String?
    /// AC6: the link ended. The banner offers only Discard.
    private(set) var linkEnded = false
    /// C8.4 B11: `edit_conflict`. The banner offers Load latest / Keep mine.
    private(set) var conflict = false
    /// C8.3: the step builder is a v2 coach tool. Off for "Plan a workout" for Me and with the flag off.
    let stepsEnabled: Bool
    /// C8.3: the steps before the last delete, for the "Step deleted · Undo" row.
    private(set) var undoSteps: CoachWorkoutSteps?

    @ObservationIgnored private var initialDraft: CoachWorkoutDraft
    @ObservationIgnored private let service: any CoachWorkoutServing
    @ObservationIgnored private let outbox: CoachWorkoutOutbox
    @ObservationIgnored private let coachID: @MainActor () -> UUID?
    @ObservationIgnored private let tracker: (any AnalyticsTracking)?
    @ObservationIgnored private let reload: (@MainActor () async throws -> CoachWorkoutSummary?)?
    /// One id per editor, so a retried Save can never add the workout twice.
    @ObservationIgnored private let workoutID = UUID()
    /// P4.6: set for "Plan a workout" for Me. Nil for a coach adding to an athlete.
    @ObservationIgnored private let ownSave: ((CoachWorkoutDraft) async -> OwnWorkoutSaveResult)?
    /// C8.10: "Save as template" writes here. Nil: no ⋯ menu (flag off, or "Plan a workout" for Me).
    @ObservationIgnored private let templates: (any CoachTemplateServing)?
    /// C8.10: set when the form edits a template instead of a workout.
    private(set) var editingTemplate: CoachWorkoutTemplate?
    /// C8.10: the template's name (template mode), or the "Save as template" name being typed.
    var templateName = ""
    @ObservationIgnored private var initialTemplateName = ""
    /// C8.10: the last template this editor saved (template mode, or "Save as template").
    private(set) var savedTemplate: CoachWorkoutTemplate?
    /// C8.10: the "Save as template" outcome, shown above Save. Not an error unless `templateFailed`.
    private(set) var templateMessage: String?
    private(set) var templateFailed = false
    /// C8.11: "New workout" in Assign. Save hands the draft back instead of writing it.
    @ObservationIgnored private let pick: (@MainActor (CoachWorkoutDraft) -> Void)?

    init(athleteID: UUID, athleteName: String, date: Date, today: Date = .now, calendar: Calendar,
         takenDates: Set<String> = [], restRows: [String: CoachWorkoutSummary] = [:],
         service: any CoachWorkoutServing = SupabaseCoachWorkoutService(),
         outbox: CoachWorkoutOutbox? = nil,
         coachID: @escaping @MainActor () -> UUID? = CoachFeedbackSession.currentCoachID,
         tracker: (any AnalyticsTracking)? = nil, stepsEnabled: Bool = RunSmartFeatures.coachV2Enabled,
         templates: (any CoachTemplateServing)? = SupabaseCoachTemplateService()) {
        let start = calendar.startOfDay(for: max(date, today))
        let draft = CoachWorkoutDraft(date: start)
        self.draft = draft
        self.initialDraft = draft
        self.athleteID = athleteID
        self.athleteName = athleteName
        self.today = today
        self.calendar = calendar
        self.takenDates = takenDates
        self.restRows = restRows
        self.service = service
        self.outbox = outbox ?? .shared
        self.coachID = coachID
        self.tracker = tracker
        self.reload = nil
        self.ownSave = nil
        self.pick = nil
        self.stepsEnabled = stepsEnabled
        self.templates = stepsEnabled ? templates : nil
        dropStepsWhenOff()
    }

    /// P4.6 "Plan a workout" for Me: the same form; Save goes to the runner's own plan.
    init(ownPlanFrom date: Date, today: Date = .now, calendar: Calendar,
         save: @escaping (CoachWorkoutDraft) async -> OwnWorkoutSaveResult) {
        let draft = CoachWorkoutDraft(date: calendar.startOfDay(for: max(date, today)))
        self.draft = draft
        self.initialDraft = draft
        self.athleteID = UUID()
        self.athleteName = ""
        self.today = today
        self.calendar = calendar
        self.takenDates = []
        self.restRows = [:]
        self.service = MockCoachWorkoutService()
        self.outbox = .shared
        self.coachID = { nil }
        self.tracker = nil
        self.reload = nil
        self.ownSave = save
        self.pick = nil
        self.stepsEnabled = false
        self.templates = nil
    }

    /// C8.4: edit an existing workout. The date is fixed here; "Move to…" changes it.
    init(athleteID: UUID, athleteName: String, edit target: CoachWorkoutEditTarget, today: Date = .now,
         calendar: Calendar, service: any CoachWorkoutServing = SupabaseCoachWorkoutService(),
         coachID: @escaping @MainActor () -> UUID? = CoachFeedbackSession.currentCoachID,
         tracker: (any AnalyticsTracking)? = nil, stepsEnabled: Bool = RunSmartFeatures.coachV2Enabled,
         templates: (any CoachTemplateServing)? = SupabaseCoachTemplateService()) {
        let draft = CoachWorkoutDraft(workout: target.workout, calendar: calendar)
        self.draft = draft
        self.initialDraft = draft
        self.athleteID = athleteID
        self.athleteName = athleteName
        self.today = today
        self.calendar = calendar
        self.takenDates = []
        self.restRows = [:]
        self.editing = target.workout
        self.service = service
        self.outbox = .shared
        self.coachID = coachID
        self.tracker = tracker
        self.reload = target.reload
        self.ownSave = nil
        self.pick = nil
        self.stepsEnabled = stepsEnabled
        self.templates = stepsEnabled ? templates : nil
        dropStepsWhenOff()
    }

    /// C8.10: edit a template (B8 row tap). Same fields as a workout, plus the name; no date.
    /// Save writes the template only: workouts already added from it don't change.
    init(template: CoachWorkoutTemplate, today: Date = .now, calendar: Calendar,
         service: any CoachTemplateServing = SupabaseCoachTemplateService()) {
        let draft = CoachWorkoutDraft(workout: template.asWorkout(on: today, calendar: calendar), calendar: calendar)
        self.draft = draft
        self.initialDraft = draft
        self.athleteID = template.id
        self.athleteName = ""
        self.today = today
        self.calendar = calendar
        self.takenDates = []
        self.restRows = [:]
        self.service = MockCoachWorkoutService()
        self.outbox = .shared
        self.coachID = { nil }
        self.tracker = nil
        self.reload = nil
        self.ownSave = nil
        self.pick = nil
        self.stepsEnabled = true
        self.templates = service
        self.editingTemplate = template
        self.templateName = template.name
        self.initialTemplateName = template.name
    }

    /// C8.11: build the workout for Assign (B9 step 1, "New workout"). No date (Assign picks it next),
    /// no name, no write: Save returns the draft through `pick`. Steps are on: Assign is v2 only.
    init(assigning draft: CoachWorkoutDraft? = nil, today: Date = .now, calendar: Calendar,
         pick: @escaping @MainActor (CoachWorkoutDraft) -> Void) {
        let start = draft ?? CoachWorkoutDraft(date: calendar.startOfDay(for: today))
        self.draft = start
        self.initialDraft = start
        self.athleteID = UUID()
        self.athleteName = ""
        self.today = today
        self.calendar = calendar
        self.takenDates = []
        self.restRows = [:]
        self.service = MockCoachWorkoutService()
        self.outbox = .shared
        self.coachID = { nil }
        self.tracker = nil
        self.reload = nil
        self.ownSave = nil
        self.pick = pick
        self.stepsEnabled = true
        self.templates = nil
    }

    nonisolated deinit {}

    var isTemplate: Bool { editingTemplate != nil }
    /// C8.11: the Assign flow's "New workout".
    var isPicking: Bool { pick != nil }

    /// C8.10: the ⋯ menu's "Save as template". Coach workouts only, with v2 on.
    var offersSaveAsTemplate: Bool { templates != nil && !isTemplate && !isOwnPlan }

    /// The draft's own field errors; the date doesn't matter for a template.
    var templateFieldErrors: [CoachWorkoutField: String] {
        draft.errors(today: today, calendar: calendar).filter { $0.key != .date }
    }

    var canSaveAsTemplate: Bool { templateFieldErrors.isEmpty && !isSaving }

    /// Template mode: the name field's message, or nil.
    var nameError: String? {
        guard isTemplate, !CoachTemplateSaveParams.isValidName(templateName) else { return nil }
        return CoachTemplateCopy.nameRange
    }

    /// "Save as template" opens with the summary as the name.
    func prepareTemplateName() {
        templateName = CoachTemplateSaveParams.defaultName(for: draft)
    }

    /// C8.10: the ⋯ menu's "Save as template". A new template every time (its own id).
    @discardableResult
    func saveAsTemplate() async -> CoachWorkoutTemplate? {
        guard let templates, canSaveAsTemplate else { return nil }
        guard CoachTemplateSaveParams.isValidName(templateName) else {
            templateFailed = true
            templateMessage = CoachTemplateCopy.nameRange
            return nil
        }
        isSaving = true
        defer { isSaving = false }
        do {
            let saved = try await templates.save(CoachTemplateSaveParams(
                id: UUID(), name: templateName, draft: draft, calendar: calendar))
            savedTemplate = saved
            templateFailed = false
            templateMessage = CoachTemplateCopy.savedAsTemplate
            return saved
        } catch {
            templateFailed = true
            templateMessage = CoachTemplateError.map(error).message
            return nil
        }
    }

    private func saveTemplate(_ template: CoachWorkoutTemplate) async -> CoachWorkoutEditorResult? {
        guard let templates else { return nil }
        isSaving = true
        defer { isSaving = false }
        serverMessage = nil
        do {
            savedTemplate = try await templates.save(CoachTemplateSaveParams(
                id: template.id, name: templateName, draft: draft, calendar: calendar))
            return .saved
        } catch {
            serverMessage = CoachTemplateError.map(error).message
            return nil
        }
    }

    var isEditing: Bool { editing != nil }
    var isOwnPlan: Bool { ownSave != nil }

    var title: String {
        if isOwnPlan { return AddSheetCopy.planWorkout }
        if isTemplate { return CoachTemplateCopy.editTemplate }
        if isPicking { return CoachAssignCopy.newWorkout }
        guard isEditing else { return CoachWorkoutCopy.header(athlete: athleteName) }
        let weekday = draft.date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(.wide))
        return CoachWorkoutCopy.editHeader(weekday: weekday)
    }

    /// AC1: editing a RunSmart workout makes it the coach's.
    var showsTakeOverLine: Bool {
        guard let editing else { return false }
        return editing.source != "coach"
    }

    /// The type menu, with the row's own type when it isn't one of the menu's.
    var kinds: [CoachWorkoutKind] { isOwnPlan ? CoachWorkoutKind.ownMenu : CoachWorkoutKind.menu(including: draft.kind) }

    var noteLabel: String {
        isOwnPlan || isTemplate || isPicking ? AddSheetCopy.note : CoachWorkoutCopy.noteLabel(athlete: athleteName)
    }

    /// The "may already be out running" line is about an athlete, not the runner's own plan.
    var showsTodayWarning: Bool { isToday && !isOwnPlan && !isTemplate && !isPicking }

    var dateRange: ClosedRange<Date> {
        let start = calendar.startOfDay(for: today)
        return start...(calendar.date(byAdding: .day, value: CoachWorkoutDraft.maxDaysAhead, to: start) ?? start)
    }

    var errors: [CoachWorkoutField: String] {
        if isTemplate {
            var result = templateFieldErrors
            if let nameError { result[.name] = nameError }
            return result
        }
        // Assign picks the date in its next step.
        if isPicking { return templateFieldErrors }
        var result = draft.errors(today: today, calendar: calendar)
        if !isEditing, result[.date] == nil, takenDates.contains(CoachReadDay.iso(draft.date, calendar: calendar)) {
            result[.date] = CoachWorkoutCopy.dateTaken
        }
        return result
    }

    var canSave: Bool { errors.isEmpty && !isSaving && !linkEnded && !conflict }
    var hasChanges: Bool { draft != initialDraft || templateName != initialTemplateName }
    var isToday: Bool { calendar.isDate(draft.date, inSameDayAs: today) }
    var showsNoteCounter: Bool { draft.note.count >= CoachWorkoutDraft.noteCounterFrom }

    /// Any field change clears the last server message, so it never describes an older draft.
    func edited() {
        serverMessage = nil
        templateMessage = nil
    }

    // MARK: C8.3 steps

    /// With v2 off the editor shows the plain fields, so the steps must not override them on Save.
    /// The row's structure is still kept while the plain fields stay as loaded (`keptStructure`).
    private func dropStepsWhenOff() {
        guard !stepsEnabled, draft.steps != nil else { return }
        draft.steps = nil
        initialDraft = draft
    }

    /// B3 shows when the steps define the workout, or for Intervals (it opens with the starter).
    var showsSteps: Bool { stepsEnabled && draft.showsTarget && draft.steps != nil }
    /// "Add steps" on Tempo and Long (§B.4 Steps row).
    var offersSteps: Bool {
        stepsEnabled && draft.showsTarget && draft.steps == nil && !draft.hasUnreadableStructure
            && [.tempo, .long].contains(draft.kind)
    }
    /// An AI or older structure: its text read-only plus "Rebuild as steps".
    var showsUnreadableSteps: Bool { stepsEnabled && draft.showsTarget && draft.hasUnreadableStructure }
    /// The athlete's easy pace for the estimate. Not read by the editor yet: the preview then says
    /// "time depends on pace".
    var easyPace: Int? { nil }

    /// Picking Intervals opens B3 with the starter structure (AC1).
    func kindChanged() {
        guard stepsEnabled, draft.kind == .intervals, draft.steps == nil, !draft.hasUnreadableStructure else { return }
        draft.steps = .starter(.intervals)
    }

    func addSteps(_ starter: CoachWorkoutSteps.Starter? = nil) {
        draft.steps = .starter(starter ?? (draft.kind == .tempo ? .tempo : .intervals))
        undoSteps = nil
        edited()
    }

    /// Also drops the structure kept from the loaded row, so Save sends no steps (Codex P2 on #309).
    func removeSteps() {
        draft.steps = nil
        draft.keptStructure = nil
        undoSteps = nil
        edited()
    }

    func updateSteps(_ change: (inout CoachWorkoutSteps) -> Void) {
        guard var steps = draft.steps else { return }
        change(&steps)
        draft.steps = steps
        undoSteps = nil
        edited()
    }

    func deleteStep(at path: CoachStepPath) {
        guard var steps = draft.steps else { return }
        undoSteps = steps.remove(at: path)
        draft.steps = steps
        edited()
    }

    func undoDelete() {
        guard let undoSteps else { return }
        draft.steps = undoSteps
        self.undoSteps = nil
        edited()
    }

    /// Nil: the editor stays open (a message or the link banner explains why).
    func save() async -> CoachWorkoutEditorResult? {
        guard canSave else { return nil }
        if let pick {
            pick(draft)
            return .saved
        }
        if let ownSave { return await saveOwn(ownSave) }
        if let editingTemplate { return await saveTemplate(editingTemplate) }
        guard let coachID = coachID() else {
            serverMessage = CoachWorkoutCopy.couldNotSave
            return nil
        }
        if let editing, let revision = editing.coachRevision {
            return await update(draft.updateParams(workoutID: editing.id, revision: revision, calendar: calendar),
                                sourceBefore: editing.source ?? "ai")
        }
        let day = CoachReadDay.iso(draft.date, calendar: calendar)
        if let rest = restRows[day], let revision = rest.coachRevision {
            // The day holds a rest row: fill it instead of adding a second row (the server allows one per day).
            return await update(draft.updateParams(workoutID: rest.id, revision: revision, calendar: calendar),
                                sourceBefore: rest.source ?? "ai", action: "create")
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
            track(action: "create", sourceBefore: "none")
            return .saved
        case .queued:
            track(action: "create", sourceBefore: "none")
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

    /// B11 "Load latest": the row as the server has it now. The coach's unsaved changes are dropped.
    func loadLatest() async {
        guard let reload else { return }
        isSaving = true
        defer { isSaving = false }
        do {
            guard let latest = try await reload() else {
                conflict = false
                serverMessage = CoachWorkoutCopy.couldNotSave
                return
            }
            editing = latest
            draft = CoachWorkoutDraft(workout: latest, calendar: calendar)
            initialDraft = draft
            conflict = false
            serverMessage = latest.completed ? CoachWorkoutCopy.alreadyRan(athlete: athleteName) : nil
        } catch {
            serverMessage = CoachWorkoutCopy.couldNotSave
        }
    }

    /// B11 "Keep mine": the same draft, saved against the latest revision.
    func keepMine() async -> CoachWorkoutEditorResult? {
        guard let reload else { return nil }
        isSaving = true
        let latest: CoachWorkoutSummary?
        do {
            latest = try await reload()
        } catch {
            isSaving = false
            serverMessage = CoachWorkoutCopy.couldNotSave
            return nil
        }
        isSaving = false
        guard let latest, latest.coachRevision != nil else {
            conflict = false
            serverMessage = CoachWorkoutCopy.couldNotSave
            return nil
        }
        guard !latest.completed else {
            conflict = false
            serverMessage = CoachWorkoutCopy.alreadyRan(athlete: athleteName)
            return nil
        }
        editing = latest
        conflict = false
        return await save()
    }

    private func saveOwn(_ ownSave: (CoachWorkoutDraft) async -> OwnWorkoutSaveResult) async -> CoachWorkoutEditorResult? {
        isSaving = true
        defer { isSaving = false }
        serverMessage = nil
        switch await ownSave(draft) {
        case .saved: return .saved
        case .noPlan: serverMessage = AddSheetCopy.noPlan
        case .dayTaken: serverMessage = CoachWorkoutCopy.dateTaken
        case .failed: serverMessage = CoachWorkoutCopy.couldNotSave
        }
        return nil
    }

    private func update(_ params: CoachUpdateWorkoutParams, sourceBefore: String,
                        action: String = "update") async -> CoachWorkoutEditorResult? {
        isSaving = true
        defer { isSaving = false }
        serverMessage = nil
        do {
            _ = try await service.update(params)
            track(action: action, sourceBefore: sourceBefore)
            return .saved
        } catch {
            switch CoachWorkoutError.map(error).forExistingWorkout() {
            case .linkEnded: linkEnded = true
            case .editConflict: conflict = true
            case let failure:
                serverMessage = failure.message(athlete: athleteName) ?? CoachWorkoutCopy.couldNotSave
            }
            return nil
        }
    }

    /// v1.3 §3.8. A queued save counts too: the coach saved it, and the queue sends it later.
    private func track(action: String, sourceBefore: String) {
        CoachV2Analytics.track(.coachWorkoutSaved(action: action, sourceBefore: sourceBefore,
                                                  hasSteps: draft.showsTarget && draft.steps != nil),
                               to: tracker ?? Analytics.shared)
    }
}

struct CoachWorkoutEditorView: View {
    @State var model: CoachWorkoutEditorModel
    var onFinish: (CoachWorkoutEditorResult) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var confirmsDiscard = false
    /// C8.10: the "Save as template" name prompt.
    @State private var namesTemplate = false

    var body: some View {
        NavigationStack {
            CoachWorkoutEditorForm(model: model, onFinish: onFinish)
                .navigationTitle(Text(verbatim: model.title))
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") {
                            if model.hasChanges && !model.linkEnded { confirmsDiscard = true } else { dismiss() }
                        }
                        .disabled(model.isSaving)
                        .accessibilityIdentifier("coachWorkout.cancel")
                    }
                    if model.offersSaveAsTemplate {
                        ToolbarItem(placement: .primaryAction) {
                            Menu {
                                Button {
                                    model.prepareTemplateName()
                                    namesTemplate = true
                                } label: {
                                    Label(CoachTemplateCopy.saveAsTemplate, systemImage: "square.on.square")
                                }
                                .disabled(!model.canSaveAsTemplate)
                                .accessibilityIdentifier("coachWorkout.saveAsTemplate")
                            } label: {
                                Image(systemName: "ellipsis.circle")
                                    .frame(minWidth: 44, minHeight: 44)
                            }
                            .disabled(model.isSaving)
                            .accessibilityLabel(CoachTemplateCopy.more)
                            .accessibilityIdentifier("coachWorkout.more")
                        }
                    }
                }
                .confirmationDialog(CoachWorkoutCopy.discardChanges, isPresented: $confirmsDiscard, titleVisibility: .visible) {
                    Button(CoachWorkoutCopy.discard, role: .destructive) { dismiss() }
                    Button(CoachWorkoutCopy.keepEditing, role: .cancel) {}
                }
                .alert(CoachTemplateCopy.saveAsTemplate, isPresented: $namesTemplate) {
                    TextField(CoachTemplateCopy.name, text: $model.templateName)
                        .accessibilityIdentifier("coachWorkout.templateName")
                    Button(CoachTemplateCopy.cancel, role: .cancel) {}
                    Button("Save") { Task { await model.saveAsTemplate() } }
                        .disabled(!CoachTemplateSaveParams.isValidName(model.templateName))
                }
        }
        // Swipe-down with unsaved changes goes through Cancel's "Discard changes?" (MVP sheet rule).
        .interactiveDismissDisabled(model.isSaving || (model.hasChanges && !model.linkEnded))
    }
}

extension CoachWorkoutEditorForm where Header == EmptyView {
    init(model: CoachWorkoutEditorModel, onFinish: @escaping (CoachWorkoutEditorResult) -> Void) {
        self.init(model: model, onFinish: onFinish) { EmptyView() }
    }
}

/// The editor's fields and Save, without the sheet's title bar. P4.6 puts it in the Add sheet
/// under the For and mode pickers (`header`).
struct CoachWorkoutEditorForm<Header: View>: View {
    let model: CoachWorkoutEditorModel
    var onFinish: (CoachWorkoutEditorResult) -> Void
    let header: Header
    @Environment(\.dismiss) private var dismiss
    @FocusState private var focusedField: CoachWorkoutField?
    @Environment(\.dynamicTypeSize) private var typeSize

    init(model: CoachWorkoutEditorModel, onFinish: @escaping (CoachWorkoutEditorResult) -> Void,
         @ViewBuilder header: () -> Header) {
        self.model = model
        self.onFinish = onFinish
        self.header = header()
    }

    /// Label beside the value by default; label above the value at accessibility sizes.
    private var rowLayout: AnyLayout {
        typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout())
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                if model.linkEnded { linkEndedBanner }
                if model.conflict { conflictBanner }
                if model.showsTakeOverLine {
                    Text(verbatim: CoachWorkoutCopy.takesOverAI)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coachWorkout.takeOver")
                }
                if model.isTemplate {
                    nameSection
                } else if !model.isPicking {
                    dateSection
                }
                typeSection
                if model.showsSteps {
                    CoachWorkoutStepsSection(model: model)
                } else if model.draft.showsTarget {
                    targetSection
                    paceSection
                    if model.offersSteps || model.showsUnreadableSteps {
                        CoachWorkoutStepsEntry(model: model)
                    }
                }
                noteSection
                if let message = model.serverMessage {
                    Text(message)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .accessibilityIdentifier("coachWorkout.serverMessage")
                }
                if let message = model.templateMessage {
                    Label(message, systemImage: model.templateFailed ? "exclamationmark.circle" : "checkmark.circle")
                        .font(.bodyMDScaled)
                        .foregroundStyle(model.templateFailed ? Color.accentHeartText : Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coachWorkout.templateMessage")
                }
                saveButton
                if model.isTemplate {
                    // §B.7: template edits apply to future assignments only.
                    Text(verbatim: CoachTemplateCopy.editFooter)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coachTemplate.footer")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
            .disabled(model.isSaving)
        }
        .background(Color.surfaceBase.ignoresSafeArea())
        .onChange(of: model.draft.kind) { _, _ in model.kindChanged() }
        .toolbar {
            ToolbarItem(placement: .keyboard) {
                HStack {
                    Spacer()
                    Button("Done") { focusedField = nil }
                }
            }
        }
    }

    // MARK: Sections

    /// C8.10 template mode: the name replaces the date.
    private var nameSection: some View {
        fieldCard(error: model.errors[.name]) {
            Text(CoachTemplateCopy.name).font(.bodyLGScaled)
            TextField(CoachTemplateCopy.name, text: Binding(get: { model.templateName }, set: { value in
                model.templateName = value
                model.edited()
            }))
            .focused($focusedField, equals: .name)
            .font(.bodyLGScaled)
            .padding(12)
            .frame(minHeight: 44)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .accessibilityIdentifier("coachTemplate.name")
        }
    }

    private var dateSection: some View {
        fieldCard(error: model.errors[.date]) {
            if model.isEditing {
                // The day changes through "Move to…" (B5), which has its own undo.
                rowLayout {
                    Text("Date").font(.bodyLGScaled)
                    if !typeSize.isAccessibilitySize { Spacer() }
                    Text(model.draft.date.formatted(Date.FormatStyle(calendar: model.calendar, timeZone: model.calendar.timeZone)
                        .weekday(.abbreviated).day().month(.abbreviated)))
                        .font(.bodyLGScaled)
                        .foregroundStyle(Color.textSecondary)
                }
                .frame(minHeight: 44)
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("coachWorkout.date")
            } else {
                rowLayout {
                    if typeSize.isAccessibilitySize {
                        Text("Date").font(.bodyLGScaled).accessibilityHidden(true)
                    }
                    DatePicker(selection: binding(\.date), in: model.dateRange, displayedComponents: .date) {
                        Text("Date").font(.bodyLGScaled)
                    }
                    .labelsHidden(typeSize.isAccessibilitySize)
                    .environment(\.calendar, model.calendar)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("coachWorkout.date")
                }
            }
            if model.showsTodayWarning {
                Text(verbatim: CoachWorkoutCopy.todayWarning(athlete: model.athleteName))
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachWorkout.todayWarning")
            }
        }
    }

    private var typeSection: some View {
        fieldCard(error: nil) {
            rowLayout {
                // A menu picker hides its own label, so the field name is drawn beside it.
                Text("Type").font(.bodyLGScaled).accessibilityHidden(true)
                if !typeSize.isAccessibilitySize { Spacer() }
                Picker("Type", selection: binding(\.kind)) {
                    ForEach(model.kinds) { kind in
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
            .font(.bodyLGScaled)
            .padding(12)
            .frame(minHeight: 44)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
    }

    private var paceSection: some View {
        fieldCard(error: model.errors[.pace]) {
            Toggle(isOn: binding(\.usesPace)) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Pace").font(.bodyLGScaled)
                    if !model.draft.usesPace {
                        Text(CoachWorkoutCopy.anyPace).font(.bodyMDScaled).foregroundStyle(Color.textSecondary)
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
            Text(verbatim: model.noteLabel + " (optional)")
                .font(.bodyLGScaled)
            TextEditor(text: binding(\.note))
                .focused($focusedField, equals: .note)
                .frame(minHeight: 100)
                .padding(8)
                .scrollContentBackground(.hidden)
                .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .accessibilityLabel(Text(verbatim: model.noteLabel))
                .accessibilityIdentifier("coachWorkout.note")
            if model.showsNoteCounter {
                Text("\(model.draft.note.count)/\(CoachWorkoutDraft.noteLimit)")
                    .font(.labelSMScaled)
                    .monospacedDigit()
                    .foregroundStyle(model.draft.note.count > CoachWorkoutDraft.noteLimit ? Color.accentHeartText : Color.textSecondary)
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
                    ButtonSpinner().accessibilityLabel("Saving workout")
                } else {
                    Text(model.isPicking ? CoachAssignCopy.useWorkout : "Save")
                }
            }
            .frame(maxWidth: .infinity, minHeight: 20)
        }
        .buttonStyle(NeonButtonStyle())
        .disabled(!model.canSave)
        .accessibilityIdentifier("coachWorkout.save")
    }

    /// B11: the row changed since this editor opened (another phone, or a held move that just landed).
    private var conflictBanner: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(verbatim: CoachWorkoutCopy.changedElsewhere)
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                HStack(spacing: 12) {
                    Button(CoachWorkoutCopy.loadLatest) {
                        Task { await model.loadLatest() }
                    }
                    .buttonStyle(.bordered)
                    .tint(Color.accentPrimary)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("coachWorkout.loadLatest")
                    Button(CoachWorkoutCopy.keepMine) {
                        Task {
                            guard let result = await model.keepMine() else { return }
                            onFinish(result)
                            dismiss()
                        }
                    }
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityIdentifier("coachWorkout.keepMine")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("coachWorkout.conflict")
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
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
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
    /// C8.4: rest rows by day; adding there fills the rest row.
    var restRows: [String: CoachWorkoutSummary] = [:]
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
                    .font(.bodyMDScaled)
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
                        .foregroundStyle(item.status == .waiting ? Color.textSecondary : Color.accentHeartText)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(dayText(item.dateISO) + " · " + item.summary)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textPrimary)
                        Text(verbatim: statusText(item))
                            .font(.bodyMDScaled)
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

// MARK: C8.4 edit, move, delete

/// What the day detail needs to change an athlete's upcoming workouts. Built by the athlete detail;
/// nil when the v2 read isn't on the server (then the coach screens stay read-only).
struct CoachWorkoutActionsContext {
    let athleteName: String
    let calendar: Calendar
    let today: Date
    /// AC3: the B7 confirm adds "Only {Athlete}'s plan changes." on a group plan.
    let isGroupPlan: Bool
    /// The athlete's rows from today through today + 27, rest rows included.
    let upcoming: [CoachWorkoutSummary]
    let isHeld: (UUID) -> Bool
    /// Starts the 5 s undo window and returns to the athlete, where the toast shows.
    let hold: (CoachWorkoutChange, String) -> Void
    let reload: @MainActor (CoachWorkoutSummary) async throws -> CoachWorkoutSummary?
    let onEdited: (CoachWorkoutEditorResult) -> Void

    var todayISO: String { CoachReadDay.iso(today, calendar: calendar) }

    /// AC1: a future, not-completed row with a revision. Today counts (the editor warns about it).
    func canChange(_ workout: CoachWorkoutSummary) -> Bool {
        workout.isEditable && workout.scheduledDate >= todayISO && !isHeld(workout.id)
    }

    func weekday(_ iso: String, style: Date.FormatStyle.Symbol.Weekday = .wide) -> String {
        guard let date = CoachWorkoutDraft.date(iso, calendar: calendar) else { return iso }
        return date.formatted(Date.FormatStyle(calendar: calendar, timeZone: calendar.timeZone).weekday(style))
    }

    func typeLabel(_ workout: CoachWorkoutSummary) -> String {
        CoachWorkoutKind(dbType: workout.type)?.label ?? CoachMetricFormat.workoutTitle(workout.type)
    }

    /// "5 km" or "30 min"; nil for rest or a row with neither.
    func metric(_ workout: CoachWorkoutSummary) -> String? {
        if workout.plannedDistance > 0 { return "\(CoachWorkoutFormat.distance(workout.plannedDistance)) km" }
        if let minutes = workout.plannedDurationMinutes, minutes > 0 { return "\(minutes) min" }
        return nil
    }

    func pickMove(
        _ workout: CoachWorkoutSummary, iso: String,
        onHold: (CoachWorkoutChange, String) -> Void, onOccupied: (CoachMoveConflict) -> Void
    ) -> String? {
        guard canChange(workout) else { return CoachWorkoutCopy.dateTaken }
        let toast = CoachWorkoutCopy.movedTo(weekday: weekday(iso))
        switch CoachMoveTarget.resolve(moving: workout, toISO: iso, todayISO: todayISO, rows: upcoming) {
        case .unchanged:
            break
        case .free:
            onHold(.move(workout, toISO: iso), toast)
        case .rest(let occupant):
            guard !isHeld(occupant.id) else { return CoachWorkoutCopy.dateTaken }
            onHold(.replace(mover: workout, occupant: occupant), toast)
        case .occupied(let occupant):
            guard !isHeld(occupant.id) else { return CoachWorkoutCopy.dateTaken }
            onOccupied(CoachMoveConflict(mover: workout, occupant: occupant))
        case .blocked:
            return CoachWorkoutCopy.dateTaken
        }
        return nil
    }

    func deleteMessage() -> String {
        let body = CoachWorkoutCopy.deleteBody(athlete: athleteName)
        return isGroupPlan ? body + " " + CoachWorkoutCopy.onlyThisAthlete(athlete: athleteName) : body
    }
}

/// "Set by you": the coach's own locked row (canvas row 4).
struct CoachSetByYouTag: View {
    var body: some View {
        Label(CoachWorkoutCopy.setByYou, systemImage: "lock.fill")
            .font(.labelLGScaled.weight(.semibold))
            .foregroundStyle(Color.textSecondary)
            .accessibilityIdentifier("coachWorkout.setByYou")
    }
}

/// B5: pick a day from today to today + 27. B6 and the blocked case are handled by the caller.
struct CoachMoveWorkoutSheet: View {
    let workout: CoachWorkoutSummary
    let context: CoachWorkoutActionsContext
    var lastDayISO: String?
    /// Returns an inline message when the day can't be used; nil when the sheet may close.
    let onPick: (String) -> String?
    @Environment(\.dismiss) private var dismiss
    @State private var date: Date
    @State private var message: String?

    init(workout: CoachWorkoutSummary, context: CoachWorkoutActionsContext, lastDayISO: String? = nil,
         onPick: @escaping (String) -> String?) {
        self.workout = workout
        self.context = context
        self.lastDayISO = lastDayISO
        self.onPick = onPick
        let range = Self.range(context: context, lastDayISO: lastDayISO)
        let scheduled = CoachWorkoutDraft.date(workout.scheduledDate, calendar: context.calendar) ?? context.today
        _date = State(initialValue: min(max(scheduled, range.lowerBound), range.upperBound))
    }

    private static func range(context: CoachWorkoutActionsContext, lastDayISO: String?) -> ClosedRange<Date> {
        let start = context.calendar.startOfDay(for: context.today)
        let horizon = context.calendar.date(byAdding: .day, value: CoachWorkoutDraft.maxDaysAhead, to: start) ?? start
        let planEnd = lastDayISO.flatMap { CoachWorkoutDraft.date($0, calendar: context.calendar) } ?? horizon
        return start...max(start, min(horizon, planEnd))
    }

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 12) {
                DatePicker("Day", selection: $date, in: Self.range(context: context, lastDayISO: lastDayISO), displayedComponents: .date)
                    .datePickerStyle(.graphical)
                    .environment(\.calendar, context.calendar)
                    .tint(Color.accentPrimary)
                    .onChange(of: date) { _, _ in message = nil }
                    .accessibilityIdentifier("coachWorkout.moveDate")
                if let message {
                    Text(verbatim: message)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .accessibilityIdentifier("coachWorkout.moveMessage")
                }
                Button {
                    let iso = CoachReadDay.iso(date, calendar: context.calendar)
                    if let refusal = onPick(iso) { message = refusal } else { dismiss() }
                } label: {
                    Text("Move").frame(maxWidth: .infinity, minHeight: 20)
                }
                .buttonStyle(NeonButtonStyle())
                .accessibilityIdentifier("coachWorkout.moveConfirm")
                Spacer(minLength: 0)
            }
            .padding()
            .background(Color.surfaceBase.ignoresSafeArea())
            .navigationTitle(Text(verbatim: CoachWorkoutCopy.moveTitle(type: context.typeLabel(workout))))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(CoachWorkoutCopy.cancel) { dismiss() }
                }
            }
        }
        .presentationDetents([.large])
    }
}

/// B6: the chosen day has a workout.
struct CoachMoveConflict: Identifiable, Equatable {
    let id = UUID()
    let mover: CoachWorkoutSummary
    let occupant: CoachWorkoutSummary
}

extension View {
    func coachMoveConflict(
        _ conflict: Binding<CoachMoveConflict?>, actions: CoachWorkoutActionsContext?,
        onHold: @escaping (CoachWorkoutChange, String) -> Void
    ) -> some View {
        let item = conflict.wrappedValue
        let occupant = item?.occupant
        let weekday = occupant.flatMap { actions?.weekday($0.scheduledDate) } ?? ""
        let type = occupant.flatMap { actions?.typeLabel($0) } ?? ""
        let metric = occupant.flatMap { actions?.metric($0) }
        let title = CoachWorkoutCopy.occupied(weekday: weekday, type: type, metric: metric)
        return confirmationDialog(
            title, isPresented: Binding(get: { conflict.wrappedValue != nil },
                                        set: { if !$0 { conflict.wrappedValue = nil } }),
            titleVisibility: .visible, presenting: item
        ) { item in
            if CoachWorkoutMovePolicy.offersSwap {
                Button(CoachWorkoutCopy.swapDays) {
                    onHold(.swap(item.mover, item.occupant), CoachWorkoutCopy.swapped(weekday: weekday))
                }
            }
            Button(item.occupant.source == "coach" ? CoachWorkoutCopy.replaceYour(type: type.lowercased())
                   : CoachWorkoutCopy.replaceIt) {
                guard let actions, actions.canChange(item.mover), actions.canChange(item.occupant) else { return }
                onHold(.replace(mover: item.mover, occupant: item.occupant),
                       CoachWorkoutCopy.replaced(weekday: weekday))
            }
            Button(CoachWorkoutCopy.cancel, role: .cancel) {}
        }
    }
}

/// The toast's text and its Undo, for a held change.
struct CoachUndoToast: View {
    let text: String
    var onUndo: (() -> Void)?
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes "Undo" goes under the text, so words never break mid-word.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(verbatim: text)
                .font(.bodyMDScaled.weight(.semibold))
                .foregroundStyle(Color.surfaceCard)
                .fixedSize(horizontal: false, vertical: true)
            if let onUndo {
                if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
                Button(CoachWorkoutCopy.undo, action: onUndo)
                    .font(.bodyMDScaled.weight(.heavy))
                    .foregroundStyle(Color.accentPrimaryOnNight)
                    .frame(minWidth: 44, minHeight: 44)
                    .accessibilityIdentifier("coachWorkout.undo")
            }
        }
        .padding(.leading, 20)
        .padding(.trailing, onUndo == nil ? 20 : 10)
        .padding(.vertical, onUndo == nil || typeSize.isAccessibilitySize ? 14 : 2)
        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
        // Night toast with white text (AthleteConfirm board), like the athlete's undo toast.
        .background(Color.textPrimary, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("coachWorkout.toast")
    }
}

private extension View {
    /// Hides the control's own label only when asked (the editor shows it above at accessibility sizes).
    @ViewBuilder
    func labelsHidden(_ hidden: Bool) -> some View {
        if hidden { labelsHidden() } else { self }
    }
}
