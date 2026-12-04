import SwiftUI

struct RPESelector: View {
    @Binding var value: Int?

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                SectionLabel(title: "How did that feel?", trailing: value.map { "\($0)/10" } ?? "Not rated")
                HStack(spacing: 6) {
                    ForEach(1...10, id: \.self) { number in
                        Button { value = number } label: {
                            Text("\(number)")
                                .font(.caption.bold())
                                .foregroundStyle(value == number ? labelColor(for: number) : Color.textPrimary)
                                .frame(maxWidth: .infinity)
                                .frame(height: 36)
                                .background(value == number ? tint(for: number) : Color.surfaceElevated)
                                .clipShape(RoundedRectangle(cornerRadius: 9, style: .continuous))
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Rate effort \(number) out of 10")
                        .accessibilityAddTraits(value == number ? .isSelected : [])
                    }
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How did that feel?")
        .accessibilityValue(value.map { "\($0) out of 10" } ?? "Not rated")
    }

    // White only on the berry fill; the light blue and orange fills keep dark text for contrast.
    private func labelColor(for number: Int) -> Color {
        (4...7).contains(number) ? .onAccent : .textPrimary
    }

    private func tint(for number: Int) -> Color {
        switch number {
        case 1...3: return .accentRecovery
        case 4...7: return .accentPrimary
        default: return .accentEnergy
        }
    }
}
