import SwiftUI

/// A1 (enter a code), A3 or the v2 P8 (consent, C7.8), and A4 (group plan confirm).
/// Individual Plans still link on Share. A Group Plan links only after the plan exists.
struct JoinCoachView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.runSmartServices) private var services
    @Environment(\.floatingTabBarHeight) private var tabBarHeight
    @EnvironmentObject private var session: SupabaseSession
    @EnvironmentObject private var router: AppRouter
    @EnvironmentObject private var coachLinks: CoachLinkStore
    @EnvironmentObject private var coachV2Gate: CoachV2Gate

    @StateObject private var model: JoinCoachViewModel
    @FocusState private var isCodeFocused: Bool

    init(repository: any CoachLinkRepository = SupabaseCoachLinkRepository()) {
        _model = StateObject(wrappedValue: JoinCoachViewModel(repository: repository))
    }

    var body: some View {
        ScrollView {
            content.padding(20)
                .padding(.bottom, tabBarHeight)
        }
        .scrollDismissesKeyboard(.interactively)
        // F15: the choice stays on screen, above the tab bar, however long the text is.
        .safeAreaInset(edge: .bottom, spacing: 0) { pinnedActions }
        .onAppear {
            model.attachLivePlansIfNeeded(services: services, profile: { session.onboardingProfile })
            consumeInviteIfNeeded()
        }
        .onChange(of: coachLinks.pendingInvite) { _, _ in
            consumeInviteIfNeeded()
        }
    }

    @ViewBuilder
    private var content: some View {
        if !session.isAuthenticated {
            Text("Sign in to join a coach.")
                .font(.body)
                .foregroundStyle(Color.textSecondary)
        } else {
            switch model.phase {
            case .enterCode:
                codeEntry
            case .resolvingLink:
                consentSkeleton
            case .consent(let coach, _):
                consent(coach)
            case .groupConfirm(let confirm):
                groupConfirm(confirm)
            case .building(let coachName):
                building(coachName)
            }
        }
    }

    @ViewBuilder
    private var pinnedActions: some View {
        if session.isAuthenticated {
            switch model.phase {
            case .consent: actionBar(message: model.errorMessage) { consentActions }
            case .groupConfirm(let confirm): actionBar(message: model.groupFailureMessage) { groupActions(confirm) }
            case .enterCode, .resolvingLink, .building: EmptyView()
            }
        }
    }

    /// The message sits with the buttons, so a failed Share is seen without scrolling.
    private func actionBar(message: String?, @ViewBuilder _ actions: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            if let message {
                Text(message)
                    .font(.callout)
                    .foregroundStyle(Color.accentHeartText)
                    .fixedSize(horizontal: false, vertical: true)
            }
            actions()
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 12)
        .padding(.bottom, tabBarHeight)
        .background(alignment: .top) {
            Color.surfaceBase
                .overlay(alignment: .top) { Divider().overlay(Color.border) }
                .ignoresSafeArea(edges: .bottom)
        }
    }

    /// One-shot. A valid link fills the code and looks it up; a bad link shows the hint.
    private func consumeInviteIfNeeded() {
        guard let pending = coachLinks.pendingInvite else { return }
        coachLinks.pendingInvite = nil
        model.consumePendingInvite(pending)
        guard case .code = pending else { return }
        let athleteID = session.isAuthenticated ? session.currentUserID : nil
        Task { await model.resolveFromLink(athleteID: athleteID) }
    }

    private var codeEntry: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text("Join a coach")
                .font(.displayMDScaled)
            TextField("Enter code", text: $model.code)
                .focused($isCodeFocused)
                .textInputAutocapitalization(.characters)
                .autocorrectionDisabled()
                .padding(14)
                .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .disabled(model.isWorking)
                .accessibilityLabel("Enter code")

            if model.showsEntryHint {
                Text(CoachConsentCopy.unresolvedLinkHint)
                    .font(.callout)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("Enter your coach's code")
            }

            // System paste control. iOS titles it "Paste"; the accessibility name is the story's "Paste code".
            // Reading UIPasteboard here would show the silent-paste warning, so this control is the only reader.
            PasteButton(payloadType: String.self) { strings in
                guard let text = strings.first else { return }
                model.applyPastedText(text)
            }
            .accessibilityLabel("Paste code")

            if let errorMessage = model.errorMessage {
                Text(errorMessage)
                    .font(.callout)
                    .foregroundStyle(Color.accentHeartText)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Button {
                isCodeFocused = false
                let athleteID = session.isAuthenticated ? session.currentUserID : nil
                Task { await model.continueTapped(athleteID: athleteID) }
            } label: {
                if model.isWorking {
                    ProgressView()
                } else {
                    Text("Continue")
                }
            }
            .buttonStyle(NeonButtonStyle())
            .disabled(model.isWorking)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    /// Placeholder of A3 while lookup_invite runs for a link. The typed Continue path keeps its spinner.
    private var consentSkeleton: some View {
        VStack(alignment: .leading, spacing: 16) {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.surfaceElevated)
                .frame(width: 220, height: 28)
            VStack(alignment: .leading, spacing: 8) {
                ForEach(0..<6, id: \.self) { _ in
                    RoundedRectangle(cornerRadius: 4, style: .continuous)
                        .fill(Color.surfaceElevated)
                        .frame(maxWidth: .infinity)
                        .frame(height: 14)
                }
            }
            HStack(spacing: 12) {
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.surfaceElevated)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
                RoundedRectangle(cornerRadius: 12, style: .continuous)
                    .fill(Color.surfaceElevated)
                    .frame(maxWidth: .infinity)
                    .frame(height: 48)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Loading coach")
    }

    private func consent(_ coach: CoachLookup) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            // C8.14 AC2: which of the coach's clubs this code joins.
            if coachV2Gate.isEnabled, let group = coach.groupName {
                Text(CoachConsentCopy.groupTitle(coach: coach.displayName, group: group))
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.accentPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("join-coach-group-title")
            }
            Text(CoachConsentCopy.title(coach: coach.displayName))
                .font(.displayMDScaled)
            Text(CoachConsentCopy.benefit(coach: coach.displayName))
                .font(.bodyLGScaled)
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            // C7.8: the v2 copy (P8) only when the server said it applies to this coach.
            Text(coach.consentVersion >= 2
                 ? CoachConsentCopy.v2Body(coach: coach.displayName)
                 : CoachConsentCopy.body(coach: coach.displayName))
                .font(.body)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func groupConfirm(_ confirm: GroupPlanConfirm) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(GroupPlanConfirmCopy.title(coach: confirm.coach.displayName))
                .font(.displayMDScaled)
            Text(GroupPlanConfirmCopy.detailsLine(confirm.settings, calendar: model.calendar))
                .font(.body)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let replacement = confirm.replacement {
                Text(replacement)
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var consentActions: some View {
        HStack(spacing: 12) {
            Button {
                guard let athleteID = session.currentUserID else { return }
                Task {
                    await model.share(athleteID: athleteID)
                    finishIfJoined(athleteID: athleteID)
                }
            } label: {
                Text("Share")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textPrimary)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.border, lineWidth: 1))
            .disabled(model.isWorking)
            .accessibilityLabel("Share")

            Button {
                model.notNow()
            } label: {
                Text("Not now")
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textPrimary)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.border, lineWidth: 1))
            .disabled(model.isWorking)
            .accessibilityLabel("Not now")
        }
    }

    private func groupActions(_ confirm: GroupPlanConfirm) -> some View {
        HStack(spacing: 12) {
            Button {
                guard let athleteID = session.currentUserID else { return }
                Task {
                    await model.useGroupPlan(athleteID: athleteID)
                    finishIfJoined(athleteID: athleteID)
                }
            } label: {
                Group {
                    if model.isWorking {
                        ProgressView()
                    } else if confirm.failure == nil {
                        Text(GroupPlanConfirmCopy.useButton(coach: confirm.coach.displayName))
                    } else {
                        Text(GroupPlanConfirmCopy.retry)
                    }
                }
                .font(.body.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textPrimary)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.border, lineWidth: 1))
            .disabled(model.isWorking)
            .accessibilityLabel(confirm.failure == nil
                ? GroupPlanConfirmCopy.useButton(coach: confirm.coach.displayName)
                : GroupPlanConfirmCopy.retry)

            Button {
                model.cancelGroupPlan()
            } label: {
                Text(GroupPlanConfirmCopy.cancel)
                    .font(.body.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 48)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.textPrimary)
            .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).stroke(Color.border, lineWidth: 1))
            .disabled(model.isWorking)
            .accessibilityLabel(GroupPlanConfirmCopy.cancel)
        }
    }

    private func building(_ coachName: String) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(GroupPlanConfirmCopy.title(coach: coachName))
                .font(.displayMDScaled)
            HStack(spacing: 12) {
                ProgressView()
                Text(GroupPlanConfirmCopy.building)
                    .font(.body)
                    .foregroundStyle(Color.textSecondary)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(GroupPlanConfirmCopy.building)
    }

    private func finishIfJoined(athleteID: UUID) {
        guard session.isAuthenticated, session.currentUserID == athleteID,
              let link = model.joinedCoach else { return }
        coachLinks.noteJoined(link, userID: athleteID)
        router.selectedTab = model.followUp == .buildMyPlan ? .plan : .today
        dismiss()
    }
}
