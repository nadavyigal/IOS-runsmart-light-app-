import SwiftUI

enum RunSmartBrand {
    static let appName = "CoachRunner"
    static let promise = "Premium AI running coach"
    static let primaryLime = Color.accentPrimary
    static let background = Color.surfaceBase
    static let card = Color.surfaceDeepCard
    static let secondaryCard = Color.surfaceGreenBlack
    static let textPrimary = Color.textPrimary
    static let textSecondary = Color.textSecondary
    static let success = Color.accentPrimary
    static let warning = Color.accentAmber
    static let recovery = Color.accentRecovery
    static let error = Color.accentHeart
}

enum RunSmartBrandMode {
    case iconOnly
    case compact
    case full
}

/// Horizontal lockup, colour on light. `size` is the height of its mark area.
struct RunSmartLockup: View {
    var size: CGFloat = 46

    var body: some View {
        // The exported art includes its clear space, so it is taller than `size`.
        // Never below the 120 pt minimum width.
        Image("BrandLockup")
            .resizable()
            .scaledToFit()
            .frame(width: max(120, size * 4))
            .accessibilityLabel(RunSmartBrand.appName)
    }
}

struct RunSmartWordmark: View {
    var mode: RunSmartBrandMode = .full
    var size: CGFloat = 46

    var body: some View {
        if mode == .iconOnly {
            RunSmartLogoMark(size: size)
                .accessibilityHidden(false)
                .accessibilityLabel(RunSmartBrand.appName)
        } else {
            RunSmartLockup(size: size)
        }
    }
}

struct RunSmartAppBadge: View {
    var mode: RunSmartBrandMode = .compact
    var size: CGFloat = 58

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            RunSmartWordmark(mode: mode, size: size)
            if mode == .full {
                Text(RunSmartBrand.promise.uppercased())
                    .font(.labelSM)
                    .foregroundStyle(Color.accentPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.78)
            }
        }
    }
}

struct RunSmartLaunchLogo: View {
    var body: some View {
        // Same picture and size as the system launch screen.
        Image("LaunchMarkLight")
            .accessibilityLabel(RunSmartBrand.appName)
    }
}

struct RunSmartBrandHeader: View {
    var subtitle: String?
    var compact = false

    var body: some View {
        HStack(spacing: 12) {
            RunSmartWordmark(mode: compact ? .compact : .full, size: compact ? 34 : 42)
            Spacer(minLength: 10)
            if let subtitle, !compact {
                Text(subtitle)
                    .font(.labelSM)
                    .foregroundStyle(Color.accentPrimary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
            }
        }
        .frame(minHeight: compact ? 44 : 54)
    }
}

struct RunSmartLaunchView: View {
    @State private var animate = false

    var body: some View {
        ZStack {
            RunSmartBackground(context: .neutral)

            VStack(spacing: 26) {
                RunSmartLaunchLogo()
                    .scaleEffect(animate ? 1 : 0.95)
                    .opacity(animate ? 1 : 0.88)

                Capsule()
                    .fill(
                        LinearGradient(
                            colors: [.clear, Color.accentPrimary, .clear],
                            startPoint: .leading,
                            endPoint: .trailing
                        )
                    )
                    .frame(width: 168, height: 3)
                    .offset(x: animate ? 42 : -42)
                    .opacity(animate ? 0.95 : 0.35)
            }
        }
        .onAppear {
            withAnimation(.easeInOut(duration: 0.9).repeatForever(autoreverses: true)) {
                animate = true
            }
        }
    }
}

struct RunSmartMetricCard: View {
    var title: String
    var value: String
    var unit: String
    var symbol: String
    var tint: Color = .accentPrimary

    var body: some View {
        RunSmartPanel(cornerRadius: 18, padding: 14, accent: tint) {
            VStack(alignment: .leading, spacing: 8) {
                Label(title.uppercased(), systemImage: symbol)
                    .font(.labelSM)
                    .foregroundStyle(Color.textSecondary)
                    .lineLimit(1)
                    .minimumScaleFactor(0.72)
                HStack(alignment: .firstTextBaseline, spacing: 4) {
                    Text(value)
                        .font(.metric)
                        .monospacedDigit()
                    Text(unit)
                        .font(.caption.weight(.semibold))
                        .foregroundStyle(tint)
                }
                .foregroundStyle(Color.textPrimary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

struct RunSmartPrimaryButton<Label: View>: View {
    var action: () -> Void
    @ViewBuilder var label: Label

    var body: some View {
        Button(action: action) {
            label
                .font(.buttonLabel)
                .foregroundStyle(Color.onAccent)
                .frame(maxWidth: .infinity)
                .frame(height: 54)
                .background(
                    LinearGradient(colors: [Color.accentPrimary, Color.accentLime], startPoint: .leading, endPoint: .trailing),
                    in: RoundedRectangle(cornerRadius: 18, style: .continuous)
                )
                .shadow(color: Color.accentPrimary.opacity(0.36), radius: 18)
        }
        .buttonStyle(.plain)
    }
}
