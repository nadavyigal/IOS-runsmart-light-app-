import SwiftUI

/// P4.2: Profile's "Coaching" section. C8.14: the coach's clubs, each with its own name, Plan Mode,
/// settings and invite code. A server without clubs (M11 not applied) keeps the Story 1.7 setup: the
/// plan-setup question (C2) and the Group Plan settings (C3).
struct CoachingSetupSection: View {
    @EnvironmentObject private var coachV2Gate: CoachV2Gate
    @StateObject private var model: CoachPlanSetupModel
    @StateObject private var clubs: CoachClubsModel

    init(repository: any CoachPlanRepository = SupabaseCoachPlanRepository(),
         clubRepository: any CoachClubRepository = SupabaseCoachClubRepository()) {
        _model = StateObject(wrappedValue: CoachPlanSetupModel(repository: repository))
        _clubs = StateObject(wrappedValue: CoachClubsModel(repository: clubRepository))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            SectionLabel(title: "Coaching")
                .accessibilityAddTraits(.isHeader)
            // C8.14 clubs stay behind the same Coach v2 gate as the editor and templates.
            if !coachV2Gate.isEnabled {
                planSetup
            } else {
                switch clubs.state {
                case .loading:
                    ProgressView()
                        .tint(Color.accentPrimary)
                        .frame(maxWidth: .infinity, minHeight: 96)
                        .accessibilityLabel("Loading your clubs")
                case .failed:
                    ContentCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(CoachClubCopy.loadFailed)
                                .font(.bodyLGScaled)
                                .foregroundStyle(Color.textPrimary)
                            Button("Retry") { Task { await clubs.load() } }
                                .buttonStyle(NeonButtonStyle())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                case .loaded:
                    CoachClubListView(model: clubs)
                case .unavailable:
                    planSetup
                }
            }
        }
        .task {
            guard coachV2Gate.isEnabled else {
                await model.load()
                return
            }
            await clubs.load()
            if clubs.state == .unavailable { await model.load() }
        }
    }

    /// Story 1.7's setup, for a server without clubs.
    @ViewBuilder
    private var planSetup: some View {
        VStack(alignment: .leading, spacing: 12) {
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
                        notice: nil,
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
