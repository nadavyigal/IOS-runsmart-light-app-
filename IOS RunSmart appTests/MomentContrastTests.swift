import SwiftUI
import XCTest
@testable import IOS_RunSmart_app

/// F07 (1.3.3): the reveal after sign-up and the first-run celebration were dark text on a dark
/// background (headline 1.01 to 1). Both now use the cream background, and all text reaches 4.5 to 1.
@MainActor
final class MomentContrastTests: XCTestCase {
    private static let accents: [RunnerIdentityAccent] = [.endurance, .speed, .comeback, .firstTimer, .balanced]

    private func luminance(_ color: UIColor) -> Double {
        var (r, g, b, a): (CGFloat, CGFloat, CGFloat, CGFloat) = (0, 0, 0, 0)
        color.getRed(&r, green: &g, blue: &b, alpha: &a)
        let parts = [r, g, b].map { value -> Double in
            let c = Double(value)
            return c <= 0.03928 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4)
        }
        return 0.2126 * parts[0] + 0.7152 * parts[1] + 0.0722 * parts[2]
    }

    private func contrast(_ a: UIColor, _ b: UIColor) -> Double {
        let (x, y) = (luminance(a), luminance(b))
        return (max(x, y) + 0.05) / (min(x, y) + 0.05)
    }

    /// The colour the screen really draws in its top corner.
    private func drawnBackground<Content: View>(_ view: Content) throws -> UIColor {
        let size = CGSize(width: 390, height: 844)
        let host = UIHostingController(rootView: view)
        host.overrideUserInterfaceStyle = .light
        let window = UIWindow(frame: CGRect(origin: .zero, size: size))
        window.rootViewController = host
        window.makeKeyAndVisible()
        defer { window.isHidden = true }
        host.view.layoutIfNeeded()
        RunLoop.current.run(until: Date().addingTimeInterval(0.3))
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        format.preferredRange = .standard
        let image = UIGraphicsImageRenderer(size: size, format: format).image { _ in
            host.view.drawHierarchy(in: host.view.bounds, afterScreenUpdates: true)
        }
        var pixel = [UInt8](repeating: 0, count: 4)
        let context = try XCTUnwrap(CGContext(data: &pixel, width: 1, height: 1, bitsPerComponent: 8, bytesPerRow: 4,
                                              space: CGColorSpace(name: CGColorSpace.sRGB)!,
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let corner = try XCTUnwrap(image.cgImage?.cropping(to: CGRect(x: 4, y: 4, width: 1, height: 1)))
        context.draw(corner, in: CGRect(x: 0, y: 0, width: 1, height: 1))
        return UIColor(red: CGFloat(pixel[0]) / 255, green: CGFloat(pixel[1]) / 255, blue: CGFloat(pixel[2]) / 255, alpha: 1)
    }

    private func assertReadable(on background: UIColor, _ name: String) {
        for (label, color) in [("headline", Color.textPrimary), ("body", .textSecondary), ("skip", .textTertiary), ("counter", .accentPrimary)] {
            XCTAssertGreaterThanOrEqual(contrast(UIColor(color), background), 4.5, "\(name) \(label)")
        }
    }

    func testTheRevealIsReadable() throws {
        let background = try drawnBackground(AhaMomentOverlayView(headline: "H", subline: "S", ctaLabel: "Go", onCTA: {}, onSkip: {}) { EmptyView() })
        assertReadable(on: background, "reveal")
        for accent in Self.accents {
            XCTAssertGreaterThanOrEqual(contrast(UIColor(accent.textColor), background), 4.5, "\(accent)")
            XCTAssertGreaterThanOrEqual(contrast(UIColor(accent.textColor), UIColor(Color.surfaceCard)), 4.5, "\(accent) on its pill")
        }
    }

    func testTheCelebrationIsReadable() throws {
        let view = AchievementMomentView(context: .firstRun(distanceKm: 2.5), recordContext: "test", onDismiss: {})
        assertReadable(on: try drawnBackground(view), "celebration")
    }
}
