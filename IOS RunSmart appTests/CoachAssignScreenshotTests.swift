import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.11: renders B9 (workout, date, athletes, review with the pace warning, offline, failure) and
/// B10 (result), at the default size and at AX5. Opt-in, like the C8.10 shots:
///
///     TEST_RUNNER_COACH_WORKOUT_SHOTS=/tmp/c8.11 xcodebuild test ... -only-testing:"IOS RunSmart appTests/CoachAssignScreenshotTests"
@MainActor
final class CoachAssignScreenshotTests: XCTestCase {
    private nonisolated final class NoAnalytics: AnalyticsTracking, @unchecked Sendable {
        func track(_ event: String, properties: [String: Any]) {}
        func identify(userId: String, traits: [String: Any]) {}
        func register(properties: [String: Any]) {}
        func unregister(_ key: String) {}
        func reset() {}
    }

    private nonisolated final class StubClubs: CoachClubRepository, @unchecked Sendable {
        let found: [CoachClub]
        let links: [UUID: UUID]
        init(_ found: [CoachClub], links: [UUID: UUID]) {
            self.found = found
            self.links = links
        }
        func clubs() async throws -> [CoachClub] { found }
        func memberships(clubIDs: Set<UUID>) async throws -> [UUID: UUID] { links }
        func createClub(_ draft: CoachClubDraft) async throws -> CoachClubCreated { throw URLError(.badURL) }
        func updateClub(id: UUID, draft: CoachClubDraft) async throws {}
        func deleteClub(id: UUID) async throws {}
        func moveAthlete(_ athleteID: UUID, to clubID: UUID) async throws {}
        func inviteCode(clubID: UUID) async throws -> String { "" }
    }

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

    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(secondsFromGMT: 0)!
        return calendar
    }

    /// Tue 1 Dec 2026, 09:00 UTC.
    private let today = Date(timeIntervalSince1970: 1_796_115_600)
    private let noa = UUID(), avi = UUID(), dana = UUID(), roi = UUID(), maya = UUID(), yael = UUID()
    private let track = CoachClub(id: UUID(), name: "Tuesday track", mode: .individual)
    private let beginners = CoachClub(id: UUID(), name: "Beginners", mode: .individual)

    private var template: CoachWorkoutTemplate {
        CoachWorkoutTemplate(id: UUID(), name: "Track 6×800", type: "intervals", distance: 8, duration: 52, pace: 250,
                             notes: "Intervals · 8 km · 4:10–4:10 /km")
    }

    private func workout(_ athlete: UUID, type: String = "easy", km: Double = 5, source: String = "ai",
                         locked: Bool = false) -> CoachWorkoutSummary {
        CoachWorkoutSummary(id: UUID(), athleteID: athlete, planID: UUID(), scheduledDate: "2026-12-01", type: type,
                            plannedDistance: km, source: source, locked: locked, coachRevision: 1)
    }

    private func model(template: CoachWorkoutTemplate?, service: MockCoachAssignService = MockCoachAssignService(),
                       v2: [UUID: Bool] = [:]) throws -> CoachAssignModel {
        let joined = Date(timeIntervalSince1970: 1_790_000_000)
        let run = try JSONDecoder().decode(CoachRunSummary.self, from: Data("""
        {"id":1,"athlete_id":"\(roi)","completed_at":"2026-12-01T06:30:00Z","distance_km":5,"duration_seconds":1700}
        """.utf8))
        let reads = MockCoachReadService(
            athletes: [
                CoachAthleteSummary(athleteID: noa, displayName: "Noa", linkedAt: joined, hasActivePlan: false),
                CoachAthleteSummary(athleteID: avi, displayName: "Avi", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: dana, displayName: "Dana Levi-Rosenberg", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: roi, displayName: "Roi", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: maya, displayName: "Maya", linkedAt: joined, hasActivePlan: true),
                CoachAthleteSummary(athleteID: yael, displayName: "יעל", linkedAt: joined, hasActivePlan: true),
            ],
            workoutResults: [
                workout(avi, source: "coach", locked: true),
                workout(dana),
                workout(yael, type: "rest", km: 0),
            ],
            runResults: [run]
        )
        let templates = MockCoachTemplateService(templates: [
            self.template,
            CoachWorkoutTemplate(id: UUID(), name: "Easy 5 km", type: "easy", distance: 5, duration: 30),
            CoachWorkoutTemplate(id: UUID(), name: "Long run before the half marathon, slow and steady",
                                 type: "long", distance: 18, duration: 115),
        ])
        return CoachAssignModel(
            template: template, today: today, calendar: calendar, service: service, reads: reads,
            rosterStatus: { v2 },
            clubs: StubClubs([track, beginners], links: [dana: track.id, maya: track.id, noa: beginners.id, yael: beginners.id]),
            templates: templates, tracker: NoAnalytics())
    }

    private func screen(_ model: CoachAssignModel, online: Bool = true) -> CoachAssignView {
        model.isOnline = online
        return CoachAssignView(model: model, watchesNetwork: false)
    }

    func testWriteScreenshots() async throws {
        executionTimeAllowance = 300
        let out = try folder()

        // Step 1: workout.
        let first = try model(template: nil)
        await first.loadTemplates()
        first.choose(.template(first.templates[0]))
        try render(screen(first), name: "1-workout", to: out)
        try render(screen(first), name: "1-workout-ax5", height: 2000, size: .accessibility5, to: out)

        // Step 2: date.
        let dated = try model(template: template)
        try render(screen(dated), name: "2-date", to: out)
        try render(screen(dated), name: "2-date-ax5", height: 2000, size: .accessibility5, to: out)

        // Step 3: athletes, with every pre-submit label. Avi's app is old in this sample.
        let picking = try model(template: template, v2: [avi: false])
        await picking.next()
        picking.selectClub(track.id)
        try render(screen(picking), name: "3-athletes", height: 1100, to: out)
        try render(screen(picking), name: "3-athletes-ax5", height: 3200, size: .accessibility5, to: out)

        // Step 4: review after Select all, with the one-pace warning and who can't get it.
        let reviewing = try model(template: template)
        await reviewing.next()
        reviewing.toggleAll()
        await reviewing.next()
        try render(screen(reviewing), name: "4-review", to: out)
        try render(screen(reviewing), name: "4-review-ax5", height: 2600, size: .accessibility5, to: out)
        try render(screen(reviewing, online: false), name: "5-review-offline", to: out)

        // Failure: nothing changed for anyone.
        let failing = try model(template: template, service: MockCoachAssignService(failure: URLError(.timedOut)))
        await failing.next()
        failing.toggleAll()
        await failing.next()
        failing.isOnline = true
        await failing.send()
        try render(screen(failing), name: "6-failed", to: out)

        // B10 result.
        let done = try model(template: template, service: MockCoachAssignService(result: CoachAssignResult(
            added: [.init(athleteID: dana, workoutID: UUID(), replaced: "easy"),
                    .init(athleteID: maya, workoutID: UUID(), replaced: nil)],
            skipped: [.init(athleteID: yael, reason: .pastDay)])))
        await done.next()
        done.toggleAll()
        await done.next()
        await done.send()
        try render(screen(done), name: "7-result", to: out)
        try render(screen(done), name: "7-result-ax5", height: 2000, size: .accessibility5, to: out)

        // "New workout" in the editor's pick mode: no date field, "Use this workout".
        let editor = CoachWorkoutEditorModel(assigning: nil, today: today, calendar: calendar) { _ in }
        try render(CoachWorkoutEditorView(model: editor, onFinish: { _ in }), name: "8-new-workout", height: 1300, to: out)
    }
}
