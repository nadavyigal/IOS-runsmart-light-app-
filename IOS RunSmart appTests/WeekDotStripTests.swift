import XCTest
@testable import IOS_RunSmart_app

/// Codex review of #279: a day with two workouts must keep both, and VoiceOver must name each.
@MainActor
final class WeekDotStripTests: XCTestCase {
    private let calendar = Calendar(identifier: .gregorian)

    private func workout(_ title: String, on date: Date, done: Bool = false) -> WorkoutSummary {
        WorkoutSummary(
            id: UUID(), scheduledDate: date, weekday: "", date: "", kind: .easy, title: title,
            distance: "5 km", detail: "", isToday: false, isComplete: done
        )
    }

    func testDayWithTwoWorkoutsKeepsBothOpenFirst() throws {
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 8)))
        let days = WeekDotStrip.days(
            for: [workout("Strength", on: today, done: true), workout("Easy run", on: today)],
            today: today, calendar: calendar
        )
        let day = try XCTUnwrap(days.first { calendar.isDate($0.date, inSameDayAs: today) })
        XCTAssertEqual(day.workouts.map(\.title), ["Easy run", "Strength"])
        XCTAssertEqual(day.workout?.title, "Easy run")
        XCTAssertEqual(day.state, .today)
        XCTAssertTrue(day.accessibilityText.contains("2 workouts"))
        XCTAssertTrue(day.accessibilityText.contains("Easy run"))
        XCTAssertTrue(day.accessibilityText.contains("Strength, done"))
    }

    func testSingleWorkoutDayLabelIsUnchanged() throws {
        let today = try XCTUnwrap(calendar.date(from: DateComponents(year: 2026, month: 12, day: 2, hour: 8)))
        let tomorrow = try XCTUnwrap(calendar.date(byAdding: .day, value: 1, to: today))
        let days = WeekDotStrip.days(for: [workout("Tempo", on: tomorrow)], today: today, calendar: calendar)
        let day = try XCTUnwrap(days.first { calendar.isDate($0.date, inSameDayAs: tomorrow) })
        XCTAssertEqual(day.workouts.count, 1)
        XCTAssertEqual(day.state, .planned)
        XCTAssertTrue(day.accessibilityText.hasSuffix(", Tempo"))
    }
}
