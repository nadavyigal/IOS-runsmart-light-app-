import SwiftUI
import UIKit
import Vision
import XCTest
@testable import IOS_RunSmart_app

/// P4.1: renders the coach tab bar and the Plan segments at default size and AX5.
/// Screenshot exports are enabled with `TEST_RUNNER_P4_SHOTS=<folder>`.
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

    @discardableResult
    private func render<Content: View>(_ view: Content, name: String, size: DynamicTypeSize, height: CGFloat,
                                       to folder: URL? = nil) throws -> UIImage {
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
        if let folder {
            try XCTUnwrap(image.pngData()).write(to: folder.appendingPathComponent("\(name).png"))
        }
        window.isHidden = true
        return image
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

    // MARK: P4.4

    private let athlete = UUID(uuidString: "00000000-0000-4000-8000-000000000004")!

    private func workout(_ iso: String, _ type: String, km: Double, minutes: Int?, pace: Int? = nil) throws -> CoachWorkoutSummary {
        try JSONDecoder().decode(CoachWorkoutSummary.self, from: Data("""
        {"id":"\(UUID())","athlete_id":"\(athlete)","plan_id":"\(UUID())","scheduled_date":"\(iso)",
        "type":"\(type)","planned_distance":\(km),"planned_duration_minutes":\(minutes.map(String.init) ?? "null"),
        "target_pace":\(pace.map(String.init) ?? "null"),"completed":false}
        """.utf8))
    }

    private func run(_ id: Int, linkedTo workout: UUID?, at date: Date, km: Double, seconds: Int) throws -> CoachRunSummary {
        try JSONDecoder().decode(CoachRunSummary.self, from: Data("""
        {"id":\(id),"athlete_id":"\(athlete)","workout_id":\(workout.map { "\"\($0)\"" } ?? "null"),
        "completed_at":"\(ISO8601DateFormatter().string(from: date))","distance_km":\(km),"duration_seconds":\(seconds),
        "average_heart_rate":148}
        """.utf8))
    }

    /// Last week: done, missed, a 40 s run (Not counted), rest. Next week: named workouts and "+ Add".
    private func athletePageFixture() throws -> (last: CoachAthleteWeekDays, next: CoachAthleteWeekDays, calendar: Calendar) {
        let thisWeek = CoachAthleteWeek(now: Date(), locale: Locale(identifier: "en_US"), timeZone: .current)
        let calendar = thisWeek.calendar
        func iso(_ offset: Int, from start: Date) -> String {
            CoachReadDay.iso(calendar.date(byAdding: .day, value: offset, to: start)!, calendar: calendar)
        }
        let lastStart = calendar.date(byAdding: .day, value: -7, to: thisWeek.interval.start)!
        let nextStart = calendar.date(byAdding: .day, value: 7, to: thisWeek.interval.start)!
        let done = try workout(iso(0, from: lastStart), "easy", km: 6, minutes: 36)
        let missed = try workout(iso(2, from: lastStart), "tempo", km: 8, minutes: 45, pace: 300)
        let long = try workout(iso(5, from: lastStart), "long", km: 14, minutes: 80)
        let runs = try [
            run(1, linkedTo: done.id, at: calendar.date(byAdding: .hour, value: 8, to: lastStart)!, km: 6.2, seconds: 2170),
            run(2, linkedTo: long.id, at: calendar.date(byAdding: .hour, value: 5 * 24 + 8, to: lastStart)!, km: 0.1, seconds: 40)
        ]
        let last = CoachAthleteDays.weeks(
            workouts: [done, missed, long], runs: runs, now: Date(),
            week: CoachAthleteWeek(now: calendar.date(byAdding: .day, value: 3, to: lastStart)!, locale: Locale(identifier: "en_US"),
                                   timeZone: .current)
        ).current
        let upcoming = try [
            workout(iso(0, from: nextStart), "easy", km: 6, minutes: 36),
            workout(iso(2, from: nextStart), "intervals", km: 8, minutes: 50),
            workout(iso(5, from: nextStart), "long", km: 16, minutes: 95)
        ]
        let next = CoachAthleteDays.weeks(
            workouts: upcoming, runs: [], now: Date(),
            week: CoachAthleteWeek(now: calendar.date(byAdding: .day, value: 3, to: nextStart)!, locale: Locale(identifier: "en_US"),
                                   timeZone: .current)
        ).current
        return (last, next, calendar)
    }

    /// The athlete page top: pain report with Reply and the doctor or physio line, then the week strips.
    func testAthletePage() throws {
        let out = try folder()
        let fixture = try athletePageFixture()
        let flag = CoachRunFlag(id: UUID(), athleteID: athlete, runID: 1, kind: .pain,
                                note: "Left knee hurt on the last km. Stopped early.",
                                createdAt: Date().addingTimeInterval(-3 * 3600))
        let add = CoachAddWorkoutContext(
            athleteID: athlete, athleteName: "Yoni", calendar: fixture.calendar,
            takenDates: Set(fixture.next.days.filter { !$0.workouts.isEmpty }.map(\.iso)),
            needsLatestApp: false, onFinish: { _ in }
        )
        let pages: [(DynamicTypeSize, String, [CGFloat])] = [(.large, "default", [0]), (.accessibility5, "ax5", [0, 2000])]
        for (size, tag, offsets) in pages {
            for (index, offset) in offsets.enumerated() {
                let page = offsets.count > 1 ? "-\(index + 1)" : ""
                try render(
                    NavigationStack {
                        VStack(alignment: .leading, spacing: 14) {
                            CoachFlagBlock(flag: flag, athleteName: "Yoni", calendar: fixture.calendar,
                                           markHandled: {}, reply: {})
                            Text("Last week").font(.headingMDScaled)
                            CoachWeekStrip(week: fixture.last, calendar: fixture.calendar, name: "Yoni")
                            Text("Next week").font(.headingMDScaled)
                            CoachWeekStrip(week: fixture.next, calendar: fixture.calendar, name: "Yoni",
                                           addWorkout: add, onAdd: { _ in })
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
                    name: "P4.4-athlete-page-\(tag)\(page)", size: size, height: 2000, to: out
                )
            }
        }
    }

    /// Day detail: one Planned card (missed, shown once), a done day with time first, and a Not counted run.
    func testDayDetail() throws {
        let out = try folder()
        let fixture = try athletePageFixture()
        let days = [fixture.last.days[0], fixture.last.days[2], fixture.last.days[5]]
        let pages: [(DynamicTypeSize, String, [CGFloat])] = [(.large, "default", [0]), (.accessibility5, "ax5", [0, 2000, 4000])]
        for (size, tag, offsets) in pages {
            for (index, offset) in offsets.enumerated() {
                let page = offsets.count > 1 ? "-\(index + 1)" : ""
                try render(
                    VStack(alignment: .leading, spacing: 18) {
                        ForEach(days) { day in
                            CoachDayDetailContent(day: day, calendar: fixture.calendar, athleteName: "Yoni")
                        }
                    }
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .frame(width: 390, alignment: .topLeading)
                    .fixedSize(horizontal: false, vertical: true)
                    .offset(y: -offset)
                    .frame(width: 390, height: 2000, alignment: .topLeading)
                    .clipped(),
                    name: "P4.4-day-detail-\(tag)\(page)", size: size, height: 2000, to: out
                )
            }
        }
    }

    // MARK: P4.5

    func testEmptyAndErrorStates() throws {
        let out = try folder()
        func coachToday(_ model: CoachAthleteListModel) -> some View {
            VStack(alignment: .leading, spacing: 14) {
                CoachTodayView(model: model, onShareInvite: {}, open: { _ in }, retry: {})
            }
        }
        let cached = CoachTodaySnapshot.previewFixture(athletes: 3)
        let states: [(String, () -> AnyView)] = [
            ("coach-no-athletes", { AnyView(coachToday(.previewModel(.previewFixture(athletes: 0)))) }),
            ("coach-loading", { AnyView(coachToday(CoachAthleteListModel())) }),
            ("coach-error", {
                let model = CoachAthleteListModel()
                model.loadFailurePreview(nil, offline: false)
                return AnyView(coachToday(model))
            }),
            ("coach-offline", {
                let model = CoachAthleteListModel()
                model.loadFailurePreview(cached, offline: true)
                return AnyView(coachToday(model))
            }),
            ("athlete-no-plan", { AnyView(PlanGenerationStatusCard(card: .buildMissingPlan, onRetry: {})) }),
            ("coached-no-plan", {
                AnyView(PlanGenerationStatusCard(card: .buildMissingPlan, coachName: "Dana", onRetry: {}))
            }),
        ]
        for (size, tag) in Self.sizes {
            for (name, make) in states {
                try render(
                    make().padding(18).frame(width: 390, alignment: .topLeading),
                    name: "P4.5-\(name)-\(tag)", size: size, height: size == .large ? 700 : 1600, to: out
                )
            }
        }
    }

    /// Exercise the route that Plan opens, including the first render of its state.
    func testGeneralAddRouteShowsBothModesForAthleteAndCoach() throws {
        let out = try? folder()
        for isCoach in [false, true] {
            let role = isCoach ? "coach" : "athlete"
            let image = try render(
                SecondaryFlowView(destination: .addActivity)
                    .environmentObject(SupabaseSession())
                    .environmentObject(CoachLinkStore())
                    .environment(\.runSmartServices, DemoRunSmartServices())
                    .environment(\.isCoachAccount, isCoach),
                name: "P4.6-general-add-\(role)", size: .large, height: 850, to: out
            )
            let request = VNRecognizeTextRequest()
            try VNImageRequestHandler(cgImage: XCTUnwrap(image.cgImage)).perform([request])
            let text = request.results?.compactMap { $0.topCandidates(1).first?.string }.joined(separator: " ") ?? ""
            XCTAssertTrue(text.localizedCaseInsensitiveContains(AddSheetCopy.logRun), role)
            XCTAssertTrue(text.localizedCaseInsensitiveContains(AddSheetCopy.planWorkout), role)
        }
    }

    /// P4.6: AddLog and AddPlan (runner), the coach's general + (Me only, with the hint), AddCoach (athlete page).
    func testAddSheet() throws {
        let out = try folder()
        let services = DemoRunSmartServices()
        let context = CoachAddWorkoutContext(athleteID: UUID(), athleteName: "Yoni", calendar: .current, takenDates: [],
                                             needsLatestApp: false, onFinish: { _ in })
        let sheets: [(String, Bool, () -> AddSheetModel)] = [
            ("log", false, { .runner(services: services, mode: .log) }),
            ("plan", false, { .runner(services: services, mode: .plan) }),
            ("coach-me", true, { .runner(services: services, mode: .plan) }),
            ("coach-athlete", false, { .coach(services: services, context: context, date: .now) }),
        ]
        for (size, tag) in Self.sizes {
            for (name, hint, make) in sheets {
                try render(
                    NavigationStack {
                        AddSheetContent(model: make(), showsAthleteHint: hint, onFinish: { _, _ in }) { EmptyView() }
                            .navigationTitle(AddSheetCopy.title)
                            .navigationBarTitleDisplayMode(.inline)
                    }
                    .environment(\.runSmartServices, services),
                    name: "P4.6-add-\(name)-\(tag)", size: size, height: size == .large ? 1100 : 2000, to: out
                )
            }
        }
    }
}
