import SwiftUI

/// P4.2: Profile's "Coaching" section. The plan-setup question ("How do you want to coach?", C2) and the
/// Group Plan settings (C3) moved here from the coach's athlete screen. The rules are unchanged: the
/// answer locks once saved, and athletes can join only after it (and, for a Group Plan, its settings).
struct CoachingSetupSection: View {
    @StateObject private var model: CoachPlanSetupModel

    init(repository: any CoachPlanRepository = SupabaseCoachPlanRepository()) {
        _model = StateObject(wrappedValue: CoachPlanSetupModel(repository: repository))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Coaching")
                .accessibilityAddTraits(.isHeader)
            if model.loadFailed {
                ContentCard {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("Couldn't load your coaching setup.")
                            .font(.bodyLGScaled)
                            .foregroundStyle(Color.textPrimary)
                        Button("Retry") { Task { await model.load() } }
                            .buttonStyle(NeonButtonStyle())
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else if !model.didLoad {
                ProgressView()
                    .tint(Color.accentPrimary)
                    .frame(maxWidth: .infinity, minHeight: 96)
                    .accessibilityLabel("Loading your coaching setup")
            } else {
                if model.showsLockedMode {
                    PlanModePickerView(
                        selection: .constant(model.mode), locked: true, notice: nil, errorMessage: nil,
                        isSaving: false, onContinue: {}
                    )
                } else {
                    PlanModePickerView(
                        selection: $model.pendingMode,
                        locked: false,
                        notice: GroupPlanRules.pilotNotice,
                        errorMessage: model.choiceError,
                        isSaving: model.isSavingChoice,
                        onContinue: { Task { await model.confirmChoice() } }
                    )
                }

                if model.showsGroupForm {
                    GroupPlanSettingsView(
                        initial: model.groupPlan,
                        savedMessage: model.savedMessage,
                        failureMessage: model.settingsError,
                        isSaving: model.isSavingSettings,
                        onSave: { settings in Task { await model.saveSettings(settings) } }
                    )
                    .id(model.groupPlan?.raceDateString() ?? "new-group-plan")
                } else if model.showsGroupMenu {
                    Button("Group plan settings") { model.openGroupSettings() }
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.accentPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("profile-group-plan-settings")
                }

                if let savedMessage = model.savedMessage, model.showsInvite {
                    Text(savedMessage)
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.accentSuccessText)
                        .accessibilityIdentifier("coach-group-plan-saved")
                }
            }
        }
        .task { await model.load() }
    }
}

/// P4.2: shown where athletes would be while the coach has not answered the plan-setup question.
struct CoachSetupPromptCard: View {
    let onOpenProfile: () -> Void

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(CoachSetupPromptCopy.title)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                Text(CoachSetupPromptCopy.body)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button(CoachSetupPromptCopy.button, action: onOpenProfile)
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityIdentifier("coach-setup-open-profile")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

enum CoachSetupPromptCopy {
    static let title = "Set up coaching"
    static let body = "Choose how you coach in Profile. Athletes can join after that."
    static let button = "Open Profile"
}
