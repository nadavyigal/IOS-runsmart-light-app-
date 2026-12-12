import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.10: renders B8 (templates list: empty, list, no results, offline, AX5) and the template editor
/// with its footer. Opt-in, like the C8.3 shots:
///
///     TEST_RUNNER_COACH_WORKOUT_SHOTS=/tmp/c8.10 xcodebuild test ... -only-testing:"IOS RunSmart appTests/CoachTemplatesScreenshotTests"
@MainActor
final class CoachTemplatesScreenshotTests: XCTestCase {
    private let coach = UUID()

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["COACH_WORKOUT_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_WORKOUT_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<V: View>(_ view: V, name: String, height: CGFloat = 844, size: DynamicTypeSize = .large,
                                 to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .topLeading)
            .background(Color.surfaceBase)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .environment(\.dynamicTypeSize, size)
            .preferredColorScheme(.light)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(Color.surfaceBase)
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: height)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.8))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
    }

    private var samples: [CoachWorkoutTemplate] {
        var steps = CoachWorkoutDraft(date: .now)
        steps.kind = .intervals
        steps.steps = .starter(.intervals)
        let params = CoachTemplateSaveParams(id: UUID(), name: "Track Tuesday", draft: steps, calendar: .current)
        return [
            CoachWorkoutTemplate(id: params.p_id, name: "Track Tuesday", type: "intervals", distance: params.p_distance,
                                 duration: 52, notes: params.p_notes, workoutStructure: params.p_workout_structure),
            CoachWorkoutTemplate(id: UUID(), name: "Easy 5 km", type: "easy", distance: 5, duration: 30, pace: 345),
            CoachWorkoutTemplate(id: UUID(), name: "Long run before the half marathon, slow and steady all the way",
                                 type: "long", distance: 18, duration: 115),
            CoachWorkoutTemplate(id: UUID(), name: "ריצת טמפו", type: "tempo", distance: 8, duration: 40),
        ]
    }

    private func screen(_ templates: [CoachWorkoutTemplate], online: Bool = true, query: String = "",
                        failing: Bool = false) -> CoachTemplatesView {
        let store = UserDefaults(suiteName: "shots.templates.\(UUID().uuidString)")!
        CoachTemplateCache(defaults: store).store(templates, coachID: coach)
        let service = MockCoachTemplateService(templates: templates,
                                               failure: failing ? URLError(.notConnectedToInternet) : nil)
        let model = CoachTemplatesModel(service: service, cache: CoachTemplateCache(defaults: store), coachID: { self.coach })
        model.isOnline = online
        model.query = query
        return CoachTemplatesView(model: model, watchesNetwork: false)
    }

    func testWriteScreenshots() throws {
        executionTimeAllowance = 180
        let out = try folder()
        try render(screen([]), name: "1-empty", to: out)
        try render(screen(samples), name: "2-list", to: out)
        try render(screen(samples, query: "fartlek"), name: "3-no-results", to: out)
        try render(screen(samples, online: false, failing: true), name: "4-offline", to: out)
        try render(screen(samples), name: "5-list-ax5", height: 1800, size: .accessibility5, to: out)

        let failed = CoachTemplatesModel(service: MockCoachTemplateService(failure: URLError(.timedOut)),
                                         cache: CoachTemplateCache(defaults: UserDefaults(suiteName: "shots.fail.\(UUID().uuidString)")!),
                                         coachID: { self.coach })
        try render(CoachTemplatesView(model: failed, watchesNetwork: false), name: "6-error", to: out)

        let editor = CoachWorkoutEditorModel(template: samples[0], calendar: .current, service: MockCoachTemplateService())
        try render(CoachWorkoutEditorView(model: editor, onFinish: { _ in }), name: "7-template-editor", height: 1700, to: out)
    }
}
