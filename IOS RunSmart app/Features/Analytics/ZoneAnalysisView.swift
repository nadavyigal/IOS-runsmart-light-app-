import SwiftUI

/// Time in heart-rate zones needs a heart-rate stream per run and the runner's
/// own zones. Neither is computed yet (analytics Stage 4), so this screen shows
/// what is missing instead of example percentages.
struct ZoneAnalysisView: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HeroCard(accent: .accentHeart) {
                VStack(alignment: .leading, spacing: 12) {
                    SectionLabel(title: "Zone analysis")
                    Text("Effort distribution")
                        .font(.headingLG)
                    Text("See how much of your running happens in each heart-rate zone.")
                        .font(.bodyMD)
                        .foregroundStyle(Color.textSecondary)
                }
            }

            ContentCard {
                VStack(alignment: .leading, spacing: 10) {
                    Label("Not enough data yet", systemImage: "heart.text.square")
                        .font(.bodyMD.weight(.semibold))
                    Text(ZoneAnalysisView.emptyStateDetail)
                        .font(.bodyMD)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityElement(children: .combine)
            }
        }
    }

    static let emptyStateDetail =
        "This needs heart-rate data recorded during your runs and your personal heart-rate zones. It will appear here once both are available."
}
