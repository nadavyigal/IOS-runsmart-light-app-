import Combine
import Network
import SwiftUI

/// C5 data for one athlete: this week and last week, read through Story 2.2's consent-checked RPCs.
@MainActor
final class CoachAthleteDetailModel: ObservableObject {
    @Published private(set) var current: CoachAthleteWeekDays?
    @Published private(set) var previous: CoachAthleteWeekDays?
    @Published private(set) var calendarWeeks: [CoachAthleteWeekDays] = []
    @Published private(set) var planEndISO: String?
    @Published private(set) var calendarRestRows: [String: CoachWorkoutSummary] = [:]
    @Published private(set) var hasPlan = true
    @Published private(set) var updatedAt: Date?
    @Published private(set) var failure = false
    @Published private(set) var offline = false
    @Published private(set) var revoked = false
    /// C7.3 AC4: the athlete's run notes the coach may read, by run id. Always empty when Coach v2 is off.
    @Published private(set) var runNotes: [Int: String] = [:]
    /// C8.4: the athlete's rows from today through today + 27, rest rows included, as the server has
    /// them (held changes not applied). Move and Add look here for an occupied day.
    @Published private(set) var upcoming: [CoachWorkoutSummary] = []
    /// C8.4: true when the v2 read answered (rows carry a revision), so Edit / Move / Delete can show.
    @Published private(set) var canEditWorkouts = false
    private(set) var calendar = Calendar(identifier: .gregorian)
    /// The last load, kept so a held change (5 s undo) redraws the weeks without a fetch.
    private var loaded: (workouts: [CoachWorkoutSummary], runs: [CoachRunSummary], now: Date, week: CoachAthleteWeek)?
    private var held: [CoachWorkoutChange] = []
    let athleteID: UUID
    let coachV2: Bool
    private let service: any CoachReadServing
    private let fetchNotes: @Sendable ([Int]) async throws -> [Int: String]
    private var inFlight: Task<Void, Never>?

    init(
        athleteID: UUID, service: any CoachReadServing = CoachReadService(), coachV2: Bool = false,
        fetchNotes: @escaping @Sendable ([Int]) async throws -> [Int: String] = { try await CoachRunNotesFetcher.notes(runIDs: $0) }
    ) {
        self.athleteID = athleteID
        self.service = service
        self.coachV2 = coachV2
        self.fetchNotes = fetchNotes
    }

    var hasRuns: Bool {
        [current, previous].compactMap { $0 }.flatMap(\.days)
            .contains { !$0.extraRuns.isEmpty || !$0.notCountedRuns.isEmpty || $0.workouts.contains { $0.run != nil } }
    }

    /// The week strips show with a plan, or without one when the athlete still has recorded runs.
    var showsWeeks: Bool { current != nil && (hasPlan || hasRuns) }

    /// A second call while a load is running waits for that load, so pull-to-refresh never ends early.
    func load(now: Date = .now, locale: Locale = .current, timeZone: TimeZone = .current) async {
        if let inFlight {
            await inFlight.value
            return
        }
        let task = Task { await perform(now: now, locale: locale, timeZone: timeZone) }
        inFlight = task
        await task.value
        inFlight = nil
    }

    private func perform(now: Date, locale: Locale, timeZone: TimeZone) async {
        failure = false
        offline = false
        do {
            // The roster is the consent check: a revoked or missing link drops the athlete from it.
            let athletes = try await service.listAthletes()
            guard let athlete = athletes.first(where: { $0.athleteID == athleteID }) else {
                revoked = true
                current = nil
                previous = nil
                runNotes = [:]
                calendarWeeks = []
                calendarRestRows = [:]
                planEndISO = nil
                upcoming = []
                loaded = nil
                return
            }
            hasPlan = athlete.hasActivePlan
            let week = CoachAthleteWeek(now: now, locale: locale, timeZone: timeZone)
            calendar = week.calendar
            let previousStart = week.calendar.date(byAdding: .day, value: -7, to: week.interval.start)!
            // C8.4: through today + 27 too, the reach of Add and Move (§B.4, §B.6).
            let reach = week.calendar.date(byAdding: .day, value: CoachWorkoutDraft.maxDaysAhead,
                                           to: week.calendar.startOfDay(for: now)) ?? week.lastDay
            async let planned = service.workouts(
                from: previousStart, to: max(week.lastDay, reach), athleteIDs: [athleteID], calendar: week.calendar
            )
            // The server filters run dates in UTC. Fetch the boundary dates and then use the coach's days.
            async let recorded = service.runs(
                from: previousStart, to: now, athleteIDs: [athleteID], calendar: .coachRunUTC
            )
            async let plans = activePlans(for: athlete)
            let (workouts, runs, active) = try await (planned, recorded, plans)
            planEndISO = active.first { $0.athleteID == athleteID }?.endDate
            let athleteRuns = runs.filter { $0.athleteID == athleteID }
            let athleteWorkouts = workouts.filter { $0.athleteID == athleteID }
            runNotes = coachV2 ? await notes(for: athleteRuns) : [:]
            let todayISO = CoachReadDay.iso(now, calendar: week.calendar)
            upcoming = athleteWorkouts.filter { $0.scheduledDate >= todayISO }
            canEditWorkouts = coachV2 && athleteWorkouts.contains { $0.coachRevision != nil }
                || (coachV2 && athleteWorkouts.isEmpty && !CoachReadV2Availability.shared.isMissing)
            loaded = (athleteWorkouts, athleteRuns, now, week)
            rebuild()
            updatedAt = now
        } catch {
            guard !Task.isCancelled, !(error is CancellationError) else { return }
            let code = (error as? URLError)?.code
            offline = code == .notConnectedToInternet || code == .networkConnectionLost
            failure = true
        }
    }

    private func activePlans(for athlete: CoachAthleteSummary) async throws -> [CoachPlanSummary] {
        guard coachV2, athlete.hasActivePlan else { return [] }
        return try await service.plan(for: athleteID)
    }

    /// How many held changes the weeks show now.
    var heldCount: Int { held.count }

    /// C8.4: the weeks as they will be once the held changes are sent. Undo puts them back.
    func show(held changes: [CoachWorkoutChange]) {
        guard changes != held else { return }
        held = changes
        rebuild()
    }

    private func rebuild() {
        guard let loaded else { return }
        let workouts = held.reduce(loaded.workouts) { $1.applied(to: $0) }
        let weeks = CoachAthleteDays.calendarWeeks(
            workouts: workouts, runs: loaded.runs, now: loaded.now, week: loaded.week,
            upcomingWeeks: coachV2 && hasPlan ? 3 : 0, showsStoredCompletion: coachV2 && hasPlan
        )
        current = weeks[1]
        previous = weeks[0]
        calendarWeeks = Array(weeks.dropFirst())
        calendarRestRows = Dictionary(
            workouts.filter { !WorkoutAdherence.counts($0) }.map { ($0.scheduledDate, $0) },
            uniquingKeysWith: { first, _ in first }
        )
    }

    /// B11: the row as the server has it now. Nil when it is gone from the plan.
    func latest(_ workoutID: UUID, iso: String) async throws -> CoachWorkoutSummary? {
        guard let date = CoachWorkoutDraft.date(iso, calendar: calendar) else { return nil }
        let rows = try await service.workouts(from: date, to: date, athleteIDs: [athleteID], calendar: calendar)
        return rows.first { $0.id == workoutID }
    }

    /// Reads only runs the server marked `has_note`. A failed read never fails the week:
    /// notes from the last good read stay, and a run without one shows no note.
    private func notes(for runs: [CoachRunSummary]) async -> [Int: String] {
        let ids = runs.filter(\.hasNote).map(\.id)
        guard !ids.isEmpty else { return [:] }
        if let fresh = try? await fetchNotes(ids) { return fresh }
        let kept = Set(ids)
        return runNotes.filter { kept.contains($0.key) }
    }
}

/// C7.3 AC4: what the coach may see of an athlete's shared effort and notes. Nil when Coach v2 is off.
struct CoachDaySharing: Equatable {
    let athleteName: String
    let notes: [Int: String]
}

/// C7.3 AC4: the lines under Actual for one run. Empty when sharing is off, effort is not shared
/// and there is no readable note. A hidden note comes back as `has_note` false, so it shows nothing.
nonisolated struct CoachRunSharingLines: Equatable {
    let effort: String?
    let spokenEffort: String?
    let note: String?
    let attribution: String?
    let spokenNote: String?

    var isEmpty: Bool { effort == nil && note == nil }

    init(run: CoachRunSummary, sharing: CoachDaySharing?) {
        guard let sharing else {
            effort = nil; spokenEffort = nil; note = nil; attribution = nil; spokenNote = nil
            return
        }
        effort = CoachRunSharingCopy.effort(run.rpe)
        spokenEffort = effort == nil ? nil : run.rpe.map { "Effort, \($0) of 10" }
        let text = run.hasNote ? sharing.notes[run.id]?.trimmingCharacters(in: .whitespacesAndNewlines) : nil
        if let text, !text.isEmpty {
            note = CoachRunSharingCopy.quotedNote(text)
            attribution = CoachRunSharingCopy.attribution(athlete: sharing.athleteName)
            spokenNote = "Note from \(sharing.athleteName): \(text)"
        } else {
            note = nil; attribution = nil; spokenNote = nil
        }
    }
}

/// C5 Athlete detail. Plan data is read-only; the coach can write feedback (Story 3.1).
struct CoachAthleteDetailView: View {
    let destination: CoachAthleteDestination
    @StateObject private var model: CoachAthleteDetailModel
    @StateObject private var feedback: CoachFeedbackStore
    @Environment(\.dismiss) private var dismiss
    @State private var showsPreviousWeek = false
    @State private var composer: CoachFeedbackRequest?
    @State private var showsWelcomeEditor = false
    /// C7.1: set once, after the first load, to open on the day the Today row was urgent for.
    @State private var focusedDayISO: String?
    @State private var didFocus = false
    /// C7.11: "Remove {Athlete}". v2 only (flag-off AC); the server does not need the athlete on v2.
    @StateObject private var removeModel = RemoveAthleteModel()
    @State private var showsRemoveSheet = false
    /// C8.2: the workout editor, and the toast after a save.
    @State private var editorRequest: CoachWorkoutEditorRequest?
    @State private var workoutToast: String?
    @Environment(\.runSmartServices) private var services
    private let workoutOutbox = CoachWorkoutOutbox.shared
    private let workoutService: any CoachWorkoutServing = SupabaseCoachWorkoutService()
    /// C8.4: move / delete / replace held for 5 s behind "… · Undo".
    private let changes = CoachWorkoutChangeQueue.shared
    /// Called after the link ended, before the detail closes, so the roster reloads.
    private let onRemoved: () -> Void
    /// C8.4 AC3: the coach runs a group plan, so a delete says only this athlete's plan changes.
    private let isGroupPlan: Bool
    /// P4.4: this athlete's pain and "something off" flags, shown on top. Coach v2 only.
    @ObservedObject private var flagStore = CoachFlagStore.shared
    @State private var flags: [CoachRunFlag] = []
    /// C8.6 / C8.7: D1, the running draft, D3 review, Edit plan clone, D5 versions.
    @State private var showsDraftSetup = false
    @State private var reviewingDraft: CoachPlanDraftReviewRequest?
    @State private var pendingDraftReview: CoachPlanDraftReviewRequest?
    @State private var showsVersions = false
    @State private var editPlanMessage: String?
    @State private var isCloningPlan = false
    private let drafts = CoachPlanDraftCenter.shared
    private let draftService: any CoachPlanDraftServing = SupabaseCoachPlanDraftService()

    init(destination: CoachAthleteDestination, service: any CoachReadServing = CoachReadService(),
         feedbackService: any CoachFeedbackServing = SupabaseCoachFeedbackService(),
         replyService: any CoachFeedbackReplyFetching = SupabaseCoachFeedbackReplyService(),
         isGroupPlan: Bool = false,
         onRemoved: @escaping () -> Void = {}) {
        self.destination = destination
        self.onRemoved = onRemoved
        self.isGroupPlan = isGroupPlan
        _model = StateObject(wrappedValue: CoachAthleteDetailModel(
            athleteID: destination.athleteID, service: service, coachV2: destination.coachV2
        ))
        _feedback = StateObject(wrappedValue: Self.feedbackStore(
            destination: destination, service: feedbackService, replies: replyService
        ))
    }

    /// C7.7: replies under the notes, only for a Coach v2 athlete (no reply call otherwise).
    private static func feedbackStore(destination: CoachAthleteDestination, service: any CoachFeedbackServing,
                                      replies: any CoachFeedbackReplyFetching) -> CoachFeedbackStore {
        let store = CoachFeedbackStore(athleteID: destination.athleteID, athleteName: destination.name, service: service)
        if destination.coachV2 { store.enableReplies(replies) }
        return store
    }

    var body: some View {
        ScrollView(showsIndicators: false) {
            VStack(alignment: .leading, spacing: 14) {
                content
                // Story 4.2 adds the edit action and draft bar here. Nothing renders yet.
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 140)
        }
        .navigationTitle(destination.name)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar(.visible, for: .navigationBar)
        .toolbar {
            if !model.revoked, !feedback.revoked {
                ToolbarItem(placement: .topBarTrailing) {
                    Menu {
                        Button("Welcome note for \(destination.name)") { showsWelcomeEditor = true }
                        if destination.coachV2 {
                            Button(CoachPlanDraftCopy.editPlan) {
                                Task { await cloneLivePlan() }
                            }
                            .disabled(isCloningPlan || destination.needsLatestApp)
                            Button(CoachPlanDraftCopy.versions) { showsVersions = true }
                            Button(role: .destructive) {
                                removeModel.cancel()
                                showsRemoveSheet = true
                            } label: {
                                Text(verbatim: CoachRemovalCopy.menuItem(athlete: destination.name))
                            }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle")
                            .frame(width: 44, height: 44)
                    }
                    .accessibilityLabel("Athlete menu")
                }
            }
        }
        .sheet(isPresented: $showsWelcomeEditor) {
            CoachWelcomeEditor(athlete: destination)
        }
        .sheet(isPresented: $showsRemoveSheet) {
            RemoveAthleteSheet(athleteName: destination.name, model: removeModel) {
                guard await removeModel.confirm(athleteID: destination.athleteID,
                                                athleteName: destination.name) else { return }
                showsRemoveSheet = false
                onRemoved()
                dismiss()
            }
        }
        .task {
            await flushWorkouts()
            await model.load()
        }
        .task {
            await feedback.load()
            await feedback.loadReplies()
        }
        .task { await loadFlags() }
        // A sent (or undone) Mark handled leaves the queue: reread, so a handled flag stops showing.
        .onChange(of: flagStore.pending.count) { old, new in
            if new < old { Task { await loadFlags() } }
        }
        .refreshable {
            await flushWorkouts()
            await model.load()
            await feedback.load()
            await feedback.loadReplies()
            await loadFlags()
        }
        .onAppear {
            feedback.startReachability()
            drafts.visibleAthleteID = destination.athleteID
        }
        .onDisappear {
            feedback.stopReachability()
            if drafts.visibleAthleteID == destination.athleteID { drafts.visibleAthleteID = nil }
        }
        .sheet(isPresented: $showsDraftSetup, onDismiss: {
            reviewingDraft = pendingDraftReview
            pendingDraftReview = nil
        }) {
            CoachPlanDraftSetupView(
                model: CoachPlanDraftSetupModel(athleteID: destination.athleteID, athleteName: destination.name,
                                                calendar: model.calendar),
                onOpenDraft: {
                    pendingDraftReview = CoachPlanDraftReviewRequest(
                        versionID: $0, athleteName: destination.name, athleteID: destination.athleteID)
                }
            )
        }
        .sheet(item: $reviewingDraft) { request in
            CoachPlanDraftReviewView(model: CoachPlanDraftReviewModel(
                versionID: request.versionID, athleteName: request.athleteName,
                athleteID: request.athleteID ?? destination.athleteID, calendar: model.calendar,
                loadLive: { await Self.liveDraftWorkouts(athleteID: destination.athleteID, calendar: model.calendar) }
            ), onFinished: { Task { await model.load() } })
        }
        .sheet(isPresented: $showsVersions) {
            CoachPlanVersionsView(model: CoachPlanVersionsModel(
                athleteID: destination.athleteID, athleteName: destination.name, calendar: model.calendar
            ))
        }
        .alert("Edit plan", isPresented: Binding(
            get: { editPlanMessage != nil },
            set: { if !$0 { editPlanMessage = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(verbatim: editPlanMessage ?? "")
        }
        .sheet(item: $composer) { request in
            CoachFeedbackComposer(request: request, store: feedback,
                                  onSaved: { feedback.upsert($0) }, onRevoked: { feedback.markRevoked() })
        }
        .sheet(item: $editorRequest) { request in
            if let context = addWorkoutContext {
                AddSheetModal(model: .coach(services: services, context: context, date: request.date)) { recipient, result in
                    if recipient == .athlete { context.onFinish(result) } else { workoutToast = AddSheetCopy.addedToYourPlan }
                }
            }
        }
        .overlay(alignment: .bottom) { toast }
        .onChange(of: changes.held) { _, _ in
            // A new hold redraws now. A change that left the queue (sent or undone) is redrawn by
            // handleChangeResult, after the reload, so the week never flashes the old day.
            let mine = heldChanges
            if mine.count >= model.heldCount { model.show(held: mine) }
        }
        .onChange(of: changes.results[destination.athleteID]) { _, _ in handleChangeResult() }
        .onChange(of: feedback.revoked) { _, revoked in
            if revoked { Task { await model.load() } }
        }
        .onChange(of: model.updatedAt) { _, _ in focusRequestedDay() }
        .navigationDestination(item: $focusedDayISO) { iso in
            if let day = dayFor(iso), let strip = weekContaining(iso) {
                CoachDayDetailView(
                    day: day, calendar: model.calendar, name: destination.name, feedback: feedback,
                    weekStart: CoachReadDay.iso(strip.start, calendar: model.calendar), sharing: sharing,
                    addWorkout: (model.planEndISO.map { iso > $0 } ?? false) ? nil : addWorkoutContext,
                    actions: actionsContext
                )
            }
        }
        .onChange(of: model.revoked) { _, revoked in
            guard revoked, !destination.coachV2 else { return }
            Task {
                try? await Task.sleep(for: .seconds(2))
                dismiss()
            }
        }
    }

    /// C7.3 AC4: effort and notes reach the day detail only while Coach v2 is on.
    private var sharing: CoachDaySharing? {
        destination.coachV2 ? CoachDaySharing(athleteName: destination.name, notes: model.runNotes) : nil
    }

    /// C8.2: adding workouts needs Coach v2, a live link and an active plan (the RPC adds to that plan).
    private var addWorkoutContext: CoachAddWorkoutContext? {
        guard destination.coachV2, !model.revoked, !feedback.revoked, model.hasPlan, model.updatedAt != nil else { return nil }
        return CoachAddWorkoutContext(
            athleteID: destination.athleteID, athleteName: destination.name, calendar: model.calendar,
            takenDates: takenDates, needsLatestApp: destination.needsLatestApp, restRows: restRows,
            onFinish: { result in
                workoutToast = result == .queued
                    ? CoachWorkoutCopy.savedOffline(athlete: destination.name)
                    : CoachWorkoutCopy.added(athlete: destination.name)
                Task { await model.load() }
            }
        )
    }

    private var pendingWorkouts: [PendingCoachWorkout] {
        guard let coachID = CoachFeedbackSession.currentCoachID() else { return [] }
        return workoutOutbox.pending(coachID: coachID, athleteID: destination.athleteID)
    }

    /// Loaded days with a workout, plus queued ones: one workout per day (spec B.6).
    /// Rest rows are not "taken": adding there fills the rest row (C8.4).
    private var takenDates: Set<String> {
        let loaded = [model.current, model.previous].compactMap { $0 }.flatMap(\.days)
            .filter { !$0.workouts.isEmpty }.map(\.iso)
        let ahead = upcomingWithHeld.filter(WorkoutAdherence.counts).map(\.scheduledDate)
        let restWithoutRevision = upcomingWithHeld.filter { !WorkoutAdherence.counts($0) && $0.coachRevision == nil }
            .map(\.scheduledDate)
        return Set(loaded).union(ahead).union(restWithoutRevision).union(pendingWorkouts.map(\.dateISO))
    }

    /// C8.4: rest rows the coach can fill (they carry a revision).
    private var restRows: [String: CoachWorkoutSummary] {
        Dictionary(upcomingWithHeld.filter { !WorkoutAdherence.counts($0) && $0.coachRevision != nil && !changes.isHeld($0.id) }
            .map { ($0.scheduledDate, $0) }, uniquingKeysWith: { first, _ in first })
    }

    /// C8.4: Edit / Move / Delete. Needs the v2 read (revisions), a live link and a loaded week.
    private var actionsContext: CoachWorkoutActionsContext? {
        guard destination.coachV2, model.canEditWorkouts, !model.revoked, !feedback.revoked,
              model.updatedAt != nil, !destination.needsLatestApp,
              model.heldCount <= heldChanges.count else { return nil }
        return CoachWorkoutActionsContext(
            athleteName: destination.name, calendar: model.calendar, today: .now, isGroupPlan: isGroupPlan,
            upcoming: upcomingWithHeld,
            isHeld: { changes.isHeld($0) },
            hold: { change, text in changes.hold(change, toast: text) },
            reload: { workout in try await model.latest(workout.id, iso: workout.scheduledDate) },
            onEdited: { _ in
                workoutToast = CoachWorkoutCopy.saved
                Task { await model.load() }
            }
        )
    }

    /// After a held change was sent (or failed): say so and reload, so the weeks show the server's rows.
    /// The rows from today on as they will be once the held changes land, so a second move in the
    /// same 5 s window sees the first one's day as taken.
    private var upcomingWithHeld: [CoachWorkoutSummary] {
        heldChanges.reduce(model.upcoming) { $1.applied(to: $0) }
    }

    private var heldChanges: [CoachWorkoutChange] {
        changes.held(for: destination.athleteID).map(\.change)
    }

    private func handleChangeResult() {
        guard let outcome = changes.consume(destination.athleteID) else { return }
        switch outcome {
        case .undone:
            model.show(held: heldChanges)
            return
        case .saved:
            break
        case .partlySaved:
            workoutToast = CoachWorkoutCopy.partlySaved
        case .failed(.linkEnded):
            workoutToast = CoachWorkoutCopy.linkEnded(athlete: destination.name)
        case .failed(let failure):
            workoutToast = failure.message(athlete: destination.name) ?? CoachWorkoutCopy.couldNotSave
        }
        Task {
            await model.load()
            model.show(held: heldChanges)
        }
    }

    private func flushWorkouts() async {
        guard destination.coachV2, let coachID = CoachFeedbackSession.currentCoachID(),
              workoutOutbox.pending.contains(where: { $0.coachID == coachID && $0.status == .waiting }) else { return }
        await workoutOutbox.flush(using: workoutService, coachID: coachID)
    }

    @ViewBuilder
    private var addWorkoutSection: some View {
        if let context = addWorkoutContext {
            CoachAddWorkoutButton(context: context) {
                editorRequest = CoachWorkoutEditorRequest(date: context.firstFreeDay())
            }
        }
    }

    @ViewBuilder
    private var toast: some View {
        if let held = changes.held(for: destination.athleteID).last {
            // C8.4 AC4: stays while the change is held; Undo sends nothing.
            CoachUndoToast(text: held.toast) { changes.undo(held.id) }
                .padding(.bottom, 100)
                .padding(.horizontal, 18)
                .task(id: held.id) {
                    UIAccessibility.post(notification: .announcement, argument: CoachWorkoutCopy.toastWithUndo(held.toast))
                }
        } else if let flagID = flagStore.toastFlagID, flags.contains(where: { $0.id == flagID }) {
            CoachUndoToast(text: "Marked handled") { flagStore.undo(flagID) }
                .padding(.bottom, 100)
                .padding(.horizontal, 18)
        } else if let workoutToast {
            CoachUndoToast(text: workoutToast)
                .padding(.bottom, 100)
                .padding(.horizontal, 18)
                .task(id: workoutToast) {
                    UIAccessibility.post(notification: .announcement, argument: workoutToast)
                    try? await Task.sleep(for: .seconds(5))
                    if !Task.isCancelled { self.workoutToast = nil }
                }
        }
    }

    private func weekContaining(_ iso: String) -> CoachAthleteWeekDays? {
        (model.calendarWeeks + [model.previous].compactMap { $0 }).first { $0.days.contains { $0.iso == iso } }
    }

    private func dayFor(_ iso: String) -> CoachDay? { weekContaining(iso)?.days.first { $0.iso == iso } }

    /// C7.1 AC10: a row tap opens the athlete on the reason's day. Runs once, so Back returns to the week.
    private func focusRequestedDay() {
        guard !didFocus, let iso = destination.focusDayISO, destination.coachV2,
              !model.revoked, !model.failure, model.updatedAt != nil, dayFor(iso) != nil else { return }
        didFocus = true
        focusedDayISO = iso
    }

    private func loadFlags() async {
        guard destination.coachV2 else { return }
        if let coachID = CoachFeedbackSession.currentCoachID() { await flagStore.flush(coachID: coachID) }
        guard let fresh = try? await flagStore.load(athleteIDs: [destination.athleteID]) else { return }
        flags = fresh.filter { $0.athleteID == destination.athleteID }
    }

    /// Open flags, newest first. A flag marked handled on this phone stays as "Waiting to sync" until sent.
    private var openFlags: [CoachRunFlag] {
        flags.filter(\.isOpen).sorted { $0.createdAt > $1.createdAt }
    }

    @ViewBuilder
    private var flagBlocks: some View {
        if !model.revoked, !feedback.revoked {
            ForEach(openFlags) { flag in
                CoachFlagBlock(
                    flag: flag, athleteName: destination.name, calendar: model.calendar,
                    waiting: flagStore.isWaiting(flag.id),
                    markHandled: {
                        guard let coachID = CoachFeedbackSession.currentCoachID() else { return }
                        flagStore.knownNames[destination.athleteID] = destination.name
                        flagStore.markHandled(flag, coachID: coachID)
                    },
                    reply: { composer = .painReply(runID: flag.runDeleted ? nil : flag.runID, weekStart: currentWeekStart) }
                )
            }
        }
    }

    private var currentWeekStart: String {
        if let current = model.current { return CoachReadDay.iso(current.start, calendar: model.calendar) }
        let week = CoachAthleteWeek(now: .now)
        return CoachReadDay.iso(week.interval.start, calendar: week.calendar)
    }

    @ViewBuilder
    private var content: some View {
        flagBlocks
        // Queued and refused workouts show whatever the link or plan state, so a link-ended
        // or no-plan refusal always keeps its reason and its Discard.
        CoachPendingWorkoutsList(items: pendingWorkouts, athleteName: destination.name,
                                 calendar: model.calendar, onDiscard: { workoutOutbox.discard(id: $0) })
        if model.revoked {
            ContentCard {
                if destination.coachV2 {
                    // UX spec A.5, revoked mid-session (v2 copy).
                    VStack(alignment: .leading, spacing: 12) {
                        Text("\(destination.name) is no longer linked to you.")
                            .foregroundStyle(Color.textPrimary)
                        Button("Back to Today") { dismiss() }
                            .buttonStyle(NeonButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                } else {
                    Text("\(destination.name) is no longer in your group")
                        .foregroundStyle(Color.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } else {
            if model.failure {
                ContentCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(model.offline ? "You're offline." : "Couldn't load \(destination.name)'s week.")
                            .foregroundStyle(Color.textPrimary)
                        if let date = model.updatedAt {
                            Text("Updated \(date, format: .relative(presentation: .named))")
                                .foregroundStyle(Color.textSecondary)
                        }
                        Button("Retry") { Task { await model.load() } }
                            .buttonStyle(NeonButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            if model.updatedAt == nil && !model.failure {
                skeleton
            } else {
                if !model.hasPlan {
                    if showsPlanDraft {
                        planDraftEntry
                    } else {
                        ContentCard {
                            Text("No plan yet").foregroundStyle(Color.textPrimary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                }
                weeks
                if model.hasPlan, showsPlanDraft { planDraftEntry }
            }
        }
    }

    /// C8.6: AI drafts are a v2 coach tool for a live link with a loaded page.
    private var showsPlanDraft: Bool {
        destination.coachV2 && !model.revoked && !feedback.revoked && model.updatedAt != nil
    }

    private var planDraftEntry: some View {
        CoachPlanDraftEntry(
            athleteName: destination.name, hasPlan: model.hasPlan, needsLatestApp: destination.needsLatestApp,
            job: drafts.job(for: destination.athleteID),
            onDraft: { showsDraftSetup = true },
            onReview: {
                reviewingDraft = CoachPlanDraftReviewRequest(
                    versionID: $0, athleteName: destination.name, athleteID: destination.athleteID)
            }
        )
    }

    private func cloneLivePlan() async {
        guard !isCloningPlan else { return }
        isCloningPlan = true
        defer { isCloningPlan = false }
        do {
            if let open = try await draftService.openDraft(athleteID: destination.athleteID) {
                reviewingDraft = CoachPlanDraftReviewRequest(
                    versionID: open, athleteName: destination.name, athleteID: destination.athleteID)
                return
            }
            let cloned = try await draftService.cloneLivePlan(athleteID: destination.athleteID)
            reviewingDraft = CoachPlanDraftReviewRequest(
                versionID: cloned.versionID, athleteName: destination.name, athleteID: destination.athleteID)
        } catch {
            let message = String(describing: error)
            if message.contains("open_draft_exists") {
                editPlanMessage = CoachPlanDraftCopy.openDraftExists(athlete: destination.name)
            } else if message.contains("nothing_to_clone") {
                editPlanMessage = CoachPlanDraftCopy.noPlan(athlete: destination.name)
            } else if CoachPlanDraftCenter.isConnectionLoss(error) {
                editPlanMessage = CoachPlanDraftCopy.offlineEdit
            } else {
                editPlanMessage = CoachPlanDraftCopy.cloneFailed()
            }
        }
    }

    private static func liveDraftWorkouts(athleteID: UUID, calendar: Calendar) async -> [CoachPlanVersionWorkout] {
        let start = calendar.startOfDay(for: .now)
        guard let end = calendar.date(byAdding: .day, value: 120, to: start) else { return [] }
        let rows = (try? await CoachReadService().workouts(
            from: start, to: end, athleteIDs: [athleteID], calendar: calendar
        )) ?? []
        return rows.map {
            CoachPlanVersionWorkout(
                scheduledDate: $0.scheduledDate, type: $0.type, distance: $0.plannedDistance,
                duration: $0.plannedDurationMinutes, notes: $0.notes, trainingPhase: nil,
                coachChanged: false, source: $0.source, athleteChange: $0.athleteChange,
                completed: $0.completed
            )
        }
    }

    // Recorded runs stay visible without a plan: they show as extra runs.
    @ViewBuilder
    private var weeks: some View {
        if model.showsWeeks, let current = model.current {
            if !model.hasRuns {
                Text("No runs yet").font(.bodyMDScaled).foregroundStyle(Color.textSecondary)
            }
            if destination.coachV2, model.hasPlan {
                CoachAthleteCalendar(
                    weeks: model.calendarWeeks, calendar: model.calendar, today: .now,
                    planEndISO: model.planEndISO, athleteName: destination.name,
                    restRows: model.calendarRestRows, pending: pendingWorkouts,
                    isHeld: { changes.isHeld($0) }, actions: actionsContext, add: addWorkoutContext,
                    onOpen: { focusedDayISO = $0.iso },
                    onAdd: { editorRequest = CoachWorkoutEditorRequest(date: $0) },
                    onMessage: { workoutToast = $0 }
                )
            } else {
                Text("This week").font(.headingMDScaled).accessibilityAddTraits(.isHeader)
                CoachWeekStrip(week: current, calendar: model.calendar, name: destination.name, feedback: feedback,
                               sharing: sharing, addWorkout: addWorkoutContext, actions: actionsContext,
                               onAdd: { editorRequest = CoachWorkoutEditorRequest(date: $0) })
            }
            addWorkoutSection
            weekNote(current)
            if let previous = model.previous {
                DisclosureGroup(isExpanded: $showsPreviousWeek) {
                    VStack(alignment: .leading, spacing: 10) {
                        CoachWeekStrip(week: previous, calendar: model.calendar, name: destination.name, feedback: feedback,
                                       sharing: sharing)
                        weekNote(previous)
                    }
                    .padding(.top, 8)
                } label: {
                    Text("Last week").font(.headingMDScaled).foregroundStyle(Color.textPrimary)
                }
                .tint(Color.accentPrimary)
            }
        } else if let current = model.current {
            // No plan and no runs yet: the strip stays hidden, but a week note still works.
            weekNote(current)
        }
    }

    private func weekNote(_ week: CoachAthleteWeekDays) -> some View {
        let start = CoachReadDay.iso(week.start, calendar: model.calendar)
        return CoachFeedbackSection(store: feedback, target: .week(start), weekStart: start,
                                    buttonTitle: "Week note") { composer = $0 }
    }

    private var skeleton: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 6) {
                    ForEach(0..<7, id: \.self) { _ in
                        RoundedRectangle(cornerRadius: 8).frame(height: 56)
                    }
                }
                Capsule().frame(width: 160, height: 10)
                Capsule().frame(width: 110, height: 8)
            }
            .foregroundStyle(Color.textSecondary.opacity(0.2))
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading \(destination.name)'s week")
    }
}

/// Seven day cells in the coach's week order; a vertical day list at XXL Dynamic Type.
struct CoachWeekStrip: View {
    let week: CoachAthleteWeekDays
    let calendar: Calendar
    let name: String
    var feedback: CoachFeedbackStore?
    var sharing: CoachDaySharing?
    /// C8.2: lets an empty future day open the workout editor. Nil offers no Add.
    var addWorkout: CoachAddWorkoutContext?
    /// C8.4: Edit / Move / Delete in the day detail. Nil: read-only.
    var actions: CoachWorkoutActionsContext?
    /// P4.4: "+ Add" on an empty day opens the editor for that date. Nil: the day opens its detail.
    var onAdd: ((Date) -> Void)?
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if size >= .xxLarge {
            VStack(spacing: 8) {
                ForEach(week.days) { day in
                    link(day) { CoachDayRow(day: day, calendar: calendar, offersAdd: offersAdd(day)) }
                }
            }
        } else {
            // Spacing 4 keeps each cell at least 44 pt wide on a 375 pt phone.
            HStack(spacing: 4) {
                ForEach(week.days) { day in
                    link(day) { CoachDayCell(day: day, calendar: calendar, offersAdd: offersAdd(day)) }
                }
            }
        }
    }

    private func offersAdd(_ day: CoachDay) -> Bool {
        // An athlete on an old app opens the day detail, where Add explains the update.
        guard onAdd != nil, let addWorkout, !addWorkout.needsLatestApp else { return false }
        // A day with a run still opens its detail, so the run stays one tap away.
        let isEmpty = day.workouts.isEmpty && day.extraRuns.isEmpty && day.notCountedRuns.isEmpty
        return addWorkout.offersAdd(on: day.date, isEmpty: isEmpty)
    }

    @ViewBuilder
    private func link<Label: View>(_ day: CoachDay, @ViewBuilder label: () -> Label) -> some View {
        if offersAdd(day), let onAdd {
            Button { onAdd(day.date) } label: { label() }
                .buttonStyle(.plain)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel(CoachMetricFormat.spokenDay(day, calendar: calendar))
                .accessibilityHint("Adds a workout")
                .accessibilityAddTraits(.isButton)
        } else {
            detailLink(day, label: label)
        }
    }

    private func detailLink<Label: View>(_ day: CoachDay, @ViewBuilder label: () -> Label) -> some View {
        NavigationLink {
            CoachDayDetailView(day: day, calendar: calendar, name: name, feedback: feedback,
                               weekStart: CoachReadDay.iso(week.start, calendar: calendar), sharing: sharing,
                               addWorkout: addWorkout, actions: actions)
        } label: {
            label()
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(CoachMetricFormat.spokenDay(day, calendar: calendar))
        .accessibilityAddTraits(.isButton)
    }
}

private extension CoachDayMarker {
    var color: Color {
        switch self {
        case .done: Color.accentSuccess
        case .partial: Color.accentEnergy
        case .missed: Color.accentHeart
        case .extra: Color.accentRecovery
        case .planned, .rest: Color.textSecondary
        }
    }
}

/// P4.4: what a day cell says. The workout's name when there is one, "Add" on an empty day the coach
/// can fill, otherwise the marker ("Rest", "Extra"). The marker icon shows done, missed or planned.
enum CoachDayCellText {
    static func title(_ day: CoachDay, offersAdd: Bool) -> String {
        if let workout = day.workouts.first?.workout { return CoachMetricFormat.shortWorkoutName(workout.type) }
        if offersAdd { return "Add" }
        return day.marker == .rest ? "Rest" : day.marker.label
    }
}

private struct CoachDayCell: View {
    let day: CoachDay
    let calendar: Calendar
    var offersAdd = false

    var body: some View {
        let marker = day.marker
        let tint = offersAdd ? Color.accentPrimary : Color.chipText(for: marker.color)
        VStack(spacing: 4) {
            Text(day.date, format: Date.FormatStyle(calendar: calendar).weekday(.narrow))
                .font(.labelSMScaled)
                .foregroundStyle(Color.textSecondary)
            Image(systemName: offersAdd ? "plus" : marker.icon)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(tint)
            Text(CoachDayCellText.title(day, offersAdd: offersAdd))
                .font(.labelSMScaled)
                .foregroundStyle(day.workouts.isEmpty ? tint : Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if day.workouts.contains(where: { $0.workout.isCoachSet }) {
                // C8.4: the coach's own locked workout.
                Image(systemName: "lock.fill")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .frame(maxWidth: .infinity, minHeight: 64)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

private struct CoachDayRow: View {
    let day: CoachDay
    let calendar: Calendar
    var offersAdd = false

    var body: some View {
        let marker = day.marker
        let tint = offersAdd ? Color.accentPrimary : Color.chipText(for: marker.color)
        HStack(spacing: 12) {
            Image(systemName: offersAdd ? "plus" : marker.icon).foregroundStyle(tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(day.date, format: Date.FormatStyle(calendar: calendar).weekday(.wide).day().month(.wide))
                    .font(.bodyLGScaled)
                    .foregroundStyle(Color.textPrimary)
                if let workout = day.workouts.first?.workout {
                    Text(CoachMetricFormat.workoutTitle(workout.type)).font(.bodyMDScaled).foregroundStyle(Color.textPrimary)
                    Text(marker.label).font(.bodyMDScaled).foregroundStyle(Color.chipText(for: marker.color))
                } else {
                    Text(offersAdd ? "Add workout" : marker.label).font(.bodyMDScaled).foregroundStyle(tint)
                }
            }
            Spacer()
            if !offersAdd {
                Image(systemName: "chevron.forward").foregroundStyle(Color.textSecondary)
            }
        }
        .padding(12)
        .frame(minHeight: 44)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// C6 Day detail: Planned and Actual side by side.
struct CoachDayDetailView: View {
    let day: CoachDay
    let calendar: Calendar
    let name: String
    var feedback: CoachFeedbackStore?
    var weekStart = ""
    var sharing: CoachDaySharing?
    /// C8.2 AC1: an empty day from today on offers "Add workout".
    var addWorkout: CoachAddWorkoutContext?
    /// C8.4: Edit / Move / Delete on a workout the coach may change. Nil: read-only.
    var actions: CoachWorkoutActionsContext?
    @State private var composer: CoachFeedbackRequest?
    @State private var editorRequest: CoachWorkoutEditorRequest?
    @Environment(\.runSmartServices) private var services
    @State private var editing: CoachWorkoutSummary?
    @State private var moving: CoachWorkoutSummary?
    @State private var deleting: CoachWorkoutSummary?
    @State private var conflict: CoachMoveConflict?
    /// Set by a save. The day detail pops back only after the editor sheet has finished closing.
    @State private var popsAfterSave = false
    /// Several runs on one day each load a map; a revoked link is handled once.
    @State private var handledRevoke = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        ScrollView(showsIndicators: false) {
            if let addWorkout, addWorkout.offersAdd(on: day.date, isEmpty: day.workouts.isEmpty) {
                CoachAddWorkoutButton(context: addWorkout) {
                    editorRequest = CoachWorkoutEditorRequest(date: day.date)
                }
                .padding(.horizontal, 18)
                .padding(.top, 14)
            }
            CoachDayDetailContent(day: day, calendar: calendar, athleteName: name, feedback: feedback, weekStart: weekStart,
                                  sharing: sharing, actions: actions,
                                  onEdit: { editing = $0 }, onMove: { moving = $0 }, onDelete: { deleting = $0 },
                                  open: { composer = $0 },
                                  onRunRevoked: {
                                      // Back to the athlete screen, which shows "no longer in your group".
                                      guard !handledRevoke else { return }
                                      handledRevoke = true
                                      feedback?.markRevoked()
                                      dismiss()
                                  })
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 140)
        }
        .navigationTitle(Text(day.date, format: Date.FormatStyle(calendar: calendar).weekday(.wide).day().month(.abbreviated)))
        .navigationBarTitleDisplayMode(.inline)
        .sheet(item: $editorRequest, onDismiss: {
            guard popsAfterSave else { return }
            popsAfterSave = false
            // Back to the athlete, where the toast and the reloaded week show the change.
            dismiss()
        }) { request in
            if let addWorkout {
                AddSheetModal(model: .coach(services: services, context: addWorkout, date: request.date)) { recipient, result in
                    guard recipient == .athlete else { return }
                    addWorkout.onFinish(result)
                    popsAfterSave = true
                }
            }
        }
        .sheet(item: $editing, onDismiss: {
            guard popsAfterSave else { return }
            popsAfterSave = false
            dismiss()
        }) { workout in
            if let actions {
                CoachWorkoutEditorView(
                    model: CoachWorkoutEditorModel(
                        athleteID: workout.athleteID, athleteName: actions.athleteName,
                        edit: CoachWorkoutEditTarget(workout: workout, reload: { try await actions.reload(workout) }),
                        calendar: calendar
                    ),
                    onFinish: { result in
                        actions.onEdited(result)
                        popsAfterSave = true
                    }
                )
            }
        }
        .sheet(item: $moving, onDismiss: {
            guard popsAfterSave else { return }
            popsAfterSave = false
            dismiss()
        }) { workout in
            if let actions {
                CoachMoveWorkoutSheet(workout: workout, context: actions) { iso in pickMove(workout, iso: iso, actions: actions) }
            }
        }
        .coachMoveConflict($conflict, actions: actions) { change, toast in
            holdAndLeave(change, toast: toast)
        }
        .alert(deleteTitle, isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
               presenting: deleting) { workout in
            Button(CoachWorkoutCopy.delete, role: .destructive) {
                holdAndLeave(.delete(workout), toast: CoachWorkoutCopy.deletedToast)
            }
            Button(CoachWorkoutCopy.cancel, role: .cancel) {}
        } message: { _ in
            Text(verbatim: actions?.deleteMessage() ?? "")
        }
        .sheet(item: $composer) { request in
            if let feedback {
                CoachFeedbackComposer(request: request, store: feedback, onSaved: { feedback.upsert($0) }) {
                    feedback.markRevoked()
                    // Back to the athlete screen, which shows the "no longer in your group" state.
                    dismiss()
                }
            }
        }
    }
}

extension CoachDayDetailView {
    private var deleteTitle: String {
        guard let deleting, let actions else { return "" }
        return CoachWorkoutCopy.deleteTitle(weekday: actions.weekday(deleting.scheduledDate),
                                            type: actions.typeLabel(deleting).lowercased(), athlete: actions.athleteName)
    }

    /// The B5 sheet's pick. Nil closes the sheet (moved, or B6 opens); a string stays as its message.
    private func pickMove(_ workout: CoachWorkoutSummary, iso: String, actions: CoachWorkoutActionsContext) -> String? {
        actions.pickMove(workout, iso: iso, onHold: { holdAndLeave($0, toast: $1) }, onOccupied: { item in
            // The sheet closes first; the dialog opens on the day detail.
            Task { @MainActor in
                try? await Task.sleep(for: .milliseconds(400))
                conflict = item
            }
        })
    }

    /// Starts the 5 s window, then goes back to the athlete, where the "… · Undo" toast shows.
    private func holdAndLeave(_ change: CoachWorkoutChange, toast: String) {
        actions?.hold(change, toast)
        if moving != nil || editing != nil {
            popsAfterSave = true
        } else {
            dismiss()
        }
    }
}

struct CoachDayDetailContent: View {
    let day: CoachDay
    let calendar: Calendar
    /// C8.15: names the athlete in "Changed by {Athlete}".
    var athleteName = ""
    var feedback: CoachFeedbackStore?
    var weekStart = ""
    /// C7.3 AC4: shared effort and notes. Nil (Coach v2 off) shows neither.
    var sharing: CoachDaySharing?
    /// C8.4: the ⋯ menu on workouts the coach may change. Nil: none.
    var actions: CoachWorkoutActionsContext?
    var onEdit: (CoachWorkoutSummary) -> Void = { _ in }
    var onMove: (CoachWorkoutSummary) -> Void = { _ in }
    var onDelete: (CoachWorkoutSummary) -> Void = { _ in }
    var open: (CoachFeedbackRequest) -> Void = { _ in }
    /// Set by the day detail to show each run's map (Story 6.2). Nil draws no map.
    var onRunRevoked: (() -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            if day.workouts.isEmpty && day.extraRuns.isEmpty && day.notCountedRuns.isEmpty {
                ContentCard {
                    Text("Rest day").foregroundStyle(Color.textPrimary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            ForEach(day.workouts) { item in
                workoutCard(item)
                if let actions, actions.canChange(item.workout) {
                    // C8.4: the athlete's workout actions component, in coach mode.
                    WorkoutPlanActions.coach(athleteName: actions.athleteName,
                                             onEdit: { onEdit(item.workout) }, onMove: { onMove(item.workout) },
                                             onDelete: { onDelete(item.workout) })
                }
                if let run = item.run {
                    mapBlock(run)
                    feedbackSection(run)
                }
            }
            ForEach(day.extraRuns, id: \.id) { run in
                extraCard(run)
                mapBlock(run)
                feedbackSection(run)
            }
            ForEach(day.notCountedRuns, id: \.id) { run in
                notCountedCard(run)
                feedbackSection(run)
            }
        }
    }

    /// P4.4: a run under a minute. Shown so the coach sees it, never counted toward the plan.
    private func notCountedCard(_ run: CoachRunSummary) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text("Run").font(.headingMDScaled).foregroundStyle(Color.textPrimary)
                    Spacer()
                    Text("Not counted")
                        .font(.labelLGScaled.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                }
                Text("\(CoachMetricFormat.duration(seconds: run.durationSeconds)) · \(CoachMetricFormat.distance(run.distanceKm))")
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textPrimary)
                Text("Under 1 minute, so it doesn't count toward the plan.")
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachDay.notCounted")
                sharingLines(run)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func workoutCard(_ item: CoachDayWorkout) -> some View {
        let workout = item.workout
        let run = item.run
        let marker = CoachDayMarker(item.state)
        return ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Text(CoachMetricFormat.workoutTitle(workout.type)).font(.headingMDScaled)
                    Spacer()
                    Label(marker.label, systemImage: marker.icon)
                        .font(.labelLGScaled.weight(.semibold))
                        .foregroundStyle(Color.chipText(for: marker.color))
                }
                if workout.isCoachSet { CoachSetByYouTag() }
                if let changed = AthleteCoachWorkoutRules.coachTag(for: workout, athlete: athleteName, calendar: calendar) {
                    // C8.15 AC3: the athlete skipped or moved this workout.
                    Label(changed, systemImage: "arrow.triangle.swap")
                        .font(.labelLGScaled.weight(.semibold))
                        .foregroundStyle(Color.accentEnergyText)
                        .accessibilityIdentifier("coachWorkout.changedByAthlete")
                }
                if item.matchedByDate {
                    Text("Matched by date").font(.labelLGScaled.weight(.semibold)).foregroundStyle(Color.textSecondary)
                }
                let plannedDuration = workout.plannedDurationMinutes.flatMap { $0 > 0 ? CoachMetricFormat.duration(seconds: $0 * 60) : nil }
                let plannedDistance = workout.plannedDistance > 0 ? CoachMetricFormat.distance(workout.plannedDistance) : nil
                let plannedPace = workout.targetPace.flatMap { $0 > 0 ? CoachMetricFormat.pace(secondsPerKm: $0) : nil }
                if let run {
                    // P4.4: time first, then distance.
                    columnsHeader
                    metricRow("Date", planned: dayText(day.date), actual: dayText(run.completedAt))
                    metricRow(
                        "Duration", planned: plannedDuration,
                        actual: CoachMetricFormat.duration(seconds: run.durationSeconds),
                        difference: workout.plannedDurationMinutes.flatMap {
                            CoachMetricFormat.durationDifference(plannedMinutes: $0, actualSeconds: run.durationSeconds)
                        }
                    )
                    metricRow(
                        "Distance", planned: plannedDistance, actual: CoachMetricFormat.distance(run.distanceKm),
                        difference: CoachMetricFormat.distanceDifference(planned: workout.plannedDistance, actual: run.distanceKm)
                    )
                    metricRow("Pace", planned: plannedPace,
                              actual: CoachMetricFormat.paceSeconds(for: run).map(CoachMetricFormat.pace))
                    metricRow("Avg HR", planned: nil, actual: run.averageHeartRate.map(CoachMetricFormat.heartRate))
                    sharingLines(run)
                } else {
                    // P4.4: nothing run yet, so one Planned card: no Actual column, the state shown once above.
                    plannedRow("Duration", plannedDuration)
                    plannedRow("Distance", plannedDistance)
                    plannedRow("Pace", plannedPace)
                }
            }
        }
    }

    @ViewBuilder
    private func plannedRow(_ title: String, _ value: String?) -> some View {
        if let value {
            HStack(alignment: .firstTextBaseline) {
                Text(title).font(.bodyMDScaled).foregroundStyle(Color.textSecondary).frame(width: 76, alignment: .leading)
                Text(value).font(.bodyMDScaled).foregroundStyle(Color.textPrimary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("\(title), planned \(value).")
        }
    }

    @ViewBuilder
    private func mapBlock(_ run: CoachRunSummary) -> some View {
        if let onRunRevoked {
            CoachRunMapBlock(run: run, calendar: calendar, onRevoked: onRunRevoked)
        }
    }

    @ViewBuilder
    private func feedbackSection(_ run: CoachRunSummary) -> some View {
        if let feedback {
            CoachFeedbackSection(store: feedback, target: .run(Int64(run.id)), weekStart: weekStart,
                                 buttonTitle: "Write feedback", open: open)
        }
    }

    private func extraCard(_ run: CoachRunSummary) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                Label("Extra run", systemImage: CoachDayMarker.extra.icon)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                columnsHeader
                metricRow("Date", planned: nil, actual: dayText(run.completedAt))
                metricRow("Distance", planned: nil, actual: CoachMetricFormat.distance(run.distanceKm))
                metricRow("Duration", planned: nil, actual: CoachMetricFormat.duration(seconds: run.durationSeconds))
                metricRow("Pace", planned: nil, actual: CoachMetricFormat.paceSeconds(for: run).map(CoachMetricFormat.pace))
                metricRow("Avg HR", planned: nil, actual: run.averageHeartRate.map(CoachMetricFormat.heartRate))
                sharingLines(run)
            }
        }
    }

    /// C7.3 AC4: "Effort 7/10", then the note in quotes with the athlete's name under it.
    /// The note keeps its own direction (a Hebrew note in an English screen reads right to left).
    @ViewBuilder
    private func sharingLines(_ run: CoachRunSummary) -> some View {
        let lines = CoachRunSharingLines(run: run, sharing: sharing)
        if !lines.isEmpty {
            VStack(alignment: .leading, spacing: 8) {
                Divider().overlay(Color.textSecondary.opacity(0.2))
                if let effort = lines.effort {
                    Text(effort)
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityLabel(lines.spokenEffort ?? effort)
                }
                if let note = lines.note, let attribution = lines.attribution {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(note)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .naturalTextDirection(note)
                        Text(attribution)
                            .font(.labelLGScaled.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel(lines.spokenNote ?? note)
                }
            }
        }
    }

    private var columnsHeader: some View {
        HStack {
            Text("").frame(width: 76, alignment: .leading)
            Text("Planned").frame(maxWidth: .infinity, alignment: .leading)
            Text("Actual").frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.labelLGScaled.weight(.semibold))
        .foregroundStyle(Color.textSecondary)
        .accessibilityHidden(true)
    }

    private func metricRow(_ title: String, planned: String?, actual: String?, difference: String? = nil) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(title).font(.bodyMDScaled).foregroundStyle(Color.textSecondary).frame(width: 76, alignment: .leading)
            Text(planned ?? "—").font(.bodyMDScaled).foregroundStyle(Color.textPrimary)
                .frame(maxWidth: .infinity, alignment: .leading)
            VStack(alignment: .leading, spacing: 2) {
                Text(actual ?? "—").font(.bodyMDScaled).foregroundStyle(Color.textPrimary)
                if let difference {
                    Text(difference).font(.labelLGScaled.weight(.semibold)).foregroundStyle(Color.textSecondary)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(title). Planned \(planned ?? "none"). Actual \(actual ?? "none")\(difference.map { ", \($0)" } ?? "").")
    }

    private func dayText(_ date: Date) -> String {
        CoachMetricFormat.isolate(date.formatted(Date.FormatStyle(calendar: calendar).day().month(.abbreviated)))
    }
}

// MARK: C7.11 remove confirm

/// "Remove {Athlete}?" Lists the effects, with Cancel and Remove the same size and no timer,
/// like the athlete's A13 leave sheet. Cancel calls nothing.
struct RemoveAthleteSheet: View {
    let athleteName: String
    @ObservedObject var model: RemoveAthleteModel
    var onConfirm: () async -> Void

    @Environment(\.dismiss) private var dismiss
    @State private var pathMonitor: NWPathMonitor?

    var body: some View {
        ScrollView {
            RemoveAthleteSheetContent(athleteName: athleteName, model: model, onCancel: {
                model.cancel()
                dismiss()
            }, onConfirm: onConfirm)
            .padding(20)
        }
        .presentationDetents([.large])
        .interactiveDismissDisabled(model.isWorking)
        .onAppear(perform: startReachability)
        .onDisappear {
            pathMonitor?.cancel()
            pathMonitor = nil
        }
    }

    private func startReachability() {
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in model.isOnline = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "remove-athlete-path"))
        pathMonitor = monitor
    }
}

/// The sheet's content, split out so the screenshot test renders it without a sheet.
struct RemoveAthleteSheetContent: View {
    let athleteName: String
    @ObservedObject var model: RemoveAthleteModel
    var onCancel: () -> Void
    var onConfirm: () async -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(verbatim: CoachRemovalCopy.title(athlete: athleteName))
                .font(.headingLGScaled)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            Text(verbatim: CoachRemovalCopy.sheet(athlete: athleteName))
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)

            if let message = model.isOnline ? model.errorMessage : CoachRemovalCopy.offline {
                Text(verbatim: message)
                    .font(.bodyMDScaled.weight(.semibold))
                    .foregroundStyle(Color.accentEnergyText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            HStack(spacing: 12) {
                // Same size on purpose: the labels fill each half, so neither action looks preferred.
                Button(action: onCancel) {
                    Text(CoachRemovalCopy.cancel)
                        .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(.bordered)
                .tint(Color.accentPrimary)
                .disabled(model.isWorking)

                Button {
                    Task { await onConfirm() }
                } label: {
                    Group {
                        if model.isWorking {
                            ProgressView()
                        } else {
                            Text(verbatim: CoachRemovalCopy.menuItem(athlete: athleteName))
                                .lineLimit(2)
                                .multilineTextAlignment(.center)
                        }
                    }
                    .frame(maxWidth: .infinity, minHeight: 36)
                }
                .buttonStyle(NeonButtonStyle(isDestructive: true))
                .disabled(!model.isOnline || model.isWorking)
            }
            .frame(maxWidth: .infinity)
        }
    }
}
