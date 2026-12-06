import Supabase
import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.4: renders the edit editor, the B11 banner, the day detail menu and lock tag, the move
/// sheet, the undo toast and the athlete's tags. Opt-in, like the C8.2 shots:
///
///     TEST_RUNNER_COACH_WORKOUT_SHOTS=/tmp/coach-workout xcodebuild test ... -only-testing:"IOS RunSmart appTests/CoachWorkoutEditScreenshotTests"
@MainActor
final class CoachWorkoutEditScreenshotTests: XCTestCase {
    private let athleteID = UUID()
    private let calendar = Calendar.current

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["COACH_WORKOUT_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_WORKOUT_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<V: View>(_ view: V, name: String, height: CGFloat = 1100, to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .topLeading)
            .background(Color.surfaceBase)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .preferredColorScheme(.dark)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(Color.surfaceBase)
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: height)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.6))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
    }

    private func row(_ offset: Int, type: String, distance: Double, pace: Int? = nil, notes: String? = nil,
                     source: String) -> CoachWorkoutSummary {
        let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: .now))!
        return CoachWorkoutSummary(id: UUID(), athleteID: athleteID, planID: UUID(),
                                   scheduledDate: CoachReadDay.iso(date, calendar: calendar), type: type,
                                   plannedDistance: distance, targetPace: pace, notes: notes, source: source,
                                   locked: source == "coach", coachRevision: 1)
    }

    private func context() -> CoachWorkoutActionsContext {
        CoachWorkoutActionsContext(athleteName: "Yoni", calendar: calendar, today: .now, isGroupPlan: true,
                                   upcoming: [], isHeld: { _ in false }, hold: { _, _ in },
                                   reload: { _ in nil }, onEdited: { _ in })
    }

    func testWriteScreenshots() async throws {
        executionTimeAllowance = 120
        let out = try folder()
        let ai = row(2, type: "tempo", distance: 8, pace: 300, notes: "Settle into a steady rhythm.", source: "ai")
        let editAI = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni",
                                             edit: CoachWorkoutEditTarget(workout: ai, reload: { nil }),
                                             calendar: calendar, service: MockCoachWorkoutService(), coachID: { UUID() })
        try render(CoachWorkoutEditorView(model: editAI, onFinish: { _ in }), name: "c84-1-edit-ai", to: out)

        let service = MockCoachWorkoutService()
        service.writeFailures = [PostgrestError(code: "40001", message: "edit_conflict")]
        let mine = row(3, type: "intervals", distance: 9, notes: "Intervals · 9 km\n\nStay relaxed", source: "coach")
        let conflict = CoachWorkoutEditorModel(athleteID: athleteID, athleteName: "Yoni",
                                               edit: CoachWorkoutEditTarget(workout: mine, reload: { nil }),
                                               calendar: calendar, service: service, coachID: { UUID() })
        conflict.draft.distanceText = "10"
        _ = await conflict.save()
        try render(CoachWorkoutEditorView(model: conflict, onFinish: { _ in }), name: "c84-2-conflict", to: out)

        let day = CoachDay(date: calendar.date(byAdding: .day, value: 3, to: calendar.startOfDay(for: .now))!,
                           iso: mine.scheduledDate,
                           workouts: [CoachDayWorkout(workout: mine, state: .planned, run: nil, matchedByDate: false)],
                           extraRuns: [])
        try render(
            CoachDayDetailContent(day: day, calendar: calendar, actions: context()).padding(18),
            name: "c84-3-day-detail-menu", height: 600, to: out
        )

        try render(CoachMoveWorkoutSheet(workout: mine, context: context()) { _ in nil },
                   name: "c84-4-move-sheet", height: 900, to: out)

        var updated = WorkoutSummary(id: UUID(), scheduledDate: .now, planID: UUID(), weekday: "THU", date: "3",
                                     kind: .easy, title: "Easy 5 km", distance: "5.0 km", detail: "", isToday: true,
                                     isComplete: false)
        updated.coachLocked = true
        updated.coachEdited = true
        updated.coachUpdatedAt = .now
        var rest = updated
        rest.coachEdited = false
        rest.coachRest = true
        rest.coachUpdatedAt = nil
        try render(
            VStack(alignment: .leading, spacing: 16) {
                CoachUndoToast(text: CoachWorkoutCopy.movedTo(weekday: "Wednesday")) {}
                CoachUndoToast(text: CoachWorkoutCopy.deletedToast) {}
                CoachUndoToast(text: CoachWorkoutCopy.partlySaved)
                CoachLockTag(coachName: "Dana", workout: updated)
                CoachLockTag(coachName: "Dana", workout: rest)
                CoachSetByYouTag()
            }
            .padding(18),
            name: "c84-5-toasts-and-tags", height: 420, to: out
        )
    }
}
