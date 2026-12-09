import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// Run with TEST_RUNNER_COACH_CALENDAR_SHOTS=/tmp/coach-calendar to save simulator evidence.
@MainActor
final class CoachCalendarScreenshotTests: XCTestCase {
    private let now = ISO8601DateFormatter().date(from: "2026-11-18T12:00:00Z")!
    private let athleteID = UUID()
    private let planID = UUID()
    private let locale = Locale(identifier: "en_GB")

    func testWriteCalendarScreenshots() throws {
        guard let path = ProcessInfo.processInfo.environment["COACH_CALENDAR_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_CALENDAR_SHOTS to write screenshots.")
        }
        let out = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: out, withIntermediateDirectories: true)
        let view = fixture()
        try render(view, size: .large, height: 844, offset: 0, name: "calendar-default", to: out)
        try render(view, size: .accessibility5, height: 1800, offset: 0, name: "calendar-ax5-1", to: out)
        try render(view, size: .accessibility5, height: 1800, offset: 1800, name: "calendar-ax5-2", to: out)
        try render(view, size: .accessibility5, height: 1500, offset: 3450, name: "calendar-ax5-3", to: out)
        try render(view, size: .accessibility5, height: 1600, offset: 4800, name: "calendar-ax5-4", to: out)
    }

    /// Holds the fixture onscreen briefly so the move gesture and fallback can be exercised in Simulator.
    func testInteractiveCalendarSmoke() throws {
        guard let path = ProcessInfo.processInfo.environment["COACH_CALENDAR_SMOKE"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_CALENDAR_SMOKE to a scratch directory for interactive smoke.")
        }
        let directory = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        var events: [String] = []
        func record(_ event: String) {
            events.append(event)
            try? events.joined(separator: "\n").write(to: directory.appendingPathComponent("events.txt"),
                                                        atomically: true, encoding: .utf8)
        }
        let cal = fixture(
            onOpen: { record("Opened \($0.iso)") },
            onAdd: { record("Add \($0)") },
            onMessage: { record($0) },
            onHold: { _, toast in record(toast) }
        )
        let host = UIHostingController(rootView: ScrollView {
            cal.padding(18)
        }
        .background(Color.surfaceBase)
        .environment(\.locale, locale)
        .environment(\.dynamicTypeSize, .large))
        let scene = try XCTUnwrap(UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }.first)
        let previousWindow = scene.keyWindow
        let window = UIWindow(windowScene: scene)
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer {
            window.isHidden = true
            previousWindow?.makeKey()
        }
        record("Calendar ready")
        let deadline = Date().addingTimeInterval(180)
        while Date() < deadline && !FileManager.default.fileExists(atPath: directory.appendingPathComponent("finish").path) {
            RunLoop.current.run(until: Date().addingTimeInterval(0.25))
        }
        XCTAssertTrue(events.contains("Opened 2026-11-16"))
        XCTAssertTrue(events.contains("Can't move to a past day"))
        XCTAssertTrue(events.contains { $0.hasPrefix("Replaced ") })
        XCTAssertTrue(events.contains { $0.hasPrefix("Moved to ") })
    }

    private func fixture(
        onOpen: @escaping (CoachDay) -> Void = { _ in }, onAdd: @escaping (Date) -> Void = { _ in },
        onMessage: @escaping (String) -> Void = { _ in }, onHold: @escaping (CoachWorkoutChange, String) -> Void = { _, _ in }
    ) -> CoachAthleteCalendar {
        let week = CoachAthleteWeek(now: now, locale: locale, timeZone: .gmt)
        let workouts = [
            workout("2026-11-16", type: "easy", complete: true),
            workout("2026-11-17", type: "hill", change: "skipped"),
            workout("2026-11-20", type: "tempo", source: "coach", change: "moved", original: "2026-11-19"),
            workout("2026-11-22", type: "long"),
            workout("2026-11-25", type: "intervals", source: "coach"),
            workout("2026-12-01", type: "hill"),
            workout("2026-12-04", type: "race-pace", source: "coach", edited: true)
        ]
        let weeks = CoachAthleteDays.calendarWeeks(workouts: workouts, runs: [], now: now, week: week, showsStoredCompletion: true)
        let queueID = UUID()
        let queued = PendingCoachWorkout(
            id: queueID, coachID: UUID(), athleteID: athleteID,
            params: CoachCreateWorkoutParams(p_athlete: athleteID, p_id: queueID, p_date: "2026-11-21",
                p_type: "recovery", p_distance: 4, p_duration: nil, p_pace: nil, p_notes: "",
                p_workout_structure: nil, p_intensity: nil),
            title: "Recovery run", summary: "4 km", createdAt: now
        )
        let actions = CoachWorkoutActionsContext(
            athleteName: "Yoni", calendar: week.calendar, today: now, isGroupPlan: false, upcoming: workouts,
            isHeld: { _ in false }, hold: onHold, reload: { _ in nil }, onEdited: { _ in }
        )
        let add = CoachAddWorkoutContext(athleteID: athleteID, athleteName: "Yoni", calendar: week.calendar,
                                         takenDates: [], needsLatestApp: false, onFinish: { _ in })
        return CoachAthleteCalendar(weeks: Array(weeks.dropFirst()), calendar: week.calendar, today: now,
            planEndISO: "2026-12-06", athleteName: "Yoni", restRows: [:], pending: [queued],
            isHeld: { _ in false }, actions: actions, add: add, onOpen: onOpen, onAdd: onAdd, onMessage: onMessage
        )
    }

    private func render<Content: View>(
        _ content: Content, size: DynamicTypeSize, height: CGFloat, offset: CGFloat, name: String, to out: URL
    ) throws {
        let host = UIHostingController(rootView: content
            .padding(18)
            .frame(width: 393, alignment: .topLeading)
            .fixedSize(horizontal: false, vertical: true)
            .offset(y: -offset)
            .frame(width: 393, height: height, alignment: .topLeading)
            .clipped()
            .background(Color.surfaceBase)
            .environment(\.locale, locale)
            .environment(\.dynamicTypeSize, size))
        let window = UIWindow(frame: CGRect(x: 0, y: 0, width: 393, height: height))
        window.rootViewController = host
        window.makeKeyAndVisible()
        host.view.frame = window.bounds
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.4))
        let renderer = UIGraphicsImageRenderer(bounds: window.bounds)
        let image = renderer.image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        try XCTUnwrap(image.pngData()).write(to: out.appendingPathComponent("\(name).png"))
        window.isHidden = true
    }

    private func workout(
        _ iso: String, type: String, source: String = "ai", complete: Bool = false, edited: Bool = false,
        change: String? = nil, original: String? = nil
    ) -> CoachWorkoutSummary {
        var workout = CoachWorkoutSummary(
            id: UUID(), athleteID: athleteID, planID: planID, scheduledDate: iso, type: type, plannedDistance: 6,
            plannedDurationMinutes: nil, targetPace: nil, completed: complete,
            completedAt: nil, actualDistanceKm: nil, actualDurationMinutes: nil, actualPace: nil, notes: nil
        )
        workout.source = source
        workout.locked = source == "coach"
        workout.coachEdited = edited
        workout.coachRevision = 1
        workout.athleteChange = change
        workout.originalDate = original
        return workout
    }
}
