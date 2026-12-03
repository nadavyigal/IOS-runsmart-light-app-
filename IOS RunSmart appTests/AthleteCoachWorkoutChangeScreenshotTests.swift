import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.15: renders the athlete's Skip / Move block, the day picker, the confirm card and the undo
/// toast, plus the coach's "Changed by {Athlete}" tag. Opt-in, like the C8.2 and C8.4 shots:
///
///     TEST_RUNNER_COACH_WORKOUT_SHOTS=/tmp/coach-workout xcodebuild test ... -only-testing:"IOS RunSmart appTests/AthleteCoachWorkoutChangeScreenshotTests"
@MainActor
final class AthleteCoachWorkoutChangeScreenshotTests: XCTestCase {
    private let calendar = Calendar.current

    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["COACH_WORKOUT_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_COACH_WORKOUT_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<V: View>(_ view: V, name: String, height: CGFloat = 844, to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .topLeading)
            .background(Color.surfaceBase)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .preferredColorScheme(.dark)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(Color.surfaceBase)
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
    }

    private func day(_ offset: Int) -> Date {
        calendar.date(byAdding: .day, value: offset, to: calendar.startOfDay(for: .now))!
    }

    private func workout(_ offset: Int, change: String? = nil) -> WorkoutSummary {
        var row = WorkoutSummary(id: UUID(), scheduledDate: day(offset), planID: UUID(), weekday: "TUE", date: "1",
                                 kind: .tempo, title: "Tempo run", distance: "8.2 km",
                                 detail: "Hold back on the first 2 km. We want even splits, not a fast start.",
                                 isToday: offset == 0, isComplete: false)
        row.coachLocked = true
        row.coachCreated = true
        row.coachRevision = 1
        row.athleteChange = change
        return row
    }

    func testWriteScreenshots() throws {
        executionTimeAllowance = 120
        let out = try folder()
        let row = workout(0)
        let changes = AthleteCoachWorkoutChanges(service: MockAthleteCoachWorkoutService(), window: .seconds(60),
                                                 defaults: UserDefaults(suiteName: "c815-shots-\(UUID())")!)

        // 1. The workout detail block (canvas WorkoutCoach).
        try render(
            VStack(alignment: .leading, spacing: 14) {
                CoachLockTag(coachName: "Dana", workout: row)
                Text(row.title).font(.title2.bold())
                Text(row.detail).foregroundStyle(Color.textSecondary)
                AthleteCoachWorkoutChangeSection(workout: row, coachName: "Dana", ownerID: UUID(), changes: changes)
            }
            .padding(20),
            name: "c815-1-actions", height: 520, to: out
        )

        // 2. The day picker: days with a workout are not offered.
        try render(
            AthleteCoachMoveDayPicker(workout: row, planned: [row, workout(1), workout(3)], onPick: { _ in }, onCancel: {}),
            name: "c815-2-picker", height: 700, to: out
        )

        // 3. The confirm (spec AC2), skip and move.
        for (name, request) in [("c815-3-confirm-skip", AthleteCoachChangeRequest.skip),
                                ("c815-4-confirm-move", .move(day(3)))] {
            try render(
                ZStack(alignment: .bottom) {
                    Color.black.opacity(0.6)
                    AthleteCoachChangeConfirmCard(request: request, workout: row, coachName: "Dana",
                                                  onConfirm: {}, onKeep: {})
                        .clipShape(RoundedRectangle(cornerRadius: 26, style: .continuous))
                }
                .ignoresSafeArea(),
                name: name, height: 844, to: out
            )
        }

        // 4. After confirm: the 5 s undo toast, then the tags on both phones.
        let moved = workout(3, change: "moved")
        let coachRow = CoachWorkoutSummary(id: moved.id, athleteID: UUID(), planID: UUID(),
                                           scheduledDate: AthleteCoachWorkoutRules.iso(day(3)), type: "tempo",
                                           plannedDistance: 8.2, source: "coach", locked: true, coachRevision: 1,
                                           athleteChange: "moved", originalDate: AthleteCoachWorkoutRules.iso(day(0)))
        try render(
            VStack(alignment: .leading, spacing: 18) {
                AthleteCoachUndoToast(text: AthleteCoachWorkoutCopy.movedToast(
                    weekday: AthleteCoachWorkoutRules.weekday(day(3), short: true), coach: "Dana")) {}
                AthleteCoachUndoToast(text: AthleteCoachWorkoutCopy.skippedToast("Dana")) {}
                CoachLockTag(coachName: "Dana", workout: moved)
                CoachSetByYouTag()
                Label(AthleteCoachWorkoutRules.coachTag(for: coachRow, athlete: "Yoni") ?? "",
                      systemImage: "arrow.triangle.swap")
                    .font(.labelLG)
                    .foregroundStyle(Color.accentEnergy)
            }
            .padding(20),
            name: "c815-5-toast-and-tags", height: 360, to: out
        )
    }
}
