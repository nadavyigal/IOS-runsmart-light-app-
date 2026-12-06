import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// Renders the screens fixed after the 2026-12-04 release hand test, at the default text size and
/// at AX5, and writes PNGs. It does nothing unless `TEST_RUNNER_HANDTEST_FIX_SHOTS=<folder>` is set,
/// so normal test runs skip it:
///
///     TEST_RUNNER_HANDTEST_FIX_SHOTS=/tmp/handtest-fixes xcodebuild test ... -only-testing:"IOS RunSmart appTests/ReleaseHandtestFixesScreenshotTests"
@MainActor
final class ReleaseHandtestFixesScreenshotTests: XCTestCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["HANDTEST_FIX_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_HANDTEST_FIX_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<Content: View>(_ view: Content, name: String, size: DynamicTypeSize, height: CGFloat,
                                       wait: TimeInterval = 0.5, to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .top)
            .background(Color.surfaceBase)
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: "en_US"))
        let host = UIHostingController(rootView: content)
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: height)))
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
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
        window.isHidden = true
    }

    private static let sizes: [(DynamicTypeSize, String)] = [(.large, "default"), (.accessibility5, "ax5")]

    // A6: Run tab before a run. Route and Audio keep their labels, the GPS line wraps.
    func testPreRun() throws {
        let out = try folder()
        let workout = WorkoutSummary(
            id: UUID(), scheduledDate: Date(), weekday: "Fri", date: "Today", kind: .long, title: "Long Run 11 km",
            distance: "11.0 km", detail: "Focus on endurance, steady effort.",
            isToday: true, isComplete: false, durationMinutes: 66, targetPaceSecondsPerKm: 360
        )
        for (size, tag) in Self.sizes {
            try render(
                PreRunView(metrics: [], plannedWorkout: workout, selectedRoute: nil, phase: .ready,
                           gpsStatus: "GPS ready", gpsDetail: "Track distance, moving time, pace, and route with phone GPS.",
                           onStart: {}, onRoute: {}, onAudio: {}),
                name: "A6-pre-run-\(tag)", size: size, height: size == .large ? 900 : 2000, to: out
            )
        }
    }

    // A8: Profile "Connected" rows. Title and status are never cut short.
    // Same insets as the real Profile screen (18 screen + 14 panel), so the row is as narrow
    // as on an iPhone 13. The first version used 18 only and missed the "Disconnect…" cut (R4).
    func testConnectedRows() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                RunSmartPanel(cornerRadius: 20, padding: 14) {
                    VStack(spacing: 8) {
                        ConnectedServiceTile(title: "Garmin", detail: "Garmin Connect", status: "Disconnected",
                                             symbol: "link.circle.fill", tint: .accentPrimary,
                                             brandImageName: "GarminConnectTile", action: {})
                        ConnectedServiceTile(title: "HealthKit", detail: "HealthKit read/write", status: "Connected",
                                             symbol: "heart.fill", tint: .accentHeart, action: {})
                    }
                }
                .padding(.horizontal, 18),
                name: "A8-connected-\(tag)", size: size, height: size == .large ? 300 : 900, to: out
            )
        }
    }

    // A8: Account. A Hebrew name wraps by word and Edit keeps its label.
    func testAccount() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            let session = SupabaseSession()
            session.displayName = "מתאמן של נדב"
            try render(
                NavigationStack { SecondaryFlowView(destination: .account) }
                    .environmentObject(AppRouter())
                    .environmentObject(session)
                    .environmentObject(CoachLinkStore()),
                name: "A8-account-\(tag)", size: size, height: size == .large ? 1100 : 2600, wait: 1, to: out
            )
        }
    }
}
