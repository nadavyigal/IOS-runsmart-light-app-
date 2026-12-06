import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// Renders the views fixed after the Codex review of #278 and #279, at the default text size and
/// at AX5, and writes PNGs. It does nothing unless `TEST_RUNNER_CODEX_FIX_SHOTS=<folder>` is set,
/// so normal test runs skip it:
///
///     TEST_RUNNER_CODEX_FIX_SHOTS=/tmp/codex-fixes xcodebuild test ... -only-testing:"IOS RunSmart appTests/RedesignCodexFixesScreenshotTests"
@MainActor
final class RedesignCodexFixesScreenshotTests: XCTestCase {
    private func folder() throws -> URL {
        guard let path = ProcessInfo.processInfo.environment["CODEX_FIX_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_CODEX_FIX_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private func render<Content: View>(
        _ view: Content, name: String, size: DynamicTypeSize, height: CGFloat,
        background: Color = .surfaceBase, scheme: ColorScheme = .light, wait: TimeInterval = 0.5,
        to folder: URL
    ) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .top)
            .background(background)
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: "en_US"))
            .preferredColorScheme(scheme)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(background)
        host.overrideUserInterfaceStyle = scheme == .dark ? .dark : .light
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

    // 1. Sign-in button while it submits: the spinner must show on the pale disabled fill.
    func testSignInLoading() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            let model = EmailSignInModel(gateway: .init(
                signIn: { _, _ in try await Task.sleep(nanoseconds: 60_000_000_000) },
                signUp: { _, _ in .signedIn }
            ))
            model.email = "runner@example.com"
            model.password = "longenough"
            let task = Task { await model.submit() }
            defer { task.cancel() }
            RunLoop.current.run(until: Date().addingTimeInterval(0.2))
            XCTAssertTrue(model.isSubmitting)
            try render(NavigationStack { EmailSignInView(model: model) }, name: "01-sign-in-loading-\(tag)",
                       size: size, height: size == .large ? 844 : 1600, to: out)
        }
    }

    // 2. Route card with the benchmark chip on the dark scrim.
    func testRouteCard() throws {
        let out = try folder()
        let points = RunShareDebugPreview.exampleRun.routePoints
        let suggestion = RouteSuggestion(
            id: "bench", name: "Park loop", distanceKm: 8, elevationGainMeters: 40,
            estimatedDurationMinutes: 44, points: points, kind: .benchmark,
            recommendationReason: "Benchmark · your 8 km test route"
        )
        for (size, tag) in Self.sizes {
            try render(
                FullBleedRouteCard(suggestion: suggestion, isSelected: false, onTap: {}).padding(18),
                name: "02-route-card-benchmark-\(tag)", size: size, height: size == .large ? 520 : 900,
                wait: 1.5, to: out
            )
        }
    }

    // 3. Share sheet: stays dark around the dark poster.
    func testShareCard() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                NavigationStack { ShareRunView(run: RunShareDebugPreview.exampleRun) },
                name: "03-share-card-\(tag)", size: size, height: size == .large ? 1100 : 2000,
                background: Color(rgbHex: 0x171726), scheme: .dark, wait: 4, to: out
            )
        }
    }

    // 4. Tab bar labels scale with Dynamic Type.
    func testTabBar() throws {
        let out = try folder()
        for (size, tag) in Self.sizes {
            try render(
                VStack { Spacer(); CustomTabBar(selectedTab: .constant(.today), badges: [.today: 2]).padding(.bottom, 70) },
                name: "04-tab-bar-\(tag)", size: size, height: 260, to: out
            )
        }
    }

    // 5. Week strip with two workouts on one day.
    func testWeekStripTwoWorkouts() throws {
        let out = try folder()
        let calendar = Calendar.current
        let today = calendar.startOfDay(for: Date())
        func workout(_ title: String, _ kind: WorkoutKind, dayOffset: Int, done: Bool = false) -> WorkoutSummary {
            let date = calendar.date(byAdding: .day, value: dayOffset, to: today)!.addingTimeInterval(9 * 3600)
            return WorkoutSummary(
                id: UUID(), scheduledDate: date, weekday: "", date: "", kind: kind, title: title,
                distance: "5 km", detail: "", isToday: dayOffset == 0, isComplete: done
            )
        }
        let workouts = [
            workout("Easy run", .easy, dayOffset: 0),
            workout("Strength", .strength, dayOffset: 0),
            workout("Tempo", .tempo, dayOffset: 2),
        ]
        let days = WeekDotStrip.days(for: workouts, today: today)
        for (size, tag) in Self.sizes {
            try render(
                VStack(alignment: .leading, spacing: 12) {
                    WeekDotStrip(days: days, onDay: { _ in })
                    ForEach(days.filter { $0.workouts.count > 1 }) { day in
                        Text(verbatim: "VoiceOver: \(day.accessibilityText)")
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                }
                .padding(18),
                name: "05-week-strip-two-workouts-\(tag)", size: size, height: size == .large ? 200 : 520, to: out
            )
        }
    }

    // 6. Workout detail: description, "Why" and step text scale with Dynamic Type.
    func testWorkoutDetail() throws {
        let out = try folder()
        let workout = WorkoutSummary(
            id: UUID(), scheduledDate: Date(), weekday: "Fri", date: "Today", kind: .tempo, title: "Tempo run",
            distance: "8 km", detail: "Warm up easy, then hold a steady, comfortably hard pace.",
            isToday: true, isComplete: false, durationMinutes: 45, targetPaceSecondsPerKm: 300
        )
        for (size, tag) in Self.sizes {
            try render(
                NavigationStack { SecondaryFlowView(destination: .workoutDetail(workout)) }
                    .environmentObject(AppRouter())
                    .environmentObject(CoachLinkStore()),
                name: "06-workout-detail-\(tag)", size: size, height: size == .large ? 1500 : 2200,
                wait: 1, to: out
            )
        }
    }
}
