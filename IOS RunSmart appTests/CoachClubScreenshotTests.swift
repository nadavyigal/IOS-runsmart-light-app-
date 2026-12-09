import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.14: club list, club page, member move, roster filter empty.
/// `TEST_RUNNER_C814_CLUB_SHOTS=<folder>` → writes default and AX5 PNGs under `docs/qa/phase5`.
@MainActor
final class CoachClubScreenshotTests: XCTestCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["C814_CLUB_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_C814_CLUB_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let sizes: [(DynamicTypeSize, String)] = [(.large, "default"), (.accessibility5, "ax5")]

    private func render<Content: View>(
        _ view: Content, name: String, size: DynamicTypeSize, height: CGFloat,
        offsetY: CGFloat = 0, viewport: CGFloat? = nil, to folder: URL
    ) throws {
        let windowHeight = viewport ?? height
        let content = view
            .frame(width: 390, height: height, alignment: .top)
            .offset(y: -offsetY)
            .frame(width: 390, height: windowHeight, alignment: .top)
            .clipped()
            .background(Color.surfaceBase)
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .environmentObject(AppRouter())
            .environmentObject(CoachLinkStore())
            .preferredColorScheme(.light)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(Color.surfaceBase)
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: windowHeight)))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.45))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 2
        let image = UIGraphicsImageRenderer(size: window.bounds.size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
        window.isHidden = true
    }

    private func previewClubs() -> (CoachClubsModel, UUID, UUID, UUID) {
        let model = CoachClubsModel()
        let defaultID = UUID(), tuesdayID = UUID()
        let race = GroupPlanSettings.raceDate(from: "2027-04-18") ?? Date()
        let settings = GroupPlanSettings(
            goal: "distance", targetDistance: "10k", raceDate: race, level: "beginner", runsPerWeek: 3
        )
        let athleteA = UUID(), athleteB = UUID()
        model.loadPreview(
            clubs: [
                CoachClub(id: defaultID, name: "Saturday long run", mode: .group, settings: settings),
                CoachClub(id: tuesdayID, name: "Tuesday crew", mode: .individual, settings: nil),
            ],
            memberships: [athleteA: defaultID, athleteB: tuesdayID],
            names: [athleteA: "Yoni", athleteB: "Noa"],
            codes: [defaultID: "ABC234", tuesdayID: "XYZ789"]
        )
        return (model, defaultID, tuesdayID, athleteA)
    }

    /// The athlete is in the other club, so the selected club's roster is the empty card.
    private func rosterFilterEmpty(model: CoachClubsModel, emptyClub: UUID, athleteID: UUID) -> some View {
        let athletes = CoachAthleteListModel()
        athletes.loadRosterPreview([
            CoachAthleteRow(
                athlete: CoachAthleteSummary(
                    athleteID: athleteID, displayName: "Yoni", linkedAt: Date(), hasActivePlan: true
                ),
                status: .onTrack, done: 2, planned: 3, missed: 0, lastRun: Date()
            ),
        ])
        return CoachAthleteList(
            model: athletes,
            ownerID: athletes.ownerID!,
            clubFilter: CoachClubFilterState(
                clubs: model.clubs, memberships: model.memberships, selected: emptyClub, select: { _ in }
            ),
            retry: { }
        )
    }

    func testClubScreens() throws {
        executionTimeAllowance = 180
        let out = try folder()
        let (model, defaultID, emptyClub, athleteA) = previewClubs()
        let member = CoachClubMember(id: athleteA, name: "Yoni")

        for (size, tag) in Self.sizes {
            let viewport: CGFloat = size == .accessibility5 ? 920 : 844
            try render(
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        SectionLabel(title: "Coaching")
                        CoachClubListView(model: model)
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                },
                name: "C814-club-list-\(tag)", size: size, height: viewport, to: out
            )

            // Default text fits on one tall frame. AX5 needs slices so the bitmap stays under the blank-draw limit.
            if size == .large {
                try render(
                    CoachClubPageView(model: model, clubID: defaultID, onDone: {}),
                    name: "C814-club-page-default", size: size, height: 1_500, viewport: 1_500, to: out
                )
            } else {
                let pageHeight: CGFloat = 4_500
                let pageSlice: CGFloat = 1_500
                for (index, offset) in stride(from: CGFloat(0), to: pageHeight, by: pageSlice).enumerated() {
                    try render(
                        CoachClubPageView(model: model, clubID: defaultID, onDone: {}),
                        name: "C814-club-page-ax5-\(index + 1)", size: size, height: pageHeight,
                        offsetY: offset, viewport: pageSlice, to: out
                    )
                }
            }

            try render(
                NavigationStack {
                    CoachClubMemberView(model: model, member: member)
                },
                name: "C814-club-member-\(tag)", size: size, height: viewport + 120, viewport: viewport, to: out
            )

            try render(
                ScrollView {
                    rosterFilterEmpty(model: model, emptyClub: emptyClub, athleteID: athleteA)
                        .padding(.horizontal, 18)
                        .padding(.top, 14)
                },
                name: "C814-roster-filter-empty-\(tag)", size: size, height: viewport, to: out
            )
        }
    }
}