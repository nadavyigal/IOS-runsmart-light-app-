import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// Simulator renders of the post-run card, a saved run report, and the Source tile.
@MainActor
final class CoachRunnerRebrandScreenshotTests: XCTestCase {
    func testRebrandScreensShowCoachRunner() throws {
        let folder = URL(fileURLWithPath: ProcessInfo.processInfo.environment["REBRAND_SHOTS"] ?? NSTemporaryDirectory(), isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)

        let run = RecordedRun(
            id: UUID(),
            providerActivityID: nil,
            source: .runSmart,
            startedAt: Date(timeIntervalSince1970: 1_700_000_000),
            endedAt: Date(timeIntervalSince1970: 1_700_001_800),
            distanceMeters: 5_200,
            movingTimeSeconds: 1_860,
            averagePaceSecondsPerKm: 358,
            averageHeartRateBPM: 146,
            routePoints: [],
            syncedAt: nil
        )
        let report = RunReportDetail(
            id: "report-saved",
            runID: run.id.uuidString,
            title: "RunSmart Run Report",
            dateLabel: "Today",
            source: "RunSmart",
            distance: "5.20 km",
            duration: "31:00",
            averagePace: "5:58 /km",
            averageHeartRate: "146 bpm",
            coachScore: 82,
            notes: CoachRunNotes(
                summary: "A steady aerobic run.",
                effort: "Conversational.",
                recovery: "Ready for an easy day.",
                nextSessionNudge: "Keep the next run easy."
            ),
            structuredNextWorkout: nil
        )
        let sourceTile = MetricTile(
            title: "Source",
            value: run.source.displayName,
            unit: "",
            symbol: "sensor.tag.radiowaves.forward",
            tint: .cyan
        )

        try render(
            PostRunLearningCard(run: run, outcome: nil, report: report, title: "What happened")
                .padding(16)
                .environment(\.runSmartServices, MockRunSmartServices())
                .environmentObject(AppRouter())
                .environmentObject(SupabaseSession()),
            name: "post-run-what-happened",
            height: 720,
            to: folder
        )
        try render(
            NavigationStack {
                SecondaryFlowView(destination: .runReportDetail(report, run: run))
            }
            .environment(\.runSmartServices, MockRunSmartServices())
            .environmentObject(AppRouter())
            .environmentObject(SupabaseSession())
            .environmentObject(CoachLinkStore())
            .environmentObject(CoachV2Gate())
            .environmentObject(AthleteFeedbackStore()),
            name: "run-report-coachrunner",
            height: 844,
            to: folder
        )
        try render(
            VStack(alignment: .leading, spacing: 12) {
                Text("Source tile")
                    .font(.headline)
                MetricTileView(metric: sourceTile)
            }
            .padding(20),
            name: "source-tile-coachrunner",
            height: 220,
            to: folder
        )
        try render(
            ActivityRow(run: run)
                .padding(16),
            name: "activity-row-coachrunner",
            height: 120,
            to: folder
        )

        XCTAssertEqual(report.displayTitle, "CoachRunner Run Report")
        XCTAssertEqual(report.displaySource, "CoachRunner")
        XCTAssertEqual(sourceTile.value, "CoachRunner")
        XCTAssertFalse(sourceTile.value.contains("RunSmart"))
    }

    private func render<Content: View>(_ view: Content, name: String, height: CGFloat, to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .top)
            .background(Color.surfaceBase)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .preferredColorScheme(.light)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(Color.surfaceBase)
        host.overrideUserInterfaceStyle = .light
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
        window.isHidden = true
    }
}
