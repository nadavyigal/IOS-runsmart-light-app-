import SwiftUI
import XCTest
@testable import IOS_RunSmart_app

/// F15 (1.3.3): Share and Not now sat under the tab bar. They are now pinned above it,
/// so the runner sees them without scrolling past the whole text.
@MainActor
final class JoinCoachButtonsTests: XCTestCase {
    private final class StubLinks: CoachLinkRepository, @unchecked Sendable {
        func currentLink() async throws -> CoachLink? { nil }
        func lookupInvite(code: String) async throws -> CoachLookup? {
            CoachLookup(inviteID: UUID(), coachID: UUID(), displayName: "Dana", code: code)
        }
        func joinCoach(code: String, inviteID: UUID, coachID: UUID, athleteID: UUID) async throws -> JoinCoachOutcome {
            .alreadyLinked(coachName: "Dana")
        }
        func leaveCoach(linkID: UUID) async throws {}
        nonisolated deinit {}
    }

    private let athlete = UUID(uuidString: "AAAAAAAA-0000-0000-0000-000000000001")!
    private let size = CGSize(width: 390, height: 844)

    private func signedInSession() async throws -> SupabaseSession {
        let athlete = self.athlete
        let row = try JSONDecoder().decode(DBProfile.self, from: Data("""
        {"id":"\(athlete.uuidString)","auth_user_id":"\(athlete.uuidString)","email":"","name":"Maya",
         "goal":"First 5K","experience":"beginner","preferred_times":["Mon"],"days_per_week":3,"onboarding_complete":true}
        """.utf8))
        let defaults = try XCTUnwrap(UserDefaults(suiteName: "JoinCoachButtonsTests.\(UUID().uuidString)"))
        let session = SupabaseSession(backend: SessionBackend(
            storedUserID: { athlete }, restore: { athlete }, fetchProfile: { _ in row },
            offlineChanged: { _ in }, reconnected: {},
            openDelay: .seconds(5), giveUpDelay: .seconds(10), retryDelay: { _ in .seconds(5) }
        ), store: RunSmartLocalStore(defaults: defaults, accountID: { athlete.uuidString }))
        session.connect()
        for _ in 0..<200 where session.screen != .main { try await Task.sleep(for: .milliseconds(10)) }
        XCTAssertTrue(session.isAuthenticated)
        return session
    }

    /// Shows the join screen after an invite link. Returns the bottom inset of its text and where Share is drawn.
    private func shown(tabBar: Bool, consent: Bool, name: String) async throws -> (inset: CGFloat, share: ClosedRange<CGFloat>?) {
        let session = try await signedInSession()
        defer { session.stopConnecting() }
        let links = CoachLinkStore()
        if consent { links.pendingInvite = .code("ABCD12") }
        let join = NavigationStack { JoinCoachView(repository: StubLinks()) }
        let screen = Group {
            if tabBar {
                // The same two modifiers the app shell puts around every tab.
                join
                    .safeAreaPadding(.bottom, CustomTabBar.contentAvoidancePadding)
                    .safeAreaInset(edge: .bottom, spacing: 0) { CustomTabBar(selectedTab: .constant(.profile)) }
            } else {
                join
            }
        }
        .environmentObject(session)
        .environmentObject(AppRouter())
        .environmentObject(links)
        .environmentObject(CoachV2Gate())
        .environment(\.runSmartServices, MockRunSmartServices())
        .environment(\.floatingTabBarHeight, tabBar ? CustomTabBar.contentAvoidancePadding : 0)
        .preferredColorScheme(.light)

        let host = UIHostingController(rootView: screen)
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        try await Task.sleep(for: .milliseconds(900))
        host.view.layoutIfNeeded()

        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("join-coach-buttons")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let file = folder.appendingPathComponent("\(name).png")
        try XCTUnwrap(image.pngData()).write(to: file)
        print("SCREENSHOT \(file.path)")

        let scroll = try XCTUnwrap(firstScrollView(in: host.view), "the join screen scrolls its own text")
        return (scroll.adjustedContentInset.bottom, try shareButton(in: image))
    }

    /// The tallest band of the button colour, read down a line inside Share's left edge.
    private func shareButton(in image: UIImage) throws -> ClosedRange<CGFloat>? {
        let source = try XCTUnwrap(image.cgImage)
        let width = source.width, height = source.height
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let space = try XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB))
        let context = try XCTUnwrap(CGContext(
            data: &pixels, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width * 4, space: space,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ))
        context.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))
        var red: CGFloat = 0, green: CGFloat = 0, blue: CGFloat = 0
        UIColor(Color.surfaceElevated).resolvedColor(with: UITraitCollection(userInterfaceStyle: .light))
            .getRed(&red, green: &green, blue: &blue, alpha: nil)
        let wanted = [red, green, blue].map { Int(($0 * 255).rounded()) }
        var best: ClosedRange<CGFloat>?, start: Int?
        for y in 0...height {
            let matches = y < height && (0..<3).allSatisfy { abs(Int(pixels[(y * width + 40) * 4 + $0]) - wanted[$0]) <= 3 }
            if matches { start = start ?? y } else if let from = start {
                if CGFloat(y - from) > (best.map { $0.upperBound - $0.lowerBound } ?? 0) { best = CGFloat(from)...CGFloat(y) }
                start = nil
            }
        }
        return best
    }

    private func firstScrollView(in view: UIView) -> UIScrollView? {
        if let scroll = view as? UIScrollView { return scroll }
        return view.subviews.lazy.compactMap { self.firstScrollView(in: $0) }.first
    }

    func testShareAndNotNowArePinnedAboveTheTabBar() async throws {
        let consent = try await shown(tabBar: true, consent: true, name: "tab-consent")
        let share = try XCTUnwrap(consent.share, "Share is on screen without scrolling")
        XCTAssertGreaterThanOrEqual(share.upperBound - share.lowerBound, 40, "all of the button shows")
        XCTAssertLessThanOrEqual(share.upperBound, size.height - 81, "the tab bar starts 81 points from the bottom")
        XCTAssertGreaterThanOrEqual(consent.inset, size.height - share.lowerBound, "the text can scroll clear of the buttons")
    }

    func testTheScreenSaysWhatTheRunnerGets() {
        XCTAssertEqual(CoachConsentCopy.benefit(coach: "Dana"), "Dana follows your training and can send you feedback on your runs.")
    }

    func testShareAndNotNowArePinnedInTheSheetToo() async throws {
        let consent = try await shown(tabBar: false, consent: true, name: "sheet-consent")
        let share = try XCTUnwrap(consent.share, "Share is on screen without scrolling")
        XCTAssertGreaterThanOrEqual(share.upperBound - share.lowerBound, 40)
        XCTAssertGreaterThan(share.upperBound, size.height - 60, "no empty gap where the tab bar would be")
        XCTAssertGreaterThanOrEqual(consent.inset, size.height - share.lowerBound)
    }
}
