import SwiftUI

extension Color {
    /// Builds a color from a 0xRRGGBB literal. Light theme tokens below come from DESIGN.md.
    init(rgbHex: UInt32, opacity: Double = 1) {
        self.init(
            red: Double((rgbHex >> 16) & 0xFF) / 255,
            green: Double((rgbHex >> 8) & 0xFF) / 255,
            blue: Double(rgbHex & 0xFF) / 255,
            opacity: opacity
        )
    }

    // Light theme (DESIGN.md section 1). Names are kept from the dark theme so call sites move with no edits.
    static let surfaceBase = Color(rgbHex: 0xFFF7F0) // cream
    static let surfaceElevated = Color(rgbHex: 0xF4ECEF) // soft berry-grey fills
    static let surfaceCard = Color(rgbHex: 0xFFFFFF)
    static let surfaceDeepCard = Color(rgbHex: 0xFFFFFF)
    static let surfaceGreenBlack = Color(rgbHex: 0xF4ECEF)

    static let accentPrimary = Color(rgbHex: 0xB3245A) // berry action
    static let accentLime = Color(rgbHex: 0xD23669) // brand berry, mark and logo only
    static let accentEnergy = Color(rgbHex: 0xFB923C)
    static let accentRecovery = Color(rgbHex: 0x60A5FA)
    static let accentHeart = Color(rgbHex: 0xF05252)
    static let accentSuccess = Color(rgbHex: 0x2DDC82) // fill only, never text

    static let textPrimary = Color(rgbHex: 0x171726) // night
    static let textSecondary = Color(rgbHex: 0x5C5C72)
    static let textTertiary = Color(rgbHex: 0x6B6B80)
    static let border = Color(rgbHex: 0x171726, opacity: 0.08)

    static let accentAmber = Color(rgbHex: 0xFBBF24)
    static let accentMagenta = Color(rgbHex: 0xA78BFA)
    static let borderSubtle = Color(rgbHex: 0x171726, opacity: 0.05)
    static let shimmer = Color(rgbHex: 0xF1E7EB)

    // New light-theme tokens (DESIGN.md section 1, "New tokens").
    static let accentPrimaryPressed = Color(rgbHex: 0x9C1E4E)
    static let accentPrimarySoft = Color(rgbHex: 0xFCE4EC)
    static let backgroundWash = Color(rgbHex: 0xFCE8EF)
    static let textBody = Color(rgbHex: 0x3F3F55)
    static let textDisabled = Color(rgbHex: 0xB9B0B7) // decorative only
    static let borderStrong = Color(rgbHex: 0x171726, opacity: 0.14)
    static let controlDisabled = Color(rgbHex: 0xD9CDD3)
    static let accentEnergyText = Color(rgbHex: 0xB45309)
    static let accentRecoveryText = Color(rgbHex: 0x1D4ED8)
    static let accentRecoverySoft = Color(rgbHex: 0xDCE8FB)
    static let accentHeartText = Color(rgbHex: 0xC0262D)
    static let shimmerHighlight = Color(rgbHex: 0xF8F0F3)
    /// Text and icons placed on a berry (or other saturated) fill.
    static let onAccent = Color.white

    // Compatibility aliases for existing screens.
    static let ink = Color.surfaceBase
    static let inkElevated = Color.surfaceElevated
    static let inkCard = Color.surfaceCard
    static let lime = Color.accentPrimary
    static let electricGreen = Color.accentSuccess
    static let mutedText = Color.textSecondary
    static let hairline = Color.border
}

enum RunSmartSpacing {
    static let xs: CGFloat = 6
    static let sm: CGFloat = 10
    static let md: CGFloat = 16
    static let lg: CGFloat = 24
    static let xl: CGFloat = 32
    static let cardGap: CGFloat = 12
    static let heroPadding: CGFloat = 20
    static let gridGap: CGFloat = 8
}

enum RunSmartRadius {
    static let sm: CGFloat = 14
    static let md: CGFloat = 22
    static let lg: CGFloat = 26
    static let pill: CGFloat = 999
    static let tile: CGFloat = 18
    static let icon: CGFloat = 11
}

enum RunSmartBackgroundContext {
    case today(readiness: Int?)
    case plan
    case run(isRecording: Bool)
    case report
    case profile
    case neutral

    init(tab: RunSmartTab) {
        switch tab {
        case .today:
            self = .today(readiness: nil)
        case .plan:
            self = .plan
        case .run:
            self = .run(isRecording: false)
        case .report:
            self = .report
        case .coach:
            self = .neutral
        case .profile:
            self = .profile
        }
    }
}

struct RunSmartBackground: View {
    /// Kept for API compatibility. The light theme uses one background on every tab (DESIGN.md section 5).
    var context: RunSmartBackgroundContext = .neutral

    var body: some View {
        LinearGradient(
            stops: [
                .init(color: .backgroundWash, location: 0),
                .init(color: .surfaceBase, location: 0.34),
                .init(color: .surfaceBase, location: 1)
            ],
            startPoint: .top,
            endPoint: .bottom
        )
        .ignoresSafeArea()
    }
}

struct RunSmartLogoMark: View {
    var size: CGFloat = 34
    var filled = true
    var glow = true

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                .fill(
                    filled
                    ? LinearGradient(colors: [Color.accentLime, Color.accentPrimary], startPoint: .topLeading, endPoint: .bottomTrailing)
                    : LinearGradient(colors: [Color.surfaceCard, Color.accentPrimarySoft], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(
                    RoundedRectangle(cornerRadius: size * 0.30, style: .continuous)
                        .stroke(Color.accentPrimary.opacity(filled ? 0 : 0.45), lineWidth: max(1, size * 0.045))
                )

            Text("RS")
                .font(.system(size: size * 0.37, weight: .black, design: .rounded))
                .italic()
                .foregroundStyle(filled ? Color.onAccent : Color.accentPrimary)
                .offset(x: size * 0.01, y: -size * 0.02)

            Capsule(style: .continuous)
                .fill(filled ? Color.onAccent.opacity(0.9) : Color.accentPrimary)
                .frame(width: size * 0.50, height: max(2, size * 0.065))
                .rotationEffect(.degrees(-24))
                .offset(x: size * 0.10, y: size * 0.24)
        }
        .frame(width: size, height: size)
        .shadow(color: Color.accentPrimary.opacity(glow ? 0.18 : 0), radius: size * 0.24, y: size * 0.08)
    }
}

struct RunSmartIconMark: View {
    var size: CGFloat = 34
    var tint: Color = .accentPrimary
    var selected = false

    var body: some View {
        ZStack {
            Circle()
                .fill(selected ? tint : Color.surfaceCard)
                .overlay(Circle().stroke(tint.opacity(selected ? 0 : 0.45), lineWidth: 1))
            Text("RS")
                .font(.system(size: size * 0.28, weight: .black, design: .rounded))
                .foregroundStyle(selected ? Color.onAccent : tint)
            Capsule(style: .continuous)
                .fill(selected ? Color.onAccent.opacity(0.9) : tint)
                .frame(width: size * 0.34, height: max(2, size * 0.055))
                .rotationEffect(.degrees(-24))
                .offset(x: size * 0.05, y: size * 0.18)
        }
        .frame(width: size, height: size)
    }
}

struct RunSmartTopBar: View {
    var title: String?
    var showBrand = false
    var showSettings = false
    var onSettingsTap: (() -> Void)?

    var body: some View {
        HStack(spacing: 12) {
            if showBrand {
                RunSmartWordmark(mode: .compact, size: 36, glow: true)
            } else if let title {
                Text(title)
                    .font(.displayMD)
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            } else {
                RunSmartLogoMark(size: 34)
            }

            Spacer()

            if showSettings {
                Button(action: { onSettingsTap?() }) {
                    Image(systemName: "gearshape")
                        .font(.system(size: 24, weight: .semibold))
                        .foregroundStyle(Color.textSecondary)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Image(systemName: "bell")
                    .font(.system(size: 24, weight: .medium))
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 36, height: 44)
                    .overlay(alignment: .topTrailing) {
                        Circle()
                            .fill(Color.accentPrimary)
                            .frame(width: 9, height: 9)
                            .offset(x: -4, y: 9)
                    }
                CoachAvatar(size: 42)
            }
        }
        .frame(minHeight: 48)
    }
}

struct RunSmartPanel<Content: View>: View {
    var cornerRadius: CGFloat = 22
    var padding: CGFloat = 16
    var accent: Color? = nil
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Color.surfaceCard, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(accent.map { $0.opacity(0.35) } ?? Color.border, lineWidth: 1)
            )
    }
}

struct CoachGlowBadge: View {
    var symbol: String = "sparkles"
    var size: CGFloat = 52

    var body: some View {
        RunSmartIconMark(size: size, tint: .accentPrimary, selected: false)
            .shadow(color: Color.accentPrimary.opacity(0.18), radius: size * 0.2)
    }
}

struct MetricBars: View {
    var values: [CGFloat] = [0.25, 0.48, 0.66, 0.88, 0.50, 0.36, 0.72]
    var tint: Color = .accentPrimary

    var body: some View {
        HStack(alignment: .bottom, spacing: 5) {
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Capsule()
                    .fill(tint.opacity(value > 0.55 ? 0.92 : 0.48))
                    .frame(width: 4, height: max(5, value * 28))
            }
        }
        .frame(height: 30, alignment: .bottom)
    }
}

struct RunSmartSparkline: View {
    var values: [Double]
    var tint: Color = .accentPrimary

    var body: some View {
        GeometryReader { geo in
            let maxVal = values.max() ?? 1
            let minVal = values.min() ?? 0
            let range = max(maxVal - minVal, 1)
            let step = geo.size.width / CGFloat(max(values.count - 1, 1))

            Path { path in
                for (index, value) in values.enumerated() {
                    let x = CGFloat(index) * step
                    let y = geo.size.height * (1 - CGFloat((value - minVal) / range))
                    if index == 0 {
                        path.move(to: CGPoint(x: x, y: y))
                    } else {
                        path.addLine(to: CGPoint(x: x, y: y))
                    }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
        }
    }
}

struct RunSmartRoutePreview: View {
    var title: String?
    var showGPS = false
    var height: CGFloat = 132

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 18, style: .continuous)
                .fill(Color.surfaceElevated)

            GeometryReader { geo in
                let w = geo.size.width
                let h = geo.size.height

                Path { path in
                    for index in 0..<7 {
                        let y = h * (0.18 + CGFloat(index) * 0.11)
                        path.move(to: CGPoint(x: 0, y: y))
                        path.addLine(to: CGPoint(x: w, y: y + (index.isMultiple(of: 2) ? 16 : -10)))
                    }
                    for index in 0..<5 {
                        let x = w * (0.12 + CGFloat(index) * 0.20)
                        path.move(to: CGPoint(x: x, y: 0))
                        path.addLine(to: CGPoint(x: x + 22, y: h))
                    }
                }
                .stroke(Color.textPrimary.opacity(0.05), lineWidth: 2)

                Path { path in
                    path.move(to: CGPoint(x: w * 0.12, y: h * 0.78))
                    path.addCurve(to: CGPoint(x: w * 0.38, y: h * 0.58), control1: CGPoint(x: w * 0.20, y: h * 0.66), control2: CGPoint(x: w * 0.29, y: h * 0.61))
                    path.addCurve(to: CGPoint(x: w * 0.62, y: h * 0.46), control1: CGPoint(x: w * 0.48, y: h * 0.55), control2: CGPoint(x: w * 0.54, y: h * 0.51))
                    path.addCurve(to: CGPoint(x: w * 0.82, y: h * 0.17), control1: CGPoint(x: w * 0.74, y: h * 0.38), control2: CGPoint(x: w * 0.77, y: h * 0.22))
                }
                .stroke(Color.accentPrimary, style: StrokeStyle(lineWidth: 4.5, lineCap: .round, lineJoin: .round))

                Circle()
                    .fill(Color.accentSuccess)
                    .frame(width: 20, height: 20)
                    .position(x: w * 0.12, y: h * 0.78)
                Circle()
                    .fill(Color.textPrimary)
                    .frame(width: 15, height: 15)
                    .position(x: w * 0.82, y: h * 0.17)
            }
            .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))

            if let title {
                VStack {
                    HStack {
                        Label(title, systemImage: showGPS ? "location.fill" : "map")
                            .font(.caption.bold())
                            .foregroundStyle(Color.textPrimary)
                            .padding(.horizontal, 10)
                            .padding(.vertical, 7)
                            .background(Color.surfaceCard.opacity(0.94), in: Capsule())
                        Spacer()
                    }
                    Spacer()
                }
                .padding(10)
            }
        }
        .frame(height: height)
        .clipShape(RoundedRectangle(cornerRadius: 18, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 18, style: .continuous).stroke(Color.border.opacity(0.9), lineWidth: 1))
    }
}

struct HeroCard<Content: View>: View {
    var accent: Color = .accentPrimary
    var cornerRadius: CGFloat = RunSmartRadius.lg
    var padding: CGFloat = RunSmartSpacing.md
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background {
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .fill(Color.surfaceCard)
                    .overlay(
                        LinearGradient(
                            stops: [
                                .init(color: accent.opacity(0.12), location: 0),
                                .init(color: Color.surfaceCard.opacity(0), location: 0.6)
                            ],
                            startPoint: UnitPoint(x: 0.33, y: 0),
                            endPoint: UnitPoint(x: 0.67, y: 1)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
                    )
            }
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(accent.opacity(0.45), lineWidth: 1)
            )
    }
}

struct ContentCard<Content: View>: View {
    var cornerRadius: CGFloat = RunSmartRadius.lg
    var padding: CGFloat = RunSmartSpacing.md
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Color.surfaceCard, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                    .stroke(Color.border, lineWidth: 1)
            )
    }
}

struct CompactCard<Content: View>: View {
    var cornerRadius: CGFloat = RunSmartRadius.sm
    var padding: CGFloat = RunSmartSpacing.sm
    @ViewBuilder var content: Content

    var body: some View {
        content
            .padding(padding)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
    }
}

struct GlassCard<Content: View>: View {
    var cornerRadius: CGFloat = RunSmartRadius.lg
    var padding: CGFloat = RunSmartSpacing.md
    var glow: Color?
    @ViewBuilder var content: Content

    var body: some View {
        if let glow {
            HeroCard(accent: glow, cornerRadius: max(cornerRadius, RunSmartRadius.md), padding: padding) {
                content
            }
        } else {
            ContentCard(cornerRadius: cornerRadius, padding: padding) {
                content
            }
        }
    }
}

/// Primary pill button (DESIGN.md section 5). The name is kept from the dark theme.
struct NeonButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    var isDestructive = false

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.buttonLabel)
            .foregroundStyle(foreground)
            .padding(.vertical, 15)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 50)
            .background(background(isPressed: configuration.isPressed), in: Capsule(style: .continuous))
            .overlay(
                Capsule(style: .continuous)
                    .stroke(isDestructive && isEnabled ? Color.borderStrong : Color.clear, lineWidth: 1)
            )
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.74), value: configuration.isPressed)
    }

    private var foreground: Color {
        guard isEnabled else { return .textSecondary }
        return isDestructive ? .accentHeartText : .onAccent
    }

    private func background(isPressed: Bool) -> Color {
        guard isEnabled else { return .controlDisabled }
        if isDestructive { return isPressed ? .surfaceElevated : .surfaceCard }
        return isPressed ? .accentPrimaryPressed : .accentPrimary
    }
}

/// Loading spinner for a primary button. White on the berry fill; Night on the pale disabled
/// fill, where white would vanish (Codex review of #278).
struct ButtonSpinner: View {
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        ProgressView().tint(isEnabled ? Color.onAccent : Color.textPrimary)
    }
}

struct SectionLabel: View {
    var title: String
    var trailing: String?

    var body: some View {
        HStack {
            Text(title.uppercased())
                .font(.labelSM)
                .tracking(1.7)
                .foregroundStyle(Color.accentPrimary)
            Spacer()
            if let trailing {
                Text(trailing)
                    .font(.labelLG)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }
}

struct CoachAvatar: View {
    var size: CGFloat = 92
    var showBolt = false

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            Circle()
                .fill(
                    LinearGradient(colors: [Color.surfaceCard, Color.accentPrimarySoft], startPoint: .topLeading, endPoint: .bottomTrailing)
                )
                .overlay(
                    RunSmartLogoMark(size: size * 0.62, filled: false)
                )
                .overlay(
                    Circle()
                        .trim(from: 0.08, to: 0.9)
                        .stroke(
                            AngularGradient(colors: [Color.accentEnergy, Color.accentPrimary, Color.accentSuccess], center: .center),
                            style: StrokeStyle(lineWidth: max(2, size * 0.035), lineCap: .round)
                        )
                        .rotationEffect(.degrees(-72))
                )
                .frame(width: size, height: size)

            if showBolt {
                RunSmartIconMark(size: max(24, size * 0.28), tint: .accentPrimary, selected: true)
                    .offset(x: -2, y: -2)
            }
        }
    }
}

struct ProgressRing: View {
    var value: Double
    var lineWidth: CGFloat = 11
    var icon: String = "figure.run"
    var tint: Color = .accentPrimary

    var body: some View {
        ZStack {
            Circle()
                .stroke(Color.textPrimary.opacity(0.08), lineWidth: lineWidth)
            Circle()
                .trim(from: 0, to: value)
                .stroke(
                    AngularGradient(colors: [Color.accentSuccess, tint, Color.accentEnergy], center: .center),
                    style: StrokeStyle(lineWidth: lineWidth, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
            Image(systemName: icon)
                .font(.system(size: 28, weight: .black))
                .foregroundStyle(tint)
        }
    }
}

struct MetricPill: View {
    var symbol: String
    var text: String

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: symbol)
            Text(text)
                .monospacedDigit()
        }
        .font(.metricXS)
        .foregroundStyle(Color.textSecondary)
    }
}

struct MetricTileView: View {
    var metric: MetricTile

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 5) {
                Image(systemName: metric.symbol)
                Text(metric.title.uppercased())
            }
            .font(.labelSM)
            .tracking(1.1)
            .foregroundStyle(Color.textSecondary)

            HStack(alignment: .firstTextBaseline, spacing: 4) {
                Text(metric.value)
                    .font(.metric)
                    .monospacedDigit()
                    .foregroundStyle(Color.textPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                Text(metric.unit)
                    .font(.labelSM)
                    .foregroundStyle(metric.tint)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct RunSmartHeader: View {
    var title: String?
    var showLogo = false
    var showSettings = false
    var onSettingsTap: (() -> Void)?

    var body: some View {
        HStack {
            if showLogo {
                RunSmartWordmark(mode: .compact, size: 36, glow: true)
            }
            if let title {
                Text(title)
                    .font(.displayMD)
                    .foregroundStyle(Color.textPrimary)
            }
            Spacer()
            Group {
                if showSettings, let onSettingsTap {
                    Button(action: onSettingsTap) {
                        Image(systemName: "gearshape")
                            .font(.title3)
                            .foregroundStyle(Color.textPrimary.opacity(0.78))
                            .frame(width: 36, height: 36)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                } else {
                    Image(systemName: showSettings ? "gearshape" : "bell")
                        .font(.title3)
                        .foregroundStyle(Color.textPrimary.opacity(0.78))
                        .overlay(alignment: .topTrailing) {
                            if !showSettings {
                                Circle()
                                    .fill(Color.accentPrimary)
                                    .frame(width: 7, height: 7)
                                    .offset(x: 3, y: -3)
                            }
                        }
                }
            }
            if !showSettings {
                CoachAvatar(size: 38)
            }
        }
    }
}

/// Floating light tab bar (DESIGN.md section 5): equal tabs, line icons in a ringed circle,
/// berry fill on the selected tab. Run is an ordinary tab.
struct CustomTabBar: View {
    static let contentAvoidancePadding: CGFloat = 96

    @Binding var selectedTab: RunSmartTab
    var tabs: [RunSmartTab] = RunSmartTab.visibleTabs(isCoach: false)
    /// Unread counts shown on a tab (Story 3.2: coach feedback on Today). Zero shows nothing.
    var badges: [RunSmartTab: Int] = [:]

    var body: some View {
        HStack(alignment: .center, spacing: 0) {
            ForEach(tabs) { tab in
                Button {
                    guard selectedTab != tab else { return }
                    RunSmartHaptics.light()
                    withAnimation(.spring(response: 0.36, dampingFraction: 0.78)) {
                        selectedTab = tab
                    }
                } label: {
                    tabButton(tab, isSelected: selectedTab == tab)
                }
                .buttonStyle(.plain)
                .frame(maxWidth: .infinity)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 10)
        .background(
            RoundedRectangle(cornerRadius: 34, style: .continuous)
                .fill(Color.surfaceCard)
                .overlay(RoundedRectangle(cornerRadius: 34, style: .continuous).stroke(Color.border, lineWidth: 1))
        )
        .padding(.horizontal, 12)
        .padding(.bottom, 4)
    }

    static func glyph(for tab: RunSmartTab) -> String {
        tab == .run ? "play" : tab.symbol
    }

    private func tabButton(_ tab: RunSmartTab, isSelected: Bool) -> some View {
        VStack(spacing: 4) {
            ZStack {
                Circle()
                    .fill(isSelected ? Color.accentPrimary : Color.clear)
                    .overlay(Circle().stroke(isSelected ? Color.accentPrimary : Color.textPrimary.opacity(0.22), lineWidth: 1.5))
                Image(systemName: Self.glyph(for: tab))
                    .font(.system(size: 15, weight: .semibold))
                    .foregroundStyle(isSelected ? Color.onAccent : Color.textBody)
            }
            .frame(width: 34, height: 34)
            .overlay(alignment: .topTrailing) {
                if let count = badges[tab], count > 0 {
                    Text(count > 9 ? "9+" : "\(count)")
                        .font(.system(size: 11, weight: .bold))
                        .foregroundStyle(Color.onAccent)
                        .padding(.horizontal, 5)
                        .frame(minWidth: 18, minHeight: 18)
                        .background(Color.accentPrimary, in: Capsule())
                        .overlay(Capsule().stroke(Color.surfaceCard, lineWidth: 1.5))
                        .offset(x: 8, y: -4)
                        .accessibilityHidden(true)
                }
            }
            Text(tab.rawValue)
                .font(.tabLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                // Five labels share one row: past accessibility1 they would truncate, so the
                // large content viewer (long press) shows the label instead.
                .dynamicTypeSize(...DynamicTypeSize.accessibility1)
        }
        .foregroundStyle(isSelected ? Color.accentPrimary : Color.textTertiary)
        .frame(minHeight: 52)
        .contentShape(Rectangle())
        .accessibilityLabel(tab.rawValue)
        .accessibilityShowsLargeContentViewer {
            Label(tab.rawValue, systemImage: Self.glyph(for: tab))
        }
        .accessibilityValue(badges[tab].map { $0 > 0 ? "\($0) unread from your coach" : "" } ?? "")
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

struct SegmentedPillPicker<T: Hashable & CaseIterable & Identifiable>: View {
    var values: [T]
    @Binding var selection: T
    var label: (T) -> String

    init(values: [T], selection: Binding<T>, label: @escaping (T) -> String) {
        self.values = values
        self._selection = selection
        self.label = label
    }

    var body: some View {
        HStack(spacing: 4) {
            ForEach(values) { value in
                Button { selection = value } label: {
                    Text(label(value))
                        .font(.labelSM)
                        .tracking(0.6)
                        .foregroundStyle(selection == value ? Color.textPrimary : Color.textSecondary)
                        .frame(maxWidth: .infinity)
                        .padding(.vertical, 9)
                        .background(selection == value ? Color.surfaceCard : Color.surfaceElevated,
                                    in: Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(4)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.pill, style: .continuous))
    }
}

struct StatusChip: View {
    var text: String
    var symbol: String? = nil
    var tint: Color = .accentPrimary

    var body: some View {
        HStack(spacing: 5) {
            if let symbol {
                Image(systemName: symbol)
                    .font(.caption2.weight(.semibold))
            }
            Text(text)
                .font(.caption2.weight(.semibold))
        }
        .foregroundStyle(Color.chipText(for: tint))
        .padding(.horizontal, 10)
        .padding(.vertical, 5)
        .background(tint.opacity(0.14), in: Capsule())
    }
}

extension Color {
    /// Light chips need darker text than their fill tint (DESIGN.md section 5, Chips).
    static func chipText(for tint: Color) -> Color {
        switch tint {
        case .accentEnergy, .accentAmber: return .accentEnergyText
        case .accentRecovery: return .accentRecoveryText
        case .accentHeart: return .accentHeartText
        case .accentSuccess: return Color(rgbHex: 0x0F7A47)
        case .accentMagenta: return Color(rgbHex: 0x6D28D9)
        default: return tint
        }
    }
}

struct ParityMetricCard: View {
    var title: String
    var value: String
    var detail: String
    var symbol: String
    var tint: Color
    var values: [Double]

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Image(systemName: symbol)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                    Spacer()
                    Text(title.uppercased())
                        .font(.labelSM)
                        .tracking(0.8)
                        .foregroundStyle(Color.textSecondary)
                }
                Text(value)
                    .font(.headingMD)
                    .foregroundStyle(Color.textPrimary)
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                MiniSparkline(values: values, tint: tint)
                    .frame(height: 20)
            }
        }
    }
}

private struct MiniSparkline: View {
    var values: [Double]
    var tint: Color

    var body: some View {
        GeometryReader { geo in
            let maxVal = values.max() ?? 1
            let minVal = values.min() ?? 0
            let range = maxVal - minVal == 0 ? 1 : maxVal - minVal
            let step = geo.size.width / CGFloat(Swift.max(values.count - 1, 1))
            Path { path in
                for (i, v) in values.enumerated() {
                    let x = CGFloat(i) * step
                    let y = geo.size.height * (1 - CGFloat((v - minVal) / range))
                    if i == 0 { path.move(to: CGPoint(x: x, y: y)) }
                    else { path.addLine(to: CGPoint(x: x, y: y)) }
                }
            }
            .stroke(tint, style: StrokeStyle(lineWidth: 1.5, lineCap: .round, lineJoin: .round))
        }
    }
}

struct OrganicProgressRing: View {
    var value: Double
    var title: String
    var subtitle: String
    var tint: Color = .accentPrimary

    var body: some View {
        ZStack {
            ProgressRing(value: value, lineWidth: 8, tint: tint)
            VStack(spacing: 1) {
                Text(title)
                    .font(.labelLG)
                    .foregroundStyle(Color.textPrimary)
                Text(subtitle)
                    .font(.caption2)
                    .foregroundStyle(Color.textSecondary)
            }
        }
    }
}
