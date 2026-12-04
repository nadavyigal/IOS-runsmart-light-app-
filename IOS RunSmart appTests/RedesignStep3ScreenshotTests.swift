import Supabase
import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// Redesign step 3: renders every restyled coach screen at the default text size and at AX5, and
/// writes PNGs. It does nothing unless `TEST_RUNNER_STEP3_SHOTS=<folder>` is set, so normal test
/// runs skip it:
///
///     TEST_RUNNER_STEP3_SHOTS=/tmp/step3 xcodebuild test ... -only-testing:"IOS RunSmart appTests/RedesignStep3ScreenshotTests"
@MainActor
final class RedesignStep3ScreenshotTests: XCTestCase {
    private let calendar = Calendar.current
    private let athleteID = UUID()

    private func folder() throws -> URL {
        // xcodebuild passes TEST_RUNNER_STEP3_SHOTS to the test process as STEP3_SHOTS.
        guard let path = ProcessInfo.processInfo.environment["STEP3_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_STEP3_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let sizes: [(DynamicTypeSize, String)] = [(.large, "default"), (.accessibility5, "ax5")]

    /// The host layer draws at the screen scale (3x); past 8,192 px it draws blank. Taller pages
    /// render as slices: `-part1`, `-part2`, and so on.
    private static let sliceHeight: CGFloat = 2600

    private func render<Content: View>(
        _ view: Content, name: String, size: DynamicTypeSize, height: CGFloat,
        background: Color = .surfaceBase, wait: TimeInterval = 0.5, to folder: URL
    ) throws {
        let slices = Int((height / Self.sliceHeight).rounded(.up))
        for index in 0..<slices {
            let top = CGFloat(index) * Self.sliceHeight
            let viewport = min(Self.sliceHeight, height - top)
            let file = slices == 1 ? name : "\(name)-part\(index + 1)"
            try renderSlice(view, file: file, size: size, height: height, top: top, viewport: viewport,
                            background: background, wait: wait, to: folder)
        }
    }

    private func renderSlice<Content: View>(
        _ view: Content, file: String, size: DynamicTypeSize, height: CGFloat, top: CGFloat, viewport: CGFloat,
        background: Color, wait: TimeInterval, to folder: URL
    ) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .top)
            .background(background)
            .offset(y: -top)
            .frame(width: 390, height: viewport, alignment: .top)
            .clipped()
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .environmentObject(AppRouter())
            .environmentObject(CoachLinkStore())
            .preferredColorScheme(.light)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(background)
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: viewport)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(wait))

        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(file).png"))
        window.isHidden = true
    }

    // MARK: Fixtures

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: .now))!
    }

    private func coachRow(_ offset: Int, type: String, distance: Double, pace: Int? = nil, notes: String? = nil,
                          source: String, completed: Bool = false) -> CoachWorkoutSummary {
        CoachWorkoutSummary(id: UUID(), athleteID: athleteID, planID: UUID(),
                            scheduledDate: CoachReadDay.iso(day(offset), calendar: calendar), type: type,
                            plannedDistance: distance, targetPace: pace, completed: completed, notes: notes,
                            source: source, locked: source == "coach", coachRevision: 1)
    }

    private func run(_ id: Int, offset: Int, workout: UUID?, km: Double, seconds: Int) throws -> CoachRunSummary {
        let iso = CoachReadDay.iso(day(offset), calendar: calendar)
        return try JSONDecoder().decode(CoachRunSummary.self, from: Data("""
        {"id":\(id),"athlete_id":"\(athleteID)","workout_id":\(workout.map { "\"\($0)\"" } ?? "null"),
        "completed_at":"\(iso)T07:00:00Z","distance_km":\(km),"duration_seconds":\(seconds),
        "average_heart_rate":148}
        """.utf8))
    }

    private func actions() -> CoachWorkoutActionsContext {
        CoachWorkoutActionsContext(athleteName: "Yoni", calendar: calendar, today: .now, isGroupPlan: false,
                                   upcoming: [], isHeld: { _ in false }, hold: { _, _ in },
                                   reload: { _ in nil }, onEdited: { _ in })
    }

    private func athleteWorkout(_ offset: Int, change: String? = nil) -> WorkoutSummary {
        var row = WorkoutSummary(id: UUID(), scheduledDate: day(offset), planID: UUID(), weekday: "TUE", date: "1",
                                 kind: .tempo, title: "Tempo run", distance: "8.2 km",
                                 detail: "Hold back on the first 2 km. We want even splits, not a fast start.",
                                 isToday: offset == 0, isComplete: false)
        row.coachLocked = true
        row.coachCreated = true
        row.coachRevision = 1
        row.athleteChange = change
        return row
    }

    // MARK: Coach tab

    // 1. Coach Today: triage list with pain flags and news (CoachToday board).
    func test01CoachToday() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            let model = CoachAthleteListModel.previewModel(.previewFixture(athletes: 6, withNews: true, withFlags: true))
            try render(
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        CoachDisplayNameCard(onAdd: {})
                        CoachTodayView(model: model, onShareInvite: {}, open: { _ in }, retry: {})
                    }
                    .padding(.horizontal, 18).padding(.vertical, 14)
                },
                name: "coach-01-today-\(tag)", size: size, height: size == .large ? 2000 : 4200, to: out
            )
        }
    }

    // 2. Plan Mode picker, shown on the Coach tab before the first invite.
    func test02PlanModePicker() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                PlanModePickerView(selection: .constant(.individual), locked: false, notice: nil,
                                   errorMessage: nil, isSaving: false, onContinue: {})
                    .padding(18),
                name: "coach-02-plan-mode-\(tag)", size: size, height: size == .large ? 700 : 1800, to: out
            )
        }
    }

    // MARK: Athlete detail and day detail

    // 3. Athlete page (Main board): week strip, add workout, pending rows.
    func test03AthleteDetail() throws {
        let out = try folder()
        let done = coachRow(-1, type: "easy", distance: 6, source: "ai", completed: true)
        var service = MockCoachReadService()
        service.athletes = [CoachAthleteSummary(athleteID: athleteID, displayName: "Yoni", linkedAt: day(-30),
                                                hasActivePlan: true)]
        service.workoutResults = [
            coachRow(-2, type: "intervals", distance: 9, source: "ai"),
            done,
            coachRow(0, type: "tempo", distance: 8, pace: 300, source: "coach"),
            coachRow(2, type: "long", distance: 16, source: "ai"),
        ]
        service.runResults = [try run(1, offset: -1, workout: done.id, km: 6.1, seconds: 2050)]
        for (size, tag) in Self.sizes {
            let destination = CoachAthleteDestination(athleteID: athleteID, name: "Yoni", focusDayISO: nil, coachV2: true)
            try render(
                NavigationStack {
                    CoachAthleteDetailView(destination: destination, service: service,
                                           feedbackService: MockCoachFeedbackService())
                },
                name: "coach-03-athlete-detail-\(tag)", size: size, height: size == .large ? 1800 : 4200,
                wait: 2, to: out
            )
        }
    }

    // 4. Day detail (CoachDay board) with a coach-set workout and the C8.4 actions.
    func test04DayDetail() throws {
        let out = try folder()
        let mine = coachRow(2, type: "intervals", distance: 9, notes: "Intervals · 9 km\n\nStay relaxed", source: "coach")
        let coachDay = CoachDay(date: day(2), iso: mine.scheduledDate,
                                workouts: [CoachDayWorkout(workout: mine, state: .planned, run: nil, matchedByDate: false)],
                                extraRuns: [])
        for (size, tag) in Self.sizes {
            try render(
                ScrollView { CoachDayDetailContent(day: coachDay, calendar: calendar, actions: actions()).padding(18) },
                name: "coach-04-day-detail-\(tag)", size: size, height: size == .large ? 1100 : 2600, to: out
            )
        }
    }

    // MARK: Editor, day picker, confirm

    // 5. C8.2 editor, new workout (Editor board, direct "Save").
    func test05EditorNew() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            let model = CoachWorkoutEditorModel(
                athleteID: athleteID, athleteName: "Yoni", date: day(1), calendar: calendar,
                service: MockCoachWorkoutService(),
                outbox: CoachWorkoutOutbox(defaults: UserDefaults(suiteName: "step3-\(UUID())")!), coachID: { UUID() }
            )
            try render(CoachWorkoutEditorView(model: model, onFinish: { _ in }),
                       name: "coach-05-editor-new-\(tag)", size: size, height: size == .large ? 1100 : 2600, to: out)
        }
    }

    // 6. C8.4 editor with a conflict banner.
    func test06EditorConflict() async throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            let service = MockCoachWorkoutService()
            service.writeFailures = [PostgrestError(code: "40001", message: "edit_conflict")]
            let mine = coachRow(3, type: "intervals", distance: 9, notes: "Stay relaxed", source: "coach")
            let model = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni",
                                                edit: CoachWorkoutEditTarget(workout: mine, reload: { nil }),
                                                calendar: calendar, service: service, coachID: { UUID() })
            model.draft.distanceText = "10"
            _ = await model.save()
            try render(CoachWorkoutEditorView(model: model, onFinish: { _ in }),
                       name: "coach-06-editor-conflict-\(tag)", size: size, height: size == .large ? 1100 : 2600, to: out)
        }
    }

    // 7. B5 day picker ("Move to…").
    func test07MoveSheet() throws {
        let out = try folder()
        let mine = coachRow(3, type: "intervals", distance: 9, source: "coach")
        for (size, tag) in Self.sizes {
            try render(CoachMoveWorkoutSheet(workout: mine, context: actions()) { _ in nil },
                       name: "coach-07-move-sheet-\(tag)", size: size, height: size == .large ? 900 : 1600, to: out)
        }
    }

    // 8. Toasts, "Waiting to sync" row, lock tags (coach side).
    func test08ToastsAndTags() throws {
        let out = try folder()
        var updated = athleteWorkout(1)
        updated.coachCreated = false
        updated.coachEdited = true
        updated.coachUpdatedAt = .now
        let tomorrow = CoachReadDay.iso(day(1), calendar: calendar)
        let waiting = PendingCoachWorkout(
            id: UUID(), coachID: UUID(), athleteID: athleteID,
            params: CoachCreateWorkoutParams(p_athlete: athleteID, p_id: UUID(), p_date: tomorrow, p_type: "tempo",
                                             p_distance: 8, p_duration: nil, p_pace: 280, p_notes: "",
                                             p_workout_structure: nil, p_intensity: nil),
            title: "Tempo run", summary: "Tempo run · 8 km", createdAt: .now
        )
        var ended = PendingCoachWorkout(id: UUID(), coachID: waiting.coachID, athleteID: athleteID,
                                        params: waiting.params, title: "Easy run", summary: "Easy run · 5 km",
                                        createdAt: .now)
        ended.status = .linkEnded
        let pending = [waiting, ended]
        for (size, tag) in Self.sizes {
            try render(
                VStack(alignment: .leading, spacing: 16) {
                    CoachUndoToast(text: CoachWorkoutCopy.movedTo(weekday: "Wednesday")) {}
                    CoachUndoToast(text: CoachWorkoutCopy.deletedToast) {}
                    CoachUndoToast(text: CoachWorkoutCopy.partlySaved)
                    CoachPendingWorkoutsList(items: pending, athleteName: "Yoni", calendar: calendar, onDiscard: { _ in })
                    CoachLockTag(coachName: "Dana", workout: updated)
                    CoachSetByYouTag()
                }
                .padding(18),
                name: "coach-08-toasts-sync-tags-\(tag)", size: size, height: size == .large ? 700 : 2400, to: out
            )
        }
    }

    // 9. Editor link-ended banner.
    func test09LinkEnded() async throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            let service = MockCoachWorkoutService()
            service.writeFailures = [PostgrestError(code: "P0001", message: "link_inactive")]
            let model = CoachWorkoutEditorModel(
                athleteID: athleteID, athleteName: "Yoni", date: day(1), calendar: calendar, service: service,
                outbox: CoachWorkoutOutbox(defaults: UserDefaults(suiteName: "step3-\(UUID())")!), coachID: { UUID() }
            )
            model.draft.distanceText = "5"
            _ = await model.save()
            try render(CoachWorkoutEditorView(model: model, onFinish: { _ in }),
                       name: "coach-09-editor-link-ended-\(tag)", size: size, height: size == .large ? 1100 : 2600, to: out)
        }
    }

    // MARK: C8.15 athlete side

    // 10. Athlete actions on a coach-set workout, the confirm card, the day picker and the toast.
    func test10AthleteConfirm() throws {
        let out = try folder()
        let row = athleteWorkout(0)
        let changes = AthleteCoachWorkoutChanges(service: MockAthleteCoachWorkoutService(), window: .seconds(60),
                                                 defaults: UserDefaults(suiteName: "step3-c815-\(UUID())")!)
        for (size, tag) in Self.sizes {
            try render(
                VStack(alignment: .leading, spacing: 14) {
                    CoachLockTag(coachName: "Dana", workout: row)
                    AthleteCoachWorkoutChangeSection(workout: row, coachName: "Dana", ownerID: UUID(), changes: changes)
                    AthleteCoachUndoToast(text: AthleteCoachWorkoutCopy.movedToast(
                        weekday: AthleteCoachWorkoutRules.weekday(day(3), short: true), coach: "Dana")) {}
                }
                .padding(20),
                name: "athlete-c815-actions-\(tag)", size: size, height: size == .large ? 600 : 2200, to: out
            )
            try render(
                ZStack(alignment: .bottom) {
                    Color.textPrimary.opacity(0.35)
                    AthleteCoachChangeConfirmCard(request: .move(day(3)), workout: row, coachName: "Dana",
                                                  onConfirm: {}, onKeep: {})
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                .ignoresSafeArea(),
                name: "athlete-c815-confirm-\(tag)", size: size, height: size == .large ? 844 : 1600, to: out
            )
            try render(
                AthleteCoachMoveDayPicker(workout: row, planned: [row, athleteWorkout(1), athleteWorkout(3)],
                                          onPick: { _ in }, onCancel: {}),
                name: "athlete-c815-day-picker-\(tag)", size: size, height: size == .large ? 700 : 1600, to: out
            )
        }
    }

    // 11. Locked workout notice and the plan-locked block.
    func test11LockViews() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                VStack(spacing: 18) {
                    CoachLockedWorkoutNotice(workout: athleteWorkout(0), coachName: "Dana")
                    CoachPlanLockedBlock(coachName: "Dana", onReply: {}, onDismiss: {})
                }
                .padding(18),
                name: "athlete-lock-views-\(tag)", size: size, height: size == .large ? 800 : 2600, to: out
            )
        }
    }

    // 12. Remove athlete sheet (AuRemoveCoach).
    func test12RemoveSheet() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                RemoveAthleteSheetContent(athleteName: "Bea Levi", model: RemoveAthleteModel(), onCancel: {}, onConfirm: {}),
                name: "coach-12-remove-athlete-\(tag)", size: size, height: size == .large ? 760 : 2000, to: out
            )
        }
    }

    // 13. Athlete workout detail with a coach-set workout (WorkoutCoach board).
    func test13WorkoutDetailCoachSet() throws {
        let out = try folder()
        var row = athleteWorkout(0)
        row.durationMinutes = 45
        row.targetPaceSecondsPerKm = 300
        for (size, tag) in Self.sizes {
            try render(
                NavigationStack { SecondaryFlowView(destination: .workoutDetail(row)) }
                    .environmentObject(SupabaseSession())
                    .environmentObject(CoachV2Gate(
                        cache: CoachV2FlagCache(defaults: UserDefaults(suiteName: "step3-gate-\(UUID())")!))),
                name: "athlete-workout-detail-coach-set-\(tag)", size: size, height: size == .large ? 1500 : 5000,
                wait: 1, to: out
            )
        }
    }
}
