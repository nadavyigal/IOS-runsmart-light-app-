import SwiftUI

/// C2. Two radios, disabled after the save succeeds. Only shown when the server has no clubs (M11 not
/// applied), where Story 1.7's `set_plan_mode` still refuses a second choice.
struct PlanModePickerView: View {
    @Binding var selection: CoachPlanMode?
    var locked: Bool
    var notice: String?
    var errorMessage: String?
    var isSaving: Bool
    var onContinue: () -> Void

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 14) {
                Text("How do you want to coach?")
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                ForEach(CoachPlanMode.allCases, id: \.self) { mode in
                    Button {
                        selection = mode
                    } label: {
                        HStack(alignment: .top, spacing: 12) {
                            Image(systemName: selection == mode ? "largecircle.fill.circle" : "circle")
                                .font(.bodyLGScaled)
                                .foregroundStyle(selection == mode ? Color.accentPrimary : Color.textSecondary)
                                .padding(.top, 2)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(mode.title)
                                    .font(.bodyLGScaled.weight(.semibold))
                                    .foregroundStyle(Color.textPrimary)
                                Text(mode.explanation)
                                    .font(.bodyMDScaled)
                                    .foregroundStyle(Color.textSecondary)
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                            Spacer(minLength: 0)
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(locked)
                    .accessibilityIdentifier("coach-plan-mode-\(mode.rawValue)")
                }

                if !locked, let notice {
                    Text(notice)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coach-plan-mode-notice")
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coach-plan-mode-error")
                }

                if !locked {
                    Button(action: onContinue) {
                        HStack {
                            if isSaving {
                                ButtonSpinner()
                            }
                            Text("Continue")
                        }
                    }
                    .buttonStyle(NeonButtonStyle())
                    .disabled(selection == nil || isSaving)
                    .accessibilityIdentifier("coach-plan-mode-continue")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}
