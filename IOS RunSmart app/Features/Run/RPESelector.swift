import SwiftUI

/// Effort 1 to 10 (board AuPostRun): two rows of 48 pt keys, the picked one berry.
struct RPESelector: View {
    @Binding var value: Int?

    private let columns = Array(repeating: GridItem(.flexible(), spacing: 8), count: 5)

    var body: some View {
        ContentCard(padding: 18) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(alignment: .firstTextBaseline) {
                    Text("How hard was it?")
                        .font(.headingMD.weight(.bold))
                        .foregroundStyle(Color.textPrimary)
                    Spacer(minLength: 8)
                    Text(value.map { "\($0) · \(Self.word(for: $0))" } ?? "Not rated")
                        .font(.bodySM.weight(.semibold))
                        .foregroundStyle(value == nil ? Color.textSecondary : Color.accentPrimary)
                }
                LazyVGrid(columns: columns, spacing: 8) {
                    ForEach(1...10, id: \.self) { number in
                        Button { value = number } label: {
                            Text("\(number)")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(value == number ? Color.onAccent : Color.textPrimary)
                                .frame(maxWidth: .infinity, minHeight: 48)
                                .background(
                                    value == number ? Color.accentPrimary : Color.surfaceCard,
                                    in: RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous)
                                )
                                .overlay(
                                    RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous)
                                        .stroke(value == number ? Color.clear : Color.borderStrong, lineWidth: 1)
                                )
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Rate effort \(number) out of 10")
                        .accessibilityAddTraits(value == number ? .isSelected : [])
                    }
                }
                HStack {
                    Text("1 very easy")
                    Spacer()
                    Text("10 all out")
                }
                .font(.labelLG.weight(.regular))
                .foregroundStyle(Color.textSecondary)
                .accessibilityHidden(true)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("How hard was it?")
        .accessibilityValue(value.map { "\($0) out of 10" } ?? "Not rated")
    }

    static func word(for number: Int) -> String {
        switch number {
        case 1...2: return "very easy"
        case 3...4: return "easy"
        case 5...6: return "moderate"
        case 7...8: return "hard"
        default: return "all out"
        }
    }
}
