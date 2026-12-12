import SwiftUI
import UIKit
import XCTest
@testable import IOS_RunSmart_app

/// C8.12 composer and the athlete's read-only messages.
/// `TEST_RUNNER_C812_BROADCAST_SHOTS=<folder>` writes default and AX5 PNGs.
@MainActor
final class CoachBroadcastScreenshotTests: XCTestCase {
    private func folder() throws -> URL {
        let env = ProcessInfo.processInfo.environment
        guard let path = env["C812_BROADCAST_SHOTS"] ?? env["TEST_RUNNER_C812_BROADCAST_SHOTS"], !path.isEmpty else {
            throw XCTSkip("Set TEST_RUNNER_C812_BROADCAST_SHOTS to write screenshots.")
        }
        let url = URL(fileURLWithPath: path, isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        return url
    }

    private static let sizes: [(DynamicTypeSize, String)] = [(.large, "default"), (.accessibility5, "ax5")]

    private func render<Content: View>(_ view: Content, name: String, size: DynamicTypeSize, height: CGFloat, to folder: URL) throws {
        let content = view
            .frame(width: 390, height: height, alignment: .top)
            .background(Color.surfaceBase)
            .environment(\.dynamicTypeSize, size)
            .environment(\.locale, Locale(identifier: "en_GB"))
            .preferredColorScheme(.light)
        let host = UIHostingController(rootView: content)
        host.view.backgroundColor = UIColor(Color.surfaceBase)
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: CGSize(width: 390, height: height)))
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

    func testBroadcastScreens() async throws {
        let folder = try folder()
        let created = Date(timeIntervalSince1970: 1_700_000_000)
        let repo = FrozenBroadcasts(sent: [
            CoachBroadcastSent(
                id: UUID(), groupID: nil, text: "Meet at the park at 07:00",
                createdAt: created, readCount: 3, recipientCount: 8
            ),
        ])
        for (size, name) in Self.sizes {
            let coach = CoachBroadcastsModel(groupID: nil, repository: repo, now: { created.addingTimeInterval(60) })
            await coach.load()
            try render(
                CoachBroadcastScreen(groupID: nil, model: coach),
                name: "broadcast-composer-\(name)", size: size, height: 780, to: folder
            )
            let athlete = AthleteBroadcastsModel(repository: repo)
            athlete.loadPreview([
                AthleteBroadcast(id: UUID(), coachID: UUID(), text: "Meet at the park at 07:00", createdAt: created, readAt: nil),
                AthleteBroadcast(id: UUID(), coachID: UUID(), text: "Bring a bottle of water.", createdAt: created, readAt: created),
            ])
            try render(
                AthleteBroadcastList(model: athlete, coachName: "Dana", showsEmpty: true)
                    .padding(18)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top),
                name: "broadcast-athlete-\(name)", size: size, height: 420, to: folder
            )
        }
    }
}

private final class FrozenBroadcasts: CoachBroadcastServing, @unchecked Sendable {
    var sent: [CoachBroadcastSent]
    init(sent: [CoachBroadcastSent]) { self.sent = sent }
    func audience(groupID: UUID?) async throws -> CoachBroadcastAudience {
        CoachBroadcastAudience(recipients: 8, needsLatest: 2)
    }
    func send(groupID: UUID?, text: String) async throws -> UUID { UUID() }
    func list(groupID: UUID?) async throws -> [CoachBroadcastSent] { sent }
    func delete(id: UUID) async throws {}
    func athleteList() async throws -> [AthleteBroadcast] { [] }
    func markRead(id: UUID) async throws -> Bool { false }
}
