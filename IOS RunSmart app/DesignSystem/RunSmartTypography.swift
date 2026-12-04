import SwiftUI

// Light theme type scale (DESIGN.md section 2). Text is SF Pro (.default); the rounded design is
// kept for the largest display number only. Numbers use monospacedDigit at the call site.
extension Font {
    static let displayXL = Font.system(size: 40, weight: .heavy, design: .rounded)
    static let displayLG = Font.system(size: 34, weight: .heavy, design: .default)
    static let displayMD = Font.system(size: 27, weight: .heavy, design: .default)

    static let headingLG = Font.system(size: 21, weight: .heavy, design: .default)
    static let headingMD = Font.system(size: 17, weight: .bold, design: .default)

    static let bodyLG = Font.system(size: 16, weight: .regular, design: .default)
    static let bodyMD = Font.system(size: 15, weight: .regular, design: .default)
    static let bodySM = Font.system(size: 14, weight: .regular, design: .default)
    /// 15 pt at the default size like bodyMD, but scales with Dynamic Type (subheadline sits on the
    /// body scale). Use it for reading text such as workout detail.
    static let bodyMDScaled = Font.subheadline
    /// 13 pt at the default size, scales with Dynamic Type.
    static let labelLGScaled = Font.footnote

    static let labelLG = Font.system(size: 13, weight: .semibold, design: .default)
    static let labelSM = Font.system(size: 12, weight: .bold, design: .default)
    /// 11 pt at the default size; scales with Dynamic Type (caption2).
    static let tabLabel = Font.caption2.weight(.semibold)

    static let metric = Font.system(size: 28, weight: .bold, design: .default).monospacedDigit()
    static let metricLG = Font.system(size: 34, weight: .heavy, design: .default).monospacedDigit()
    static let metricSM = Font.system(size: 19, weight: .bold, design: .default).monospacedDigit()
    static let metricXS = Font.system(size: 12, weight: .semibold, design: .default).monospacedDigit()

    static let buttonLabel = Font.system(size: 16, weight: .heavy, design: .default)

    // Dynamic Type versions of the scale (redesign step 3). Same size and weight as the fixed
    // token at the default text size, within a point, and they grow with the user's setting.
    // Coach screens use these; the fixed tokens stay for the step 1 and 2 screens.
    static let displayLGScaled = Font.largeTitle.weight(.heavy)
    static let displayMDScaled = Font.title.weight(.heavy)
    static let headingLGScaled = Font.title2.weight(.heavy)
    static let headingMDScaled = Font.headline.weight(.bold)
    static let bodyLGScaled = Font.callout
    static let bodySMScaled = Font.subheadline
    static let labelSMScaled = Font.caption.weight(.bold)
    static let metricScaled = Font.title.weight(.bold).monospacedDigit()
    static let buttonLabelScaled = Font.callout.weight(.heavy)
}

extension View {
    /// Tight tracking for display titles (-0.01em at 27 pt by default).
    func displayTightTracking(_ value: CGFloat = -0.27) -> some View {
        tracking(value)
    }

    /// Section label tracking: 0.14em at 12 pt.
    func runSmartSectionLabelTracking(_ value: CGFloat = 1.7) -> some View {
        tracking(value)
    }
}
