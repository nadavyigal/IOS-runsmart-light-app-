import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.3: renders B3 (step builder) and B4 (step editor) at default size and AX5. Opt-in, like the
/// C8.2 shots:
///
///     TEST_RUNNER_COACH_WORKOUT_SHOTS=/tmp/c8.3 xcodebuild test ... -only-testing:"IOS RunSmart appTests/CoachWorkoutStepsScreenshotTests"
@MainActor
final class CoachWorkoutStepsScreenshotTests: XCTestCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["COACH_WORKOUT_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_WORKOUT_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<V: View>(_ view: V, name: String, height: CGFloat, size: DynamicTypeSize = .large,
                                 to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .topLeading)
            .background(Color.surfaceBase)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .environment(\.dynamicTypeSize, size)
            .preferredColorScheme(.light)  // the app is light-only (RunSmartLiteAppShell)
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

    private func model(_ change: (CoachWorkoutEditorModel) -> Void) -> CoachWorkoutEditorModel {
        let calendar = Calendar.current
        let model = CoachWorkoutEditorModel(
            athleteID: UUID(), athleteName: "Yoni",
            date: calendar.date(byAdding: .day, value: 2, to: calendar.startOfDay(for: .now))!,
            calendar: calendar, service: MockCoachWorkoutService(),
            outbox: CoachWorkoutOutbox(defaults: UserDefaults(suiteName: "shots.\(UUID().uuidString)")!),
            coachID: { UUID() }, stepsEnabled: true)
        change(model)
        return model
    }

    func testWriteScreenshots() throws {
        executionTimeAllowance = 180
        let out = try folder()
        let starter = model { $0.draft.kind = .intervals; $0.kindChanged() }
        try render(CoachWorkoutStepsSection(model: starter).padding(), name: "1-starter-default", height: 900, to: out)
        try render(CoachWorkoutStepsSection(model: starter).padding(), name: "1-starter-ax5", height: 2600,
                   size: .accessibility5, to: out)

        let paced = model { model in
            model.draft.kind = .intervals
            model.draft.steps = CoachWorkoutSteps(items: [
                .step(CoachStep(kind: .warmup, amount: .time(seconds: 900), effort: .easy)),
                .repeated(CoachRepeat(count: 6, steps: [
                    CoachStep(kind: .run, amount: .distance(meters: 800), paceFrom: 230, paceTo: 240),
                    CoachStep(kind: .recover, amount: .time(seconds: 90), recoverKind: .jog),
                ])),
                .step(CoachStep(kind: .cooldown, amount: .time(seconds: 600), effort: .easy)),
            ])
        }
        try render(CoachWorkoutStepsSection(model: paced).padding(), name: "2-paced-default", height: 900, to: out)

        let invalid = model { model in
            model.draft.kind = .intervals
            model.kindChanged()
            model.updateSteps { $0.setRepeatCount(item: 1, count: 1) }
            model.deleteStep(at: CoachStepPath(item: 2, inner: nil))
        }
        try render(CoachWorkoutStepsSection(model: invalid).padding(), name: "3-invalid-undo-default", height: 900, to: out)

        let runWalk = model { $0.draft.kind = .easy; $0.addSteps(.runWalk) }
        try render(CoachWorkoutEditorView(model: runWalk, onFinish: { _ in }), name: "4-run-walk-in-editor", height: 1500, to: out)

        try render(CoachStepEditorSheet(step: CoachStep(kind: .run, amount: .distance(meters: 800), paceFrom: 230, paceTo: 240),
                                        inRepeat: true, onFinish: { _ in }),
                   name: "5-step-editor-default", height: 1100, to: out)
        try render(CoachStepEditorSheet(step: CoachStep(kind: .recover, amount: .time(seconds: 90), recoverKind: .jog),
                                        inRepeat: true, onFinish: { _ in }),
                   name: "5-step-editor-ax5", height: 2200, size: .accessibility5, to: out)
    }
}
