import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.6: renders D1 (setup), D2 (progress and its outcomes), the ready banner and the read-only
/// draft at default size and AX5. Opt-in, like the C8.3 shots:
///
///     TEST_RUNNER_COACH_PLAN_DRAFT_SHOTS="$PWD/docs/qa/phase5/c8.6" xcodebuild test ... \
///       -only-testing:"IOS RunSmart appTests/CoachPlanDraftScreenshotTests"
@MainActor
final class CoachPlanDraftScreenshotTests: XCTestCase {
    private nonisolated final class NoAnalytics: AnalyticsTracking, @unchecked Sendable {
        func track(_ event: String, properties: [String: Any]) {}
        func identify(userId: String, traits: [String: Any]) {}
        func register(properties: [String: Any]) {}
        func unregister(_ key: String) {}
        func reset() {}
    }

    private let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "Asia/Jerusalem")!
        calendar.locale = Locale(identifier: "en_GB")
        calendar.firstWeekday = 2
        return calendar
    }()

    private var today: Date { calendar.date(from: DateComponents(year: 2026, month: 11, day: 22, hour: 18))! }
    private func day(_ offset: Int) -> Date { calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: today))! }

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["COACH_PLAN_DRAFT_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_PLAN_DRAFT_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    /// Windows taller than ~2200 pt render blank (tasks/lessons.md). Page at 2000 pt.
    private static let pageHeight: CGFloat = 2000

    private func render<V: View>(_ view: V, name: String, height: CGFloat, size: DynamicTypeSize = .large,
                                 to folder: URL) throws {
        let pages = max(1, Int(ceil(height / Self.pageHeight)))
        for page in 0..<pages {
            let offset = CGFloat(page) * Self.pageHeight
            let viewport = min(Self.pageHeight, height - offset)
            let suffix = pages > 1 ? "-\(page + 1)" : ""
            let content = view
                .frame(width: 390, alignment: .topLeading)
                .fixedSize(horizontal: false, vertical: true)
                .background(Color.surfaceBase)
                .offset(y: -offset)
                .frame(width: 390, height: viewport, alignment: .topLeading)
                .clipped()
                .environment(\.locale, Locale(identifier: "en_GB"))
                .environment(\.calendar, calendar)
                .environment(\.timeZone, calendar.timeZone)
                .environment(\.dynamicTypeSize, size)
                .preferredColorScheme(.light)  // the app is light-only (RunSmartLiteAppShell)
            let host = UIHostingController(rootView: content)
            host.view.backgroundColor = UIColor(Color.surfaceBase)
            let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: viewport)))
            window.rootViewController = host
            window.makeKeyAndVisible()
            host.view.frame = window.bounds
            host.view.layoutIfNeeded()
            RunLoop.current.run(until: Date().addingTimeInterval(0.5))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 2
            let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
                host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
            }
            try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name)\(suffix).png"))
        }
    }

    private func setupModel(quota: CoachPlanDraftQuota = CoachPlanDraftQuota(used: 1, limit: 5), aiEnabled: Bool = true,
                            open: UUID? = nil) async -> CoachPlanDraftSetupModel {
        let service = MockCoachPlanDraftService()
        service.currentQuota = quota
        service.aiEnabled = aiEnabled
        service.open = open
        let group = GroupPlanSettings(goal: "distance", targetDistance: "10k", raceDate: day(84), level: "beginner",
                                      runsPerWeek: 3)
        let model = CoachPlanDraftSetupModel(athleteID: UUID(), athleteName: "Yoni", today: today, calendar: calendar,
                                             service: service,
                                             center: CoachPlanDraftCenter(service: service, tracker: NoAnalytics()),
                                             loadPrefill: { (group, nil) })
        await model.load()
        return model
    }

    private func job(_ phase: CoachPlanDraftCenter.Phase) -> CoachPlanDraftCenter.Job {
        CoachPlanDraftCenter.Job(athleteID: UUID(), athleteName: "Yoni", phase: phase)
    }

    private func entry(_ phase: CoachPlanDraftCenter.Phase?, hasPlan: Bool = false) -> some View {
        CoachPlanDraftEntry(athleteName: "Yoni", hasPlan: hasPlan, needsLatestApp: false, job: phase.map(job),
                            now: today, onDraft: {}, onReview: { _ in })
            .padding()
    }

    func testWriteScreenshots() async throws {
        executionTimeAllowance = 240
        let out = try folder()

        // D1, prefilled from the group settings, "4 of 5 AI drafts left today".
        let prefilled = await setupModel()
        try render(CoachPlanDraftSetupForm(model: prefilled), name: "1-setup-default", height: 1250, to: out)
        try render(CoachPlanDraftSetupForm(model: prefilled), name: "1-setup-ax5", height: 4000, size: .accessibility5, to: out)

        // Inline errors: past 16 weeks, then too soon for a marathon.
        let tooLong = await setupModel()
        tooLong.inputs.raceDate = day(140)
        try render(CoachPlanDraftSetupForm(model: tooLong), name: "2-sixteen-week-cap-default", height: 1250, to: out)
        let tooSoon = await setupModel()
        tooSoon.inputs.goal = .marathon
        tooSoon.inputs.raceDate = day(50)
        try render(CoachPlanDraftSetupForm(model: tooSoon), name: "3-marathon-too-soon-default", height: 1250, to: out)

        // Cap, paused, offline, open draft.
        let capped = await setupModel(quota: CoachPlanDraftQuota(used: 5, limit: 5))
        try render(CoachPlanDraftSetupForm(model: capped), name: "4-cap-reached-default", height: 1300, to: out)
        let paused = await setupModel(aiEnabled: false)
        try render(CoachPlanDraftSetupForm(model: paused), name: "5-paused-default", height: 1300, to: out)
        let offline = await setupModel()
        offline.isOnline = false
        try render(CoachPlanDraftSetupForm(model: offline), name: "6-offline-default", height: 1300, to: out)
        let open = await setupModel(open: UUID())
        try render(CoachPlanDraftSetupForm(model: open), name: "7-open-draft-default", height: 1300, to: out)
        try render(CoachPlanDraftSetupForm(model: open), name: "7-open-draft-ax5", height: 4000, size: .accessibility5, to: out)

        // The athlete page: empty plan entry, D2 drafting / slow / lost, failures, ready.
        try render(entry(nil), name: "8-entry-no-plan-default", height: 260, to: out)
        try render(entry(.drafting(startedAt: today)), name: "9-drafting-default", height: 260, to: out)
        try render(entry(.drafting(startedAt: today)), name: "9-drafting-ax5", height: 900, size: .accessibility5, to: out)
        try render(entry(.drafting(startedAt: today.addingTimeInterval(-120)), hasPlan: true), name: "10-drafting-slow-default",
                   height: 260, to: out)
        try render(entry(.waitingForConnection(startedAt: today), hasPlan: true), name: "11-lost-connection-default",
                   height: 260, to: out)
        try render(entry(.failed(consecutive: 1)), name: "12-failed-default", height: 300, to: out)
        try render(entry(.failed(consecutive: 3)), name: "13-third-failure-default", height: 340, to: out)
        try render(entry(.failed(consecutive: 3)), name: "13-third-failure-ax5", height: 1300, size: .accessibility5, to: out)
        try render(entry(.ready(versionID: UUID())), name: "14-ready-default", height: 260, to: out)

        // The in-app banner (AC6).
        let banner = CoachDraftReadyBanner(athleteName: "Yoni", onReview: {}, onDismiss: {}).padding()
        try render(banner, name: "15-banner-default", height: 120, to: out)
        try render(banner, name: "15-banner-ax5", height: 420, size: .accessibility5, to: out)

        // Draft review strip + weeks (C8.7 owns richer D3–D5 shots under docs/qa/phase5/c8.7).
        let service = MockCoachPlanDraftService()
        let start = day(1)
        let workouts = (0..<12).flatMap { week -> [CoachPlanVersionWorkout] in
            [0, 2, 5].map { offset in
                let date = calendar.date(byAdding: .day, value: week * 7 + offset, to: start)!
                return CoachPlanVersionWorkout(scheduledDate: CoachReadDay.iso(date, calendar: calendar), type: "easy",
                                               distance: Double(3 + week / 2 + (offset == 5 ? 2 : 0)), duration: nil, notes: nil,
                                               trainingPhase: week < 4 ? "base" : week < 10 ? "build" : "taper")
            }
        }
        service.storedVersion = CoachPlanVersion(
            id: UUID(), athleteID: UUID(), status: "draft", origin: "ai", revision: 1, basePlanID: nil,
            startDateISO: CoachReadDay.iso(start, calendar: calendar), totalWeeksValue: 12, workouts: workouts)
        let review = CoachPlanDraftReviewModel(versionID: UUID(), athleteName: "Yoni", calendar: calendar, service: service)
        await review.load()
        try render(CoachPlanDraftReviewContent(model: review), name: "16-draft-readonly-default", height: 1700, to: out)
        try render(CoachPlanDraftReviewContent(model: review), name: "16-draft-readonly-ax5", height: 4000,
                   size: .accessibility5, to: out)
    }
}
