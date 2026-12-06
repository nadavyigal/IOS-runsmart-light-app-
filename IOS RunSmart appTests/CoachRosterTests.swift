import SwiftUI
import XCTest
@testable import IOS_RunSmart_app

/// P4.3: the Athletes list groups, row words, and the kept navigation path.
@MainActor
final class CoachRosterTests: XCTestCase {
    private var calendar: Calendar {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }
    private let now = ISO8601DateFormatter().date(from: "2026-12-06T12:00:00Z")!

    private func row(_ name: String, _ status: CoachAthleteRow.Status, done: Int = 1, planned: Int = 3,
                     missed: Int = 0, lastRun: Date? = nil) -> CoachAthleteRow {
        CoachAthleteRow(
            athlete: CoachAthleteSummary(athleteID: UUID(), displayName: name, linkedAt: now, hasActivePlan: true),
            status: status, done: done, planned: planned, missed: missed, lastRun: lastRun
        )
    }

    func testGroupsKeepOrderAndSkipEmpty() {
        let rows = [row("Noa", .onTrack), row("Yoni", .behind), row("Tal", .joining), row("Avi", .noPlan)]
        let groups = CoachRosterSection.groups(rows)
        XCTAssertEqual(groups.map(\.section), [.needsYou, .onTrack, .noPlan])
        XCTAssertEqual(groups[0].rows.map(\.athlete.displayName), ["Yoni"])
        XCTAssertEqual(groups[2].rows.map(\.athlete.displayName), ["Tal", "Avi"])

        XCTAssertEqual(CoachRosterSection.groups([row("Noa", .onTrack)]).map(\.section), [.onTrack])
        XCTAssertTrue(CoachRosterSection.groups([]).isEmpty)
    }

    func testEveryStatusHasAGroup() {
        let covered = CoachRosterSection.allCases.reduce(into: Set<CoachAthleteRow.Status>()) { $0.formUnion($1.statuses) }
        XCTAssertEqual(covered, Set(CoachAthleteRow.Status.allCases))
    }

    func testDetailLine() {
        let today = row("Noa", .onTrack, done: 2, planned: 3, lastRun: now)
        XCTAssertEqual(CoachRosterRowCopy.detail(today, now: now, calendar: calendar), "2 of 3 this week · Ran today")

        let never = row("Avi", .noPlan, done: 0, planned: 0)
        XCTAssertEqual(CoachRosterRowCopy.detail(never, now: now, calendar: calendar), "No runs yet")

        let yesterday = row("Tal", .onTrack, lastRun: now.addingTimeInterval(-86_400))
        XCTAssertTrue(CoachRosterRowCopy.detail(yesterday, now: now, calendar: calendar).hasPrefix("1 of 3 this week · Ran "))
    }

    func testChips() {
        XCTAssertEqual(CoachRosterRowCopy.chip(row("Yoni", .behind, missed: 2)), "Missed 2")
        XCTAssertEqual(CoachRosterRowCopy.chip(row("Yoni", .behind, missed: 0)), "Behind")
        XCTAssertNil(CoachRosterRowCopy.chip(row("Noa", .onTrack)))
        XCTAssertEqual(CoachRosterRowCopy.chip(row("Avi", .noPlan)), "No plan yet")
        XCTAssertEqual(CoachRosterRowCopy.chip(row("Tal", .joining)), "Joining")
    }

    func testNavigationKeepsPathForSameOwner() {
        let navigation = CoachAthletesNavigation()
        let owner = UUID()
        navigation.prepare(for: owner)
        navigation.path.append(CoachAthleteDestination(athleteID: UUID(), name: "Noa"))
        // Back from My plan: the Athletes screen is rebuilt and prepares again for the same coach.
        navigation.prepare(for: owner)
        XCTAssertEqual(navigation.path.count, 1)
    }

    func testNavigationResetsForNewOwner() {
        let navigation = CoachAthletesNavigation()
        navigation.prepare(for: UUID())
        navigation.path.append(CoachAthleteDestination(athleteID: UUID(), name: "Noa"))
        navigation.prepare(for: UUID())
        XCTAssertTrue(navigation.path.isEmpty)
    }

    func testNavigationResetClearsOwnerAndPath() {
        let navigation = CoachAthletesNavigation()
        let owner = UUID()
        navigation.prepare(for: owner)
        navigation.path.append(CoachAthleteDestination(athleteID: UUID(), name: "Noa"))
        navigation.reset()
        XCTAssertNil(navigation.ownerID)
        XCTAssertTrue(navigation.path.isEmpty)
    }

    func testPillCountHidesFalseZero() {
        let owner = UUID()
        let loaded = Date()
        XCTAssertEqual(
            CoachAthletesPillCount.resolve(
                ownerID: owner, rosterOwnerID: owner, updatedAt: loaded, rowCount: 3,
                runsLoaded: true, failure: false
            ),
            3
        )
        // A true empty roster after a full load.
        XCTAssertEqual(
            CoachAthletesPillCount.resolve(
                ownerID: owner, rosterOwnerID: owner, updatedAt: loaded, rowCount: 0,
                runsLoaded: true, failure: false
            ),
            0
        )
        // Runs failed on first load: rows stay empty, updatedAt is set. Do not say "Athletes · 0".
        XCTAssertNil(
            CoachAthletesPillCount.resolve(
                ownerID: owner, rosterOwnerID: owner, updatedAt: loaded, rowCount: 0,
                runsLoaded: false, failure: false
            )
        )
        XCTAssertNil(
            CoachAthletesPillCount.resolve(
                ownerID: owner, rosterOwnerID: owner, updatedAt: loaded, rowCount: 0,
                runsLoaded: nil, failure: true
            )
        )
        // Cached rows still count when a later runs read fails.
        XCTAssertEqual(
            CoachAthletesPillCount.resolve(
                ownerID: owner, rosterOwnerID: owner, updatedAt: loaded, rowCount: 4,
                runsLoaded: false, failure: false
            ),
            4
        )
        XCTAssertNil(
            CoachAthletesPillCount.resolve(
                ownerID: owner, rosterOwnerID: nil, updatedAt: loaded, rowCount: 2,
                runsLoaded: true, failure: false
            )
        )
    }
}
