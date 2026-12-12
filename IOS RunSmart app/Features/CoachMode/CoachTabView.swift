import SwiftUI
import UIKit

/// The coach's Athletes screen: the roster and, without clubs, the invite (C4). With clubs (C8.14)
/// the roster shows once a club exists; the setup prompt stays until then. On a server without
/// clubs, Plan Mode is still the gate. The question itself is in Profile, and Coach Today is on the Today tab.
struct CoachTabView: View {
    @StateObject private var model: CoachPlanSetupModel
    /// C8.14: the roster's club filter. Stays unavailable on a server without clubs.
    @StateObject private var clubs = CoachClubsModel()

    @State private var showsWelcomeEditor = false
    @State private var showsWelcomeHint = false
    /// C7.14: T5, the coach's notification settings.
    @State private var showsNotifications = false
    /// C8.10: B8 templates. v2 only.
    @State private var showsTemplates = false
    /// C8.11: B9 assign to several athletes. v2 only.
    @State private var showsAssign = false
    /// The coach's own name (`coach_profiles.display_name`), read with the welcome settings.
    /// nil until loaded; "" when the coach has no real name yet.
    @State private var coachName: String?
    @State private var showsNameEditor = false
    /// C7.10: a coach push opens an athlete from code. P4.3: the path lives in the shell, so leaving
    /// for My plan and coming back keeps the open athlete.
    @Bindable var navigation: CoachAthletesNavigation
    @Environment(\.scenePhase) private var scenePhase
    /// C7.10: a tapped coach push sets `pendingCoachDestination`.
    @EnvironmentObject private var router: AppRouter

    private let welcomeService = SupabaseCoachWelcomeService()
    private let welcomeHint = CoachWelcomeHint()

    let ownerID: UUID
    @ObservedObject var athletes: CoachAthleteListModel

    init(ownerID: UUID, athletes: CoachAthleteListModel, navigation: CoachAthletesNavigation,
         repository: any CoachPlanRepository = SupabaseCoachPlanRepository()) {
        self.ownerID = ownerID
        self.athletes = athletes
        self.navigation = navigation
        _model = StateObject(wrappedValue: CoachPlanSetupModel(repository: repository))
    }

    var body: some View {
        if RunSmartFeatures.coachModeEnabled {
            // P4.2 / P4.3: hold a restored path until Plan Mode has loaded, so group-plan delete
            // wording and the detail use the resolved mode.
            NavigationStack(path: stackPath) {
                coachScreen
                    .navigationDestination(for: CoachAthleteDestination.self) { athlete in
                        // C7.11: a removed athlete leaves the roster as soon as the detail closes.
                        CoachAthleteDetailView(destination: athlete, isGroupPlan: CoachAthleteGate.isGroupPlan(clubs: clubs, setup: model, clubsEnabled: athletes.coachV2 == .on),
                                               onRemoved: {
                            Task { await athletes.refresh(owner: ownerID) }
                        })
                            // C7.2: opening the detail marks the athlete seen, from Today or the roster.
                            // `markSeen` does nothing unless v2 is on.
                            .onAppear { if athlete.coachV2 { athletes.markSeen(athlete.athleteID) } }
                    }
                    .toolbar(.hidden, for: .navigationBar)
            }
            .onAppear {
                // A new owner starts on the list; then any waiting push or summary applies.
                navigation.prepare(for: ownerID)
                openPendingPush()
                openPendingFilter()
            }
            .onChange(of: model.didLoad) { _, loaded in
                if loaded {
                    openPendingPush()
                    openPendingFilter()
                }
            }
            .onChange(of: clubs.state) { _, _ in
                if CoachAthleteGate.navigationReady(clubs: clubs, setup: model, clubsEnabled: athletes.coachV2 == .on) {
                    openPendingPush()
                    openPendingFilter()
                }
            }
            .onChange(of: router.pendingCoachDestination) { _, _ in openPendingPush() }
            .onChange(of: router.coachPlanResolved) { _, _ in openPendingPush() }
            .onChange(of: router.pendingCoachTodayFilter) { _, _ in openPendingFilter() }
        }
    }

    /// Empty until setup has loaded, so a restored athlete does not open with the wrong plan mode.
    private var stackPath: Binding<NavigationPath> {
        Binding(
            get: {
                CoachAthleteGate.navigationReady(clubs: clubs, setup: model, clubsEnabled: athletes.coachV2 == .on) ? navigation.path : NavigationPath()
            },
            set: { newValue in
                if CoachAthleteGate.navigationReady(clubs: clubs, setup: model, clubsEnabled: athletes.coachV2 == .on) { navigation.path = newValue }
            }
        )
    }

    private var showsRoster: Bool { CoachAthleteGate.showsRoster(clubs: clubs, setup: model, clubsEnabled: athletes.coachV2 == .on) }

    /// C7.10 AC8: a tapped coach push opens that athlete (day detail when the push names a day).
    /// Waits until the shell knows whether the list lives on Coach or Plan (P4.1).
    private func openPendingPush() {
        guard let destination = router.takePendingCoachDestination() else { return }
        var fresh = NavigationPath()
        fresh.append(destination)
        navigation.path = fresh
    }

    /// C7.6 AC5: a tapped evening summary pops to Coach Today and filters it to "Missed today" (T2).
    private func openPendingFilter() {
        guard let filter = router.pendingCoachTodayFilter else { return }
        router.pendingCoachTodayFilter = nil
        navigation.path = NavigationPath()
        athletes.todayFilter = filter
    }

    private var coachScreen: some View {
        ScrollView(showsIndicators: false) {
            LazyVStack(alignment: .leading, spacing: 14) {
                header
                if let coachName, CoachDisplayName.resolved(coachName) == nil {
                    CoachDisplayNameCard(onAdd: { showsNameEditor = true })
                }

                if showsWelcomeHint {
                    ContentCard {
                        Button(action: openWelcomeEditor) {
                            Label("Add a welcome for new athletes", systemImage: "hand.wave")
                                .font(.bodyMDScaled.weight(.semibold))
                                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        }
                        .buttonStyle(.plain)
                        .foregroundStyle(Color.accentPrimary)
                    }
                }

                switch CoachAthleteGate.surface(clubs: clubs, setup: model, clubsEnabled: athletes.coachV2 == .on) {
                case .loading:
                    ProgressView()
                        .tint(Color.accentPrimary)
                        .frame(maxWidth: .infinity, minHeight: 96)
                        .accessibilityLabel("Loading athletes")
                case .roster:
                    CoachAthleteList(model: athletes, ownerID: ownerID, clubFilter: clubFilter) {
                        await athletes.refresh(owner: ownerID)
                    }
                    if !clubs.isAvailable {
                        CoachInviteSection().id("coach-invite")
                    }
                case .setupPrompt:
                    // P4.2: the plan-setup question (and Group Plan settings) moved to Profile.
                    // C8.14: an empty club list uses the same prompt; Profile's club create is the path.
                    CoachSetupPromptCard(onOpenProfile: { router.selectedTab = .profile })
                case .setupFailed:
                    loadFailure
                    if athletes.ownerID == ownerID, athletes.updatedAt != nil {
                        CoachAthleteList(model: athletes, ownerID: ownerID, planSetupUnavailable: true) {
                            await athletes.refresh(owner: ownerID)
                        }
                    }
                case .clubsFailed:
                    ContentCard {
                        VStack(alignment: .leading, spacing: 12) {
                            Text(CoachClubCopy.loadFailed)
                                .font(.bodyLGScaled)
                                .foregroundStyle(Color.textPrimary)
                            Button("Retry") { Task { await clubs.load(includingNames: false) } }
                                .buttonStyle(NeonButtonStyle())
                        }
                        .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
            }
            .padding(.horizontal, 18)
            .padding(.top, 14)
            .padding(.bottom, 140)
        }
        .task {
            async let setup: Void = model.load()
            async let clubList: Void = clubs.load(includingNames: false)
            _ = await (setup, clubList)
        }
        .task {
            if let settings = try? await welcomeService.settings(athleteID: nil), !Task.isCancelled {
                coachName = CoachDisplayName.resolved(settings.coachName) ?? ""
                showsWelcomeHint = welcomeHint.shouldShow(ownerID: ownerID, savedText: settings.savedText)
            }
        }
        .sheet(isPresented: $showsWelcomeEditor) {
            CoachWelcomeEditor(service: welcomeService)
        }
        .sheet(isPresented: $showsNotifications) {
            CoachNotificationSettingsView()
        }
        .sheet(isPresented: $showsAssign) {
            CoachAssignView(model: CoachAssignModel())
        }
        .sheet(isPresented: $showsTemplates) {
            CoachTemplatesView(model: CoachTemplatesModel())
        }
        .sheet(isPresented: $showsNameEditor) {
            CoachDisplayNameSheet(currentName: coachName) { saved in coachName = saved }
        }
        .task(id: showsRoster) {
            if showsRoster { await athletes.refresh(owner: ownerID) }
        }
        .refreshable {
            await clubs.load(includingNames: false)
            if showsRoster { await athletes.refresh(owner: ownerID) }
        }
        // P4.2: the 5 minute check and the Today analytics moved to `CoachTodayHost` with Coach Today.
        .onChange(of: scenePhase) { _, phase in
            // Back from the background: refresh and show it. Flag-off keeps the 1.2.6 behavior.
            if phase == .active, athletes.coachV2 == .on, showsRoster {
                Task { await athletes.refresh(owner: ownerID) }
            }
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            RunSmartTopBar(title: "Athletes")
            Menu {
                if model.showsGroupMenu || (athletes.coachV2 == .on && clubs.isAvailable && CoachAthleteGate.isGroupPlan(clubs: clubs, setup: model)) {
                    // P4.2: the settings form lives in Profile, under Coaching.
                    Button("Group plan settings") { router.selectedTab = .profile }
                }
                Button("Your name") { showsNameEditor = true }
                Button("Welcome note", action: openWelcomeEditor)
                // C7.14 (T5): v2 only. Flag-off keeps the 1.2.6 menu.
                if athletes.coachV2 == .on {
                    Button(NotificationSettingsCopy.title) { showsNotifications = true }
                    // C8.10 (B8): templates are a v2 coach tool.
                    Button(CoachTemplateCopy.title) { showsTemplates = true }
                        .accessibilityIdentifier("coach-tab-templates")
                    // C8.11 (B9): "+ Workout for several athletes".
                    Button {
                        showsAssign = true
                    } label: {
                        Label(CoachAssignCopy.menuItem, systemImage: "plus")
                    }
                    .accessibilityIdentifier("coach-tab-assign")
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.title3)
                    .foregroundStyle(Color.textSecondary)
                    .frame(width: 44, height: 44)
            }
            .accessibilityLabel("Coach menu")
            .accessibilityIdentifier("coach-tab-menu")
        }
    }

    private var clubFilter: CoachClubFilterState? {
        guard athletes.coachV2 == .on, clubs.isAvailable else { return nil }
        return CoachClubFilterState(
            clubs: clubs.clubs, memberships: clubs.memberships, selected: clubs.filter,
            select: { clubs.filter = $0 }
        )
    }

    private func openWelcomeEditor() {
        welcomeHint.consume(ownerID: ownerID)
        showsWelcomeHint = false
        showsWelcomeEditor = true
    }

    private var loadFailure: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Couldn't load Plan Mode.")
                    .font(.bodyLGScaled)
                    .foregroundStyle(Color.textPrimary)
                Button("Retry") { Task { await model.load() } }
                    .buttonStyle(NeonButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Invite section (UX spec C4): the code, a share link, Copy code, Copy link and Share.
struct CoachInviteSection: View {
    @StateObject private var viewModel: CoachInviteViewModel
    @State private var copiedLabel: String?

    init(repository: any CoachModeRepository = SupabaseCoachModeRepository()) {
        _viewModel = StateObject(wrappedValue: CoachInviteViewModel(repository: repository))
    }

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 14) {
                // Sentence case, no tracking: the spec bans all-caps labels (Hebrew has none).
                Text("Invite")
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)

                switch viewModel.state {
                case .loading:
                    ProgressView()
                        .tint(Color.accentPrimary)
                        .frame(maxWidth: .infinity, minHeight: 96)
                        .accessibilityLabel("Loading your invite")
                case .loaded(let invite):
                    loaded(invite)
                case .failed:
                    failed
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .task { await viewModel.load() }
    }

    private func loaded(_ invite: CoachInvite) -> some View {
        let link = invite.link()
        return VStack(alignment: .leading, spacing: 14) {
            // The code is an LTR, letter-spaced block so it reads aloud and in RTL layouts the same way.
            Text(invite.code)
                .font(.system(size: 44, weight: .bold, design: .monospaced))
                .tracking(10)
                .foregroundStyle(Color.accentPrimary)
                .minimumScaleFactor(0.6)
                .lineLimit(1)
                .environment(\.layoutDirection, .leftToRight)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityLabel("Invite code \(invite.code.map(String.init).joined(separator: " "))")
                .accessibilityIdentifier("coach-invite-code")

            Text(link.absoluteString)
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textSecondary)
                .environment(\.layoutDirection, .leftToRight)
                .textSelection(.enabled)
                .accessibilityIdentifier("coach-invite-link")

            HStack(spacing: 10) {
                copyButton("Copy code", copied: "Code copied", value: invite.code)
                copyButton("Copy link", copied: "Link copied", value: link.absoluteString)
            }

            ShareLink(item: invite.shareMessage()) {
                Label("Share", systemImage: "square.and.arrow.up")
            }
            .buttonStyle(NeonButtonStyle())
            .accessibilityIdentifier("coach-invite-share")

            // Always present so the layout doesn't jump; read aloud when it changes.
            Text(copiedLabel ?? " ")
                .font(.labelLGScaled.weight(.semibold))
                .foregroundStyle(Color.accentSuccessText)
                .accessibilityHidden(copiedLabel == nil)
        }
    }

    private var failed: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Couldn't load your invite.")
                .font(.bodyLGScaled)
                .foregroundStyle(Color.textPrimary)
            Button("Retry") {
                Task { await viewModel.load() }
            }
            .buttonStyle(NeonButtonStyle())
            .accessibilityIdentifier("coach-invite-retry")
        }
    }

    private func copyButton(_ title: String, copied: String, value: String) -> some View {
        Button {
            UIPasteboard.general.string = value
            RunSmartHaptics.light()
            copiedLabel = copied
            Task {
                try? await Task.sleep(nanoseconds: 2_000_000_000)
                if copiedLabel == copied { copiedLabel = nil }
            }
        } label: {
            Text(title)
                .font(.buttonLabelScaled)
                .foregroundStyle(Color.accentPrimary)
                .frame(maxWidth: .infinity, minHeight: 44)
                .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous)
                        .stroke(Color.accentPrimary.opacity(0.5), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }
}
