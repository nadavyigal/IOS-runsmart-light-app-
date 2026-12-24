import SwiftUI

/// Signed in, but the server does not answer and this phone has nothing saved to open with.
/// The app keeps trying behind this screen and moves on by itself when the server answers.
struct ConnectionNeededView: View {
    let onTryAgain: () -> Void
    let onSignOut: () async -> Void

    @State private var isTrying = false
    @State private var isSigningOut = false

    var body: some View {
        VStack(spacing: RunSmartSpacing.md) {
            Spacer()
            Image(systemName: "wifi.slash")
                .font(.system(size: 40, weight: .semibold))
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            Text("Can't reach CoachRunner")
                .font(.displayMD)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .accessibilityAddTraits(.isHeader)
            Text("Check your connection. Your plan and runs are safe in your account.")
                .font(.bodyMD)
                .foregroundStyle(Color.textSecondary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(isTrying ? "Trying…" : "Try again") {
                isTrying = true
                onTryAgain()
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(isTrying || isSigningOut)
            .accessibilityIdentifier("connectionNeeded.tryAgain")
            Button(isSigningOut ? "Signing out…" : "Sign out") {
                isSigningOut = true
                Task {
                    await onSignOut()
                    isSigningOut = false
                }
            }
            .buttonStyle(BoardTertiaryButtonStyle())
            .disabled(isSigningOut)
            .accessibilityIdentifier("connectionNeeded.signOut")
        }
        .padding(.horizontal, RunSmartSpacing.md)
        .padding(.bottom, 24)
        .task(id: isTrying) {
            guard isTrying else { return }
            try? await Task.sleep(for: .seconds(3))
            isTrying = false
        }
    }
}

/// One line under the Today header while the app runs on what this phone saved.
struct OfflineStatusLine: View {
    static let text = "Can't reach CoachRunner. Showing what this phone saved."

    var body: some View {
        Label(Self.text, systemImage: "wifi.slash")
            .font(.bodySM)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("today.offline")
    }
}

#Preview {
    ConnectionNeededView(onTryAgain: {}, onSignOut: {})
}
