import SwiftUI

/// P4.2: Today for a coach with Coach v2 on. Athletes first (Needs you today, Check in, On track),
/// then the coach's own run: the same Today an athlete sees, only when the coach has a plan of their own.
///
/// The refresh, the 5 minute check, the analytics and the push handling moved here from `CoachTabView`
/// with Coach Today. The Athletes screen keeps the roster and the invite.
struct CoachTodayHost: View {
    let ownerID: UUID
    @ObservedObject var athletes: CoachAthleteListModel
    let showsOwnRun: Bool

    @StateObject private var setup: CoachPlanSetupModel
    @StateObject private var clubs: CoachClubsModel
    @State private var path = NavigationPath()
    @Environment(\.scenePhase) private var scenePhase
    @EnvironmentObject private var router: AppRouter

    init(ownerID: UUID, athletes: CoachAthleteListModel, showsOwnRun: Bool,
         repository: any CoachPlanRepository = SupabaseCoachPlanRepository(),
         clubRepository: any CoachClubRepository = SupabaseCoachClubRepository()) {
        self.ownerID = ownerID
        self.athletes = athletes
        self.showsOwnRun = showsOwnRun
        _setup = StateObject(wrappedValue: CoachPlanSetupModel(repository: repository))
        _clubs = StateObject(wrappedValue: CoachClubsModel(repository: clubRepository))
    }

    private var showsRoster: Bool { CoachAthleteGate.showsRoster(clubs: clubs, setup: setup) }

    var body: some View {
        NavigationStack(path: $path) {
            TodayTabView(
                coachSection: AnyView(
                    CoachTodayAthletesSection(
                        ownerID: ownerID, setup: setup, clubs: clubs, athletes: athletes, open: open,
                        onOpenProfile: { router.selectedTab = .profile },
                        onShareInvite: { router.showAthletes() }
                    )
                ),
                showsOwnRun: showsOwnRun
            )
            .refreshable {
                await clubs.load(includingNames: false)
                if showsRoster { await athletes.refresh(owner: ownerID) }
            }
            .navigationDestination(for: CoachAthleteDestination.self) { athlete in
                CoachAthleteDetailView(
                    destination: athlete, isGroupPlan: CoachAthleteGate.isGroupPlan(clubs: clubs, setup: setup),
                    onRemoved: {
                    Task { await athletes.refresh(owner: ownerID) }
                })
                // C7.2: opening the detail marks the athlete seen.
                .onAppear { if athlete.coachV2 { athletes.markSeen(athlete.athleteID) } }
            }
            .toolbar(.hidden, for: .navigationBar)
        }
        // Profile may have saved the plan-setup answer since this was last on screen.
        .task {
            async let plan: Void = setup.load()
            async let clubList: Void = clubs.load(includingNames: false)
            _ = await (plan, clubList)
        }
        .task(id: showsRoster) {
            if showsRoster { await athletes.refresh(owner: ownerID) }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, athletes.coachV2 == .on, showsRoster {
                Task { await athletes.refresh(owner: ownerID) }
            }
        }
        .task(id: athletes.coachV2) {
            // While Today is on screen, check for news every 5 minutes. A result that would move rows
            // waits behind the "New updates · Refresh" pill (UX spec A.3 item 7).
            guard athletes.coachV2 == .on else { return }
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(300))
                guard !Task.isCancelled, showsRoster else { continue }
                await athletes.refresh(owner: ownerID, style: .quiet)
            }
        }
        .onChange(of: athletes.today?.generatedAt) { _, _ in athletes.trackTodayViewed() }
        .onAppear { athletes.trackTodayViewed() }
        .onDisappear { athletes.todayDidDisappear() }
        .onAppear(perform: openPendingPush)
        .onChange(of: router.pendingCoachDestination) { _, _ in openPendingPush() }
        .onChange(of: setup.didLoad) { _, _ in openPendingPush() }
        .onChange(of: clubs.state) { _, _ in openPendingPush() }
        .onAppear(perform: openPendingFilter)
        .onChange(of: router.pendingCoachTodayFilter) { _, _ in openPendingFilter() }
    }

    private func open(_ destination: CoachAthleteDestination, _ row: CoachTodayRow) {
        guard let nextPath = Self.pathOpeningAthlete(destination, from: path, setup: setup, clubs: clubs) else { return }
        athletes.trackRowOpened(row)
        path = nextPath
    }

    /// C7.10 AC8: a tapped coach push opens that athlete (day detail when the push names a day).
    private func openPendingPush() {
        guard let destination = router.pendingCoachDestination,
              let nextPath = Self.pathOpeningAthlete(destination, from: NavigationPath(), setup: setup, clubs: clubs)
        else { return }
        router.pendingCoachDestination = nil
        path = nextPath
    }

    static func pathOpeningAthlete(
        _ destination: CoachAthleteDestination, from path: NavigationPath, setup: CoachPlanSetupModel,
        clubs: CoachClubsModel
    ) -> NavigationPath? {
        guard CoachAthleteGate.navigationReady(clubs: clubs, setup: setup) else { return nil }
        var nextPath = path
        nextPath.append(destination)
        return nextPath
    }

    /// C7.6 AC5: a tapped evening summary pops to Coach Today and filters it to "Missed today" (T2).
    private func openPendingFilter() {
        guard let filter = router.pendingCoachTodayFilter else { return }
        router.pendingCoachTodayFilter = nil
        path = NavigationPath()
        athletes.todayFilter = filter
    }
}

/// The athletes block at the top of a coach's Today.
private struct CoachTodayAthletesSection: View {
    let ownerID: UUID
    @ObservedObject var setup: CoachPlanSetupModel
    @ObservedObject var clubs: CoachClubsModel
    @ObservedObject var athletes: CoachAthleteListModel
    let open: (CoachAthleteDestination, CoachTodayRow) -> Void
    let onOpenProfile: () -> Void
    let onShareInvite: () -> Void

    var body: some View {
        switch CoachAthleteGate.surface(clubs: clubs, setup: setup) {
        case .loading:
            loadingAthletes
        case .roster:
            if athletes.ownerID == ownerID {
                today
            } else {
                loadingAthletes
            }
        case .setupPrompt:
            CoachSetupPromptCard(onOpenProfile: onOpenProfile)
        case .setupFailed:
            VStack(alignment: .leading, spacing: 14) {
                setupFailure
                // Keep cached rows only when the plan mode was already resolved.
                if setup.didLoad, athletes.ownerID == ownerID, athletes.updatedAt != nil { today }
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

    private var loadingAthletes: some View {
        ProgressView()
            .tint(Color.accentPrimary)
            .frame(maxWidth: .infinity, minHeight: 96)
            .accessibilityLabel("Loading athletes")
    }

    private var setupFailure: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                Text("Couldn't load your coaching setup.")
                    .font(.bodyLGScaled)
                    .foregroundStyle(Color.textPrimary)
                Button("Retry") { Task { await setup.load() } }
                    .buttonStyle(NeonButtonStyle())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var today: some View {
        CoachTodayView(model: athletes, onShareInvite: onShareInvite, open: { row in
            open(
                CoachAthleteDestination(
                    athleteID: row.id, name: row.name, focusDayISO: row.focusDayISO, coachV2: true,
                    needsLatestApp: athletes.athletesNeedingUpdate.contains(row.id)
                ),
                row
            )
        }, retry: { await athletes.refresh(owner: ownerID) })
    }
}

enum CoachTodayOwnRunCopy {
    static let label = "Your run · after your athletes"
}
