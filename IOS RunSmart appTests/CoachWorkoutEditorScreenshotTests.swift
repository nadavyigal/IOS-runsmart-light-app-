import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.2: renders the B2 editor and the Add / pending rows on a simulator and writes PNGs. It does
/// nothing unless `TEST_RUNNER_COACH_WORKOUT_SHOTS=<folder>` is set, so normal test runs skip it:
///
///     TEST_RUNNER_COACH_WORKOUT_SHOTS=/tmp/coach-workout xcodebuild test ... -only-testing:"IOS RunSmart appTests/CoachWorkoutEditorScreenshotTests"
@MainActor
final class CoachWorkoutEditorScreenshotTests: XCTestCase {
    private let athleteID = UUID()
    private let coachID = UUID()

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

    private func editor(date offset: Int, taken: Set<String> = [], change: (CoachWorkoutEditorModel) -> Void = { _ in })
        -> CoachWorkoutEditorView {
        let calendar = Calendar.current
        let date = calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: .now))!
        let model = CoachWorkoutEditorModel(
            athleteID: athleteID, athleteName: "Yoni", date: date, calendar: calendar, takenDates: taken,
            service: MockCoachWorkoutService(),
            outbox: CoachWorkoutOutbox(defaults: UserDefaults(suiteName: "shots.\(UUID().uuidString)")!),
            coachID: { [coachID] in coachID }
        )
        change(model)
        return CoachWorkoutEditorView(model: model, onFinish: { _ in })
    }

    func testWriteScreenshots() throws {
        executionTimeAllowance = 120
        let out = try folder()
        try render(editor(date: 1), name: "1-new-default", to: out)
        try render(editor(date: 0) { model in
            model.draft.kind = .tempo
            model.draft.distanceText = "0.3"
            model.draft.usesPace = true
            model.draft.paceFrom = 300
            model.draft.paceTo = 270
            model.draft.note = String(repeating: "Stay relaxed on the first two. ", count: 16)
        }, name: "2-invalid-today", height: 1500, to: out)
        try render(editor(date: 2) { model in
            model.draft.kind = .rest
            model.draft.note = "Sleep in, walk if you like."
        }, name: "3-rest", to: out)

        let calendar = Calendar.current
        let tomorrow = CoachReadDay.iso(calendar.date(byAdding: .day, value: 1, to: .now)!, calendar: calendar)
        let draft = CoachWorkoutDraft(date: .now)
        var ended = PendingCoachWorkout(
            id: UUID(), coachID: coachID, athleteID: athleteID,
            params: draft.params(athleteID: athleteID, workoutID: UUID(), calendar: calendar),
            title: "Easy run", summary: "Easy run · 5 km", createdAt: .now
        )
        ended.status = .linkEnded
        let waiting = PendingCoachWorkout(
            id: UUID(), coachID: coachID, athleteID: athleteID,
            params: CoachCreateWorkoutParams(p_athlete: athleteID, p_id: UUID(), p_date: tomorrow, p_type: "tempo",
                                             p_distance: 8, p_duration: nil, p_pace: 280, p_notes: "",
                                             p_workout_structure: nil, p_intensity: nil),
            title: "Tempo run", summary: "Tempo run · 8 km · 4:30–4:50 /km", createdAt: .now
        )
        let context = CoachAddWorkoutContext(athleteID: athleteID, athleteName: "Yoni", calendar: calendar,
                                             takenDates: [], needsLatestApp: false, onFinish: { _ in })
        let oldApp = CoachAddWorkoutContext(athleteID: athleteID, athleteName: "Yoni", calendar: calendar,
                                            takenDates: [], needsLatestApp: true, onFinish: { _ in })
        try render(
            VStack(alignment: .leading, spacing: 14) {
                CoachPendingWorkoutsList(items: [waiting, ended], athleteName: "Yoni", calendar: calendar, onDiscard: { _ in })
                CoachAddWorkoutButton(context: context) {}
                CoachAddWorkoutButton(context: oldApp) {}
                CoachLockTag(coachName: "Dana", fromCoach: true)
                CoachLockTag(coachName: "Dana")
            }
            .padding(18),
            name: "4-detail-rows", height: 600, to: out
        )
    }
}
