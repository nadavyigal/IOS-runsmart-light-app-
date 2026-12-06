import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// P4.1: renders the coach tab bar and the Plan segments at default size and AX5.
/// Does nothing unless `TEST_RUNNER_P4_SHOTS=<folder>` is set.
@MainActor
final class P4CoachTabsScreenshotTests: XCTestCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["P4_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_P4_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<Content: View>(_ view: Content, name: String, size: DynamicTypeSize, height: CGFloat,
                                       to folder: URL) throws {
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
        RunLoop.current.run(until: Date().addingTimeInterval(0.5))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
        window.isHidden = true
    }

    private static let sizes: [(DynamicTypeSize, String)] = [(.large, "default"), (.accessibility5, "ax5")]

    func testCoachTabBars() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                VStack(spacing: 24) {
                    CustomTabBar(selectedTab: .constant(.coach),
                                 tabs: RunSmartTab.visibleTabs(isCoach: true, coachHasOwnPlan: false, coachModeEnabled: true))
                    CustomTabBar(selectedTab: .constant(.plan),
                                 tabs: RunSmartTab.visibleTabs(isCoach: true, coachHasOwnPlan: true, coachModeEnabled: true))
                }
                .padding(.top, 24),
                name: "P4.1-tabbars-\(tag)", size: size, height: 260, to: out
            )
        }
    }

    func testPlanSegments() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            for segment in CoachPlanSegment.allCases {
                try render(
                    CoachPlanSegmentsView(selection: .constant(segment)) {
                        Text("My plan content").frame(maxWidth: .infinity, minHeight: 120)
                    } athletes: {
                        Text("Athlete list").frame(maxWidth: .infinity, minHeight: 120)
                    },
                    name: "P4.1-segments-\(segment == .myPlan ? "mine" : "athletes")-\(tag)",
                    size: size, height: 260, to: out
                )
            }
        }
    }
}
