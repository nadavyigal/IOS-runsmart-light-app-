import XCTest
@testable import IOS_RunSmart_app

/// F14 (1.3.3): Profile said "Level 14" for everybody, and one run of three was "A solid week of training".
@MainActor
final class HonestProfileAndWeekTests: XCTestCase {
    func testProfileShowsOnlyCountedNumbers() {
        let runner = RunnerProfile(name: "Maya", goal: "First 5K", streak: "--", level: "Beginner", totalRuns: 3, totalDistance: 7, totalTime: "52m")
        let stats = ProfileTabView.stats(for: runner)
        XCTAssertEqual(stats.map(\.title), ["Total Runs", "Total Distance", "Total Time"])
        XCTAssertEqual(stats.map(\.value), ["3", "7", "52m"])
    }

    func testTheWeekCardWithoutTheAIStatesAFactAndDoesNotJudge() {
        let card = WeeklyProgressSummary.fallback(runsCompleted: 1, totalDistanceKm: 2.5)
        XCTAssertEqual(card.headline, "1 run · 2.5 km")
        XCTAssertEqual(card.narrative, "This is everything you have logged since Monday.")
    }
}
