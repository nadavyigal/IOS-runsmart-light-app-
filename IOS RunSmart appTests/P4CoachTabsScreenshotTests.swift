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

    // MARK: P4.2

    func testCoachToday() throws {
        let out = try folder()
        let snapshot = CoachTodaySnapshot.previewFixture(athletes: 10, withNews: true, withFlags: true, withMilestones: true)
        // Windows past ~2200 pt draw blank, so tall screens render as 2000 pt pages.
        let pages: [(DynamicTypeSize, String, [CGFloat])] = [(.large, "default", [0]), (.accessibility5, "ax5", [0, 2000, 4000])]
        for (size, tag, offsets) in pages {
            for (index, offset) in offsets.enumerated() {
                let page = offsets.count > 1 ? "-\(index + 1)" : ""
                try render(
                    VStack(alignment: .leading, spacing: 14) {
                        CoachTodayView(
                            model: CoachAthleteListModel.previewModel(snapshot), onShareInvite: nil,
                            open: { _ in }, retry: {}
                        )
                        SectionLabel(title: CoachTodayOwnRunCopy.label).padding(.top, 8)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 18)
                    .frame(width: 390, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: -offset)
                    .frame(width: 390, height: 2000, alignment: .topLeading)
                    .clipped(),
                    name: "P4.2-coach-today-\(tag)\(page)", size: size, height: 2000, to: out
                )
            }
        }
    }

    func testSetupPrompt() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                CoachSetupPromptCard(onOpenProfile: {}).padding(18),
                name: "P4.2-setup-prompt-\(tag)", size: size, height: size == .large ? 260 : 700, to: out
            )
        }
    }

    // MARK: P4.3

    private func rosterModel() -> CoachAthleteListModel {
        let now = Date()
        func row(_ name: String, _ status: CoachAthleteRow.Status, done: Int, planned: Int, missed: Int = 0,
                 daysAgo: Int?) -> CoachAthleteRow {
            CoachAthleteRow(
                athlete: CoachAthleteSummary(athleteID: UUID(), displayName: name, linkedAt: now, hasActivePlan: planned > 0),
                status: status, done: done, planned: planned, missed: missed,
                lastRun: daysAgo.map { now.addingTimeInterval(TimeInterval(-86_400 * $0)) }
            )
        }
        let rows = [
            row("Yoni Levi", .behind, done: 0, planned: 3, missed: 2, daysAgo: 4),
            row("Avi Vaknin", .behind, done: 1, planned: 3, daysAgo: 3),
            row("Noa Oren", .onTrack, done: 2, planned: 3, daysAgo: 0),
            row("Tal Shani", .onTrack, done: 3, planned: 4, daysAgo: 1),
            row("Shira Hadad", .onTrack, done: 2, planned: 2, daysAgo: 2),
            row("Dana Cohen", .noPlan, done: 0, planned: 0, daysAgo: nil),
            row("Lior Bar", .joining, done: 0, planned: 0, daysAgo: nil),
        ]
        let model = CoachAthleteListModel()
        model.loadRosterPreview(rows, needingUpdate: [rows[3].id], now: now)
        return model
    }

    /// The Athletes screen inside Plan: pills, title and menu, then the group cards.
    func testPlanAthletes() throws {
        let out = try folder()
        let model = rosterModel()
        let pages: [(DynamicTypeSize, String, [CGFloat])] = [(.large, "default", [0]), (.accessibility5, "ax5", [0, 2000, 4000])]
        for (size, tag, offsets) in pages {
            for (index, offset) in offsets.enumerated() {
                let page = offsets.count > 1 ? "-\(index + 1)" : ""
                try render(
                    NavigationStack {
                        VStack(alignment: .leading, spacing: 14) {
                            CoachPlanSegmentsView(selection: .constant(.athletes), athleteCount: model.rows.count) {
                                EmptyView()
                            } athletes: {
                                EmptyView()
                            }
                            .padding(.horizontal, -18)
                            HStack(spacing: 12) {
                                RunSmartTopBar(title: "Athletes")
                                Image(systemName: "ellipsis.circle")
                                    .font(.title3)
                                    .foregroundStyle(Color.textSecondary)
                                    .frame(width: 44, height: 44)
                            }
                            CoachAthleteList(model: model, ownerID: model.ownerID!) {}
                        }
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                        .frame(width: 390, alignment: .topLeading)
                        .fixedSize(horizontal: false, vertical: true)
                        .offset(y: -offset)
                        .frame(width: 390, height: 2000, alignment: .topLeading)
                        .clipped()
                        .toolbar(.hidden, for: .navigationBar)
                    },
                    name: "P4.3-plan-athletes-\(tag)\(page)", size: size, height: 2000, to: out
                )
            }
        }
    }
}
