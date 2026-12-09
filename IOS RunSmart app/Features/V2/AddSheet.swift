import Observation
import SwiftUI

// P4.6: one Add sheet, two modes. Log a run (past, saves to history) and Plan a workout (today or later).
// A coach gets a For picker on an athlete's page: Me or that athlete. Log a run is for Me only.
// Planning for an athlete is the C8.2 path (`coach_create_workout`); for Me it adds to the runner's own plan.

nonisolated enum AddSheetCopy {
    static let title = "Add"
    static let logRun = "Log a run"
    static let planWorkout = "Plan a workout"
    static let forLabel = "For"
    static let me = "Me"
    static let note = "Note"
    static let noPlan = "Set up your plan first. Then you can add workouts to it."
    static let athleteHint = "To plan for an athlete, open their page."
    static let addedToYourPlan = "Added to your plan"
}

enum AddSheetMode: String, CaseIterable, Identifiable {
    case log, plan

    var id: String { rawValue }
    var label: String { self == .log ? AddSheetCopy.logRun : AddSheetCopy.planWorkout }
}

enum AddSheetRecipient: Hashable {
    case me, athlete
}

@MainActor
@Observable
final class AddSheetModel {
    var mode: AddSheetMode
    var recipient: AddSheetRecipient {
        didSet { if recipient == .athlete { mode = .plan } }
    }
    /// The athlete whose page opened the sheet. Nil: no For picker.
    let athleteName: String?
    let own: CoachWorkoutEditorModel
    let athlete: CoachWorkoutEditorModel?
    /// Held here, not in the form, so switching modes keeps what the runner typed.
    let log = AddRunLogDraft()

    init(mode: AddSheetMode, own: CoachWorkoutEditorModel, athlete: CoachWorkoutEditorModel? = nil) {
        self.own = own
        self.athlete = athlete
        self.athleteName = athlete?.athleteName
        self.recipient = athlete == nil ? .me : .athlete
        self.mode = athlete == nil ? mode : .plan
    }

    nonisolated deinit {}

    var showsForPicker: Bool { athlete != nil }
    var showsModePicker: Bool { recipient == .me }

    /// The form Plan a workout shows and saves.
    var plan: CoachWorkoutEditorModel {
        recipient == .athlete ? athlete ?? own : own
    }

    /// Every draft the sheet keeps, whichever one is on screen.
    var hasChanges: Bool {
        log.hasChanges || Self.unsaved(own) || athlete.map(Self.unsaved) == true
    }
    var isSaving: Bool { log.isSaving || own.isSaving || athlete?.isSaving == true }

    /// An ended link cannot save, so its edit is not worth a prompt.
    private static func unsaved(_ editor: CoachWorkoutEditorModel) -> Bool {
        editor.hasChanges && !editor.linkEnded
    }
}

/// Log a run's fields. An edit after a save clears the confirmation, so the next save is a new run.
@MainActor
@Observable
final class AddRunLogDraft {
    var kind: WorkoutKind = .easy { didSet { edited() } }
    var date: Date { didSet { edited() } }
    var distanceKm = 5.0 { didSet { edited() } }
    var durationMinutes = 30 { didSet { edited() } }
    var heartRateText = "" { didSet { edited() } }
    var notes = "" { didSet { edited() } }
    var savedRun: RecordedRun?
    var isSaving = false
    private(set) var revision = 0
    private let startDate: Date

    init(date: Date = .now) {
        self.date = date
        startDate = date
    }

    nonisolated deinit {}

    /// A saved run stays saved: Save turns back on only after a field changes, so a second tap never logs a duplicate.
    var canSave: Bool { !isSaving && savedRun == nil }

    var hasChanges: Bool {
        guard savedRun == nil else { return false }
        return kind != .easy || date != startDate || distanceKm != 5.0 || durationMinutes != 30
            || !heartRateText.isEmpty || !notes.isEmpty
    }

    /// An edit made while the save was running stays unsaved, so Cancel still asks.
    func finishSave(_ run: RecordedRun?, revision savedRevision: Int) {
        isSaving = false
        if revision == savedRevision { savedRun = run }
    }

    private func edited() {
        savedRun = nil
        revision += 1
    }
}

extension AddSheetModel {
    /// The runner's own sheet (the general + button).
    static func runner(services: any RunSmartServiceProviding, mode: AddSheetMode = .log,
                       today: Date = .now, calendar: Calendar = .current) -> AddSheetModel {
        AddSheetModel(mode: mode, own: ownPlan(services: services, date: today, today: today, calendar: calendar))
    }

    /// A coach on an athlete's page: For starts on the athlete.
    static func coach(services: any RunSmartServiceProviding, context: CoachAddWorkoutContext, date: Date,
                      today: Date = .now) -> AddSheetModel {
        let athlete = CoachWorkoutEditorModel(
            athleteID: context.athleteID, athleteName: context.athleteName, date: date, today: today,
            calendar: context.calendar, takenDates: context.takenDates, restRows: context.restRows
        )
        return AddSheetModel(mode: .plan, own: ownPlan(services: services, date: date, today: today, calendar: .current),
                             athlete: athlete)
    }

    private static func ownPlan(services: any RunSmartServiceProviding, date: Date, today: Date,
                                calendar: Calendar) -> CoachWorkoutEditorModel {
        CoachWorkoutEditorModel(ownPlanFrom: date, today: today, calendar: calendar) { draft in
            await services.addOwnWorkout(draft, calendar: calendar)
        }
    }
}

/// The sheet's body. `header` sits above the pickers (the general + screen's title block).
struct AddSheetContent<Header: View>: View {
    let model: AddSheetModel
    var showsAthleteHint = false
    var onFinish: (AddSheetRecipient, CoachWorkoutEditorResult) -> Void
    let header: Header

    init(model: AddSheetModel, showsAthleteHint: Bool = false,
         onFinish: @escaping (AddSheetRecipient, CoachWorkoutEditorResult) -> Void,
         @ViewBuilder header: () -> Header) {
        self.model = model
        self.showsAthleteHint = showsAthleteHint
        self.onFinish = onFinish
        self.header = header()
    }

    var body: some View {
        switch model.mode {
        case .log:
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
                    header
                    pickers
                    AddRunLogForm(draft: model.log)
                }
                .padding(20)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color.surfaceBase.ignoresSafeArea())
        case .plan:
            let recipient = model.recipient
            CoachWorkoutEditorForm(model: model.plan, onFinish: { onFinish(recipient, $0) }) {
                header
                pickers
            }
            .id(recipient)
        }
    }

    private var pickers: some View {
        @Bindable var model = model
        return VStack(alignment: .leading, spacing: 12) {
            if model.showsForPicker, let name = model.athleteName {
                Picker(AddSheetCopy.forLabel, selection: $model.recipient) {
                    Text(AddSheetCopy.me).tag(AddSheetRecipient.me)
                    Text(verbatim: name).tag(AddSheetRecipient.athlete)
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityLabel(AddSheetCopy.forLabel)
                .accessibilityIdentifier("addSheet.for")
            }
            if model.showsModePicker {
                Picker(AddSheetCopy.title, selection: $model.mode) {
                    ForEach(AddSheetMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                .frame(minHeight: 44)
                .accessibilityIdentifier("addSheet.mode")
            }
            if showsAthleteHint, model.mode == .plan, !model.showsForPicker {
                Text(AddSheetCopy.athleteHint)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("addSheet.athleteHint")
            }
        }
    }
}

/// The sheet as a coach opens it from an athlete's page: title bar, Cancel, "Discard changes?".
struct AddSheetModal: View {
    @State var model: AddSheetModel
    var onFinish: (AddSheetRecipient, CoachWorkoutEditorResult) -> Void
    @State private var confirmsDiscard = false

    var body: some View {
        NavigationStack {
            AddSheetContent(model: model, onFinish: onFinish) { EmptyView() }
                .navigationTitle(AddSheetCopy.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        AddSheetCancelButton(model: model, confirmsDiscard: $confirmsDiscard)
                    }
                }
        }
        .addSheetDiscardGuard(model: model, confirmsDiscard: $confirmsDiscard)
    }
}

/// Cancel: closes at once with nothing unsaved, otherwise asks first.
struct AddSheetCancelButton: View {
    let model: AddSheetModel
    @Binding var confirmsDiscard: Bool
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        Button(CoachWorkoutCopy.cancel) {
            if model.hasChanges { confirmsDiscard = true } else { dismiss() }
        }
        .disabled(model.isSaving)
        .accessibilityIdentifier("addSheet.cancel")
    }
}

/// Blocks swipe-to-close while a draft is unsaved or a save runs, and owns "Discard changes?".
private struct AddSheetDiscardGuard: ViewModifier {
    let model: AddSheetModel
    @Binding var confirmsDiscard: Bool
    @Environment(\.dismiss) private var dismiss

    func body(content: Content) -> some View {
        content
            .confirmationDialog(CoachWorkoutCopy.discardChanges, isPresented: $confirmsDiscard, titleVisibility: .visible) {
                Button(CoachWorkoutCopy.discard, role: .destructive) { dismiss() }
                Button(CoachWorkoutCopy.keepEditing, role: .cancel) {}
            }
            .interactiveDismissDisabled(model.isSaving || model.hasChanges)
    }
}

extension View {
    func addSheetDiscardGuard(model: AddSheetModel, confirmsDiscard: Binding<Bool>) -> some View {
        modifier(AddSheetDiscardGuard(model: model, confirmsDiscard: confirmsDiscard))
    }
}

private struct IsCoachAccountKey: EnvironmentKey {
    static let defaultValue = false
}

extension EnvironmentValues {
    /// P4.6: the signed-in user is a coach (Coach mode on). The Add sheet then says where athlete planning lives.
    var isCoachAccount: Bool {
        get { self[IsCoachAccountKey.self] }
        set { self[IsCoachAccountKey.self] = newValue }
    }
}
