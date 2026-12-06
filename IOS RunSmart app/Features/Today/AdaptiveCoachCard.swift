import SwiftUI

/// Production Adaptive Coach card: proactively proposes a Flex Week reshape
/// when AdaptiveCoachPolicy fires. Visibility is governed entirely by
/// AdaptiveCoachPresentation (feature flag AND prompt) — no DEBUG gate; the
/// flag ships OFF via RUNSMART_ADAPTIVE_COACH_ENABLED = NO.
struct AdaptiveCoachCard: View {
    let prompt: AdaptiveCoachPrompt
    let onReview: () -> Void
    let onDismiss: () -> Void
    @Environment(\.coachAssistantActive) private var coachAssistantActive

    var body: some View {
        // Board nudge row (TodayAthlete): calendar glyph, one line, berry "Review", plus a dismiss.
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: "calendar")
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(Color.accentPrimary)
                .padding(.top, 2)
                .accessibilityHidden(true)

            Button(action: onReview) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(prompt.headline)
                        .font(.bodySM.weight(.bold))
                        .foregroundStyle(Color.textPrimary)
                    Text(prompt.detail)
                        .font(.bodySM)
                        .foregroundStyle(Color.textBody)
                        .fixedSize(horizontal: false, vertical: true)
                    Text("Review")
                        .font(.bodySM.weight(.bold))
                        .foregroundStyle(Color.accentPrimary)
                        .padding(.top, 2)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("\(prompt.headline). \(prompt.detail)")
            .accessibilityHint("Review adjusted week. Nothing changes until you approve it.")
            .accessibilityIdentifier("adaptiveCoach.review")

            Button(action: onDismiss) {
                Image(systemName: "xmark")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(Color.textTertiary)
                    .frame(width: 44, height: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .padding(.top, -12)
            .padding(.trailing, -12)
            .accessibilityLabel(CoachAssistantCopy.apply("Dismiss adaptive coach suggestion", assistant: coachAssistantActive))
            .accessibilityIdentifier("adaptiveCoach.dismiss")
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 12)
        .background(Color.accentPrimary.opacity(0.06), in: RoundedRectangle(cornerRadius: RunSmartRadius.tile, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: RunSmartRadius.tile, style: .continuous)
                .stroke(Color.accentPrimary.opacity(0.18), lineWidth: 1)
        )
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("adaptiveCoach.card")
    }
}

#Preview("Adaptive Coach Card") {
    ZStack {
        RunSmartBackground(context: .today(readiness: 72))
            .ignoresSafeArea()
        AdaptiveCoachCard(
            prompt: AdaptiveCoachPrompt(
                trigger: .missedWorkout,
                headline: "Missed Tempo Run?",
                detail: "I can reshape the rest of this week so you stay on track — nothing changes until you approve it.",
                reason: .tired
            ),
            onReview: {},
            onDismiss: {}
        )
        .padding(18)
    }
    .preferredColorScheme(.light)
}
