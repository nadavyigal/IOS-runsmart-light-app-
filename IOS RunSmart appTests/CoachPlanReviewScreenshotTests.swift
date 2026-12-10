import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.7: D3 review, D4 publish summary, D5 versions at default Dynamic Type and AX5.
///
///     TEST_RUNNER_COACH_PLAN_REVIEW_SHOTS="$PWD/docs/qa/phase5/c8.7" xcodebuild test ... \
///       -only-testing:"IOS RunSmart appTests/CoachPlanReviewScreenshotTests"
@MainActor
final class CoachPlanReviewScreenshotTests: XCTestCase {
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
        guard let path = ProcessInfo.processInfo.environment["COACH_PLAN_REVIEW_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_PLAN_REVIEW_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let pageHeight: CGFloat = 2000

    /// Drop a trailing page that is only the surface background.
    private static func isBlankContinuation(_ image: UIImage) -> Bool {
        guard let cg = image.cgImage, let data = cg.dataProvider?.data, let ptr = CFDataGetBytePtr(data) else {
            return false
        }
        let count = CFDataGetLength(data)
        let bpp = max(1, cg.bitsPerPixel / 8)
        var ink = 0
        var i = 0
        while i + 2 < count {
            let r = ptr[i], g = ptr[i + 1], b = ptr[i + 2]
            if !(r > 230 && g > 220 && b > 210) { ink += 1 }
            if ink > 40 { return false }
            i += bpp * 12
        }
        return true
    }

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
                .preferredColorScheme(.light)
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
            if page > 0, Self.isBlankContinuation(image) { continue }
            try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name)\(suffix).png"))
        }
    }

    private func reviewModel() async -> CoachPlanDraftReviewModel {
        let service = MockCoachPlanDraftService()
        let start = day(1)
        let workouts = (0..<4).flatMap { week -> [CoachPlanVersionWorkout] in
            [0, 2, 5].map { offset in
                let date = calendar.date(byAdding: .day, value: week * 7 + offset, to: start)!
                return CoachPlanVersionWorkout(
                    scheduledDate: CoachReadDay.iso(date, calendar: calendar),
                    type: offset == 2 ? "tempo" : "easy",
                    distance: Double(4 + week + (offset == 5 ? 2 : 0)),
                    duration: nil, notes: nil,
                    trainingPhase: week < 2 ? "base" : "build",
                    coachChanged: week == 2 && offset == 2
                )
            }
        }
        let id = UUID()
        service.storedVersion = CoachPlanVersion(
            id: id, athleteID: UUID(), status: "draft", origin: "ai", revision: 2, basePlanID: nil,
            startDateISO: CoachReadDay.iso(start, calendar: calendar), totalWeeksValue: 4, workouts: workouts)
        let cal = calendar
        let liveStart = CoachReadDay.iso(start, calendar: cal)
        let liveNext = CoachReadDay.iso(day(2), calendar: cal)
        let model = CoachPlanDraftReviewModel(
            versionID: id, athleteName: "Yoni", today: today, calendar: calendar, service: service,
            center: CoachPlanDraftCenter(service: service, tracker: NoAnalytics()),
            loadLive: {
                [
                    CoachPlanVersionWorkout(scheduledDate: liveStart, type: "easy",
                                            distance: 5, duration: nil, notes: nil, trainingPhase: nil,
                                            source: "coach"),
                    CoachPlanVersionWorkout(scheduledDate: liveNext, type: "tempo",
                                            distance: 6, duration: nil, notes: nil, trainingPhase: nil,
                                            source: "ai", athleteChange: "moved"),
                ]
            }
        )
        await model.load()
        return model
    }

    func testWriteScreenshots() async throws {
        executionTimeAllowance = 240
        let out = try folder()
        let review = await reviewModel()

        try render(CoachPlanDraftReviewContent(model: review), name: "1-review-default", height: 1400, to: out)
        try render(CoachPlanDraftReviewContent(model: review), name: "1-review-ax5", height: 3600,
                   size: .accessibility5, to: out)

        review.isOnline = false
        try render(CoachPlanDraftReviewContent(model: review), name: "2-review-offline-default", height: 1400, to: out)
        try render(CoachPlanDraftReviewContent(model: review), name: "2-review-offline-ax5", height: 3600,
                   size: .accessibility5, to: out)
        review.isOnline = true

        try render(CoachPlanPublishSummaryContent(model: review), name: "3-publish-summary-default",
                   height: 1100, to: out)
        try render(CoachPlanPublishSummaryContent(model: review), name: "3-publish-summary-ax5",
                   height: 2800, size: .accessibility5, to: out)

        review.publishError = CoachPlanDraftCopy.staleRevision
        review.staleRevision = true
        try render(CoachPlanPublishSummaryContent(model: review), name: "4-publish-stale-default",
                   height: 1100, to: out)
        try render(CoachPlanPublishSummaryContent(model: review), name: "4-publish-stale-ax5",
                   height: 2800, size: .accessibility5, to: out)
        review.staleRevision = false
        review.publishError = CoachPlanDraftCopy.linkGone(athlete: "Yoni")
        try render(CoachPlanPublishSummaryContent(model: review), name: "5-publish-link-gone-default",
                   height: 1100, to: out)
        try render(CoachPlanPublishSummaryContent(model: review), name: "5-publish-link-gone-ax5",
                   height: 2800, size: .accessibility5, to: out)
        review.publishError = nil

        let service = MockCoachPlanDraftService()
        service.listedVersions = [
            CoachPlanListedVersion(id: UUID(), status: "published", origin: "ai", revision: 2,
                                   publishedAt: "2026-11-22T18:00:00Z", title: "10K", totalWeeks: 12, live: true),
            CoachPlanListedVersion(id: UUID(), status: "archived", origin: "coach", revision: 1,
                                   publishedAt: "2026-11-08T10:00:00Z", title: "10K", totalWeeks: 12, live: false),
        ]
        let versions = CoachPlanVersionsModel(athleteID: UUID(), athleteName: "Yoni", calendar: calendar, service: service)
        await versions.load()
        try render(CoachPlanVersionsContent(model: versions), name: "6-versions-default", height: 280, to: out)
        try render(CoachPlanVersionsContent(model: versions), name: "6-versions-ax5", height: 700,
                   size: .accessibility5, to: out)
    }
}
