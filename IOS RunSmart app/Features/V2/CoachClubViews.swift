import SwiftUI
import UIKit

// C8.14: clubs (boards GapClubList, GapClubPage, GapClubMember) and the roster's club filter.

/// Profile > Coaching: the coach's clubs. Each opens its page in a sheet.
struct CoachClubListView: View {
    @ObservedObject var model: CoachClubsModel
    @State private var route: CoachClubRoute?
    @State private var showsAllAthletesMessage = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if model.clubs.isEmpty {
                ContentCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(CoachClubCopy.emptyTitle)
                            .font(.headingMDScaled)
                            .foregroundStyle(Color.textPrimary)
                            .accessibilityAddTraits(.isHeader)
                        Text(CoachClubCopy.emptyBody)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(CoachClubCopy.newClub) { route = .create }
                            .buttonStyle(NeonButtonStyle())
                            .accessibilityIdentifier("coach-club-new")
                        Button(CoachBroadcastCopy.messageAll) { showsAllAthletesMessage = true }
                            .font(.bodyMDScaled.weight(.semibold))
                            .foregroundStyle(Color.accentPrimary)
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .buttonStyle(.plain)
                            .accessibilityIdentifier("coach-broadcast-all")
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            } else {
                ForEach(model.clubs) { club in
                    Button { route = .edit(club.id) } label: {
                        ContentCard {
                            HStack(spacing: 12) {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(club.name)
                                        .font(.headingMDScaled)
                                        .foregroundStyle(Color.textPrimary)
                                        .multilineTextAlignment(.leading)
                                    Text(CoachClubCopy.summary(club, members: model.memberCount(club.id)))
                                        .font(.bodyMDScaled)
                                        .foregroundStyle(Color.textSecondary)
                                        .multilineTextAlignment(.leading)
                                }
                                Spacer(minLength: 0)
                                Image(systemName: "chevron.right")
                                    .font(.bodyMDScaled.weight(.semibold))
                                    .foregroundStyle(Color.textSecondary)
                                    .accessibilityHidden(true)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("coach-club-row")
                }
                Button { route = .create } label: {
                    Label(CoachClubCopy.newClub, systemImage: "plus")
                        .font(.bodyMDScaled.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.accentPrimary)
                .accessibilityIdentifier("coach-club-new")
                Button(CoachBroadcastCopy.messageAll) { showsAllAthletesMessage = true }
                    .font(.bodyMDScaled.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                    .buttonStyle(.plain)
                    .foregroundStyle(Color.accentPrimary)
                    .accessibilityIdentifier("coach-broadcast-all")
            }
        }
        .sheet(isPresented: $showsAllAthletesMessage) {
            CoachBroadcastScreen(groupID: nil)
        }
        .sheet(item: $route) { route in
            CoachClubPageView(model: model, clubID: route.clubID, onDone: { self.route = nil })
        }
    }
}

enum CoachClubRoute: Identifiable, Hashable {
    case create
    case edit(UUID)

    var id: String {
        switch self {
        case .create: "create"
        case .edit(let id): id.uuidString
        }
    }

    var clubID: UUID? {
        if case .edit(let id) = self { return id }
        return nil
    }
}

/// GapClubPage: name, mode and settings, the club's invite, its athletes, and delete.
/// `clubID` nil creates a club.
struct CoachClubPageView: View {
    @ObservedObject var model: CoachClubsModel
    let clubID: UUID?
    var onDone: () -> Void
    @State private var draft: CoachClubDraft
    @State private var nameEdited = false
    @State private var confirmsJoinerChange = false
    @State private var confirmsDelete = false
    @State private var copied = false
    @State private var showsMessage = false

    init(model: CoachClubsModel, clubID: UUID?, onDone: @escaping () -> Void) {
        self.model = model
        self.clubID = clubID
        self.onDone = onDone
        if let clubID, let club = model.club(clubID) {
            _draft = State(initialValue: CoachClubDraft(club: club))
        } else {
            _draft = State(initialValue: CoachClubDraft(name: model.clubs.isEmpty ? CoachClubCopy.defaultName : ""))
        }
    }

    private var club: CoachClub? { clubID.flatMap(model.club) }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    form
                    if let club {
                        invite(club)
                        messageClub(club)
                        members(club)
                        deleteSection(club)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .background(Color.surfaceBase)
            .navigationTitle(club?.name ?? CoachClubCopy.createTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button(CoachClubCopy.cancel) {
                        model.clearError()
                        onDone()
                    }
                }
            }
            .navigationDestination(for: CoachClubMember.self) { member in
                CoachClubMemberView(model: model, member: member)
            }
        }
        .alert(CoachClubCopy.joinerConfirmTitle, isPresented: $confirmsJoinerChange) {
            Button(CoachClubCopy.joinerConfirmButton) { Task { await save() } }
            Button(CoachClubCopy.cancel, role: .cancel) {}
        } message: {
            Text(CoachClubCopy.joinerConfirm)
        }
        .confirmationDialog(
            CoachClubCopy.deleteTitle(club: club?.name ?? ""), isPresented: $confirmsDelete, titleVisibility: .visible
        ) {
            Button(CoachClubCopy.deleteButton, role: .destructive) { Task { await delete() } }
            Button(CoachClubCopy.cancel, role: .cancel) {}
        } message: {
            Text(CoachClubCopy.deleteConfirmBody)
        }
        .sheet(isPresented: $showsMessage) {
            if let clubID {
                CoachBroadcastScreen(groupID: clubID)
            }
        }
        .task {
            if let clubID { await model.loadInvite(clubID) }
        }
    }

    private func messageClub(_ club: CoachClub) -> some View {
        Button(CoachBroadcastCopy.messageClub) { showsMessage = true }
            .accessibilityLabel("\(CoachBroadcastCopy.messageClub), \(club.name)")
            .buttonStyle(NeonButtonStyle())
            .accessibilityIdentifier("coach-broadcast-club")
    }

    private var form: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(CoachClubCopy.nameLabel)
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                    TextField(CoachClubCopy.nameLabel, text: $draft.name)
                        .font(.bodyLGScaled)
                        .textInputAutocapitalization(.sentences)
                        .padding(12)
                        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous))
                        .onChange(of: draft.name) { _, _ in nameEdited = true }
                        .accessibilityIdentifier("coach-club-name")
                    if nameEdited, !CoachClubRules.isValidName(draft.name) {
                        Text(CoachClubCopy.nameError)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.accentHeartText)
                            .accessibilityIdentifier("coach-club-name-error")
                    }
                }

                Text(CoachClubCopy.modeTitle)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                ForEach(CoachPlanMode.allCases, id: \.self) { mode in
                    CoachClubModeRow(mode: mode, selected: draft.mode == mode) { draft.mode = mode }
                }

                if draft.mode == .group {
                    Text(GroupPlanRules.joinerHint)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    GroupPlanSettingsFields(settings: $draft.settings)
                }

                if let error = model.errorMessage {
                    Text(error)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coach-club-error")
                }

                Button(action: saveTapped) {
                    HStack {
                        if model.isWorking { ButtonSpinner() }
                        Text(club == nil ? CoachClubCopy.createButton : CoachClubCopy.saveButton)
                    }
                }
                .buttonStyle(NeonButtonStyle())
                .disabled(model.isWorking || !CoachClubRules.canSave(draft) || !hasChanges)
                .accessibilityIdentifier("coach-club-save")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var hasChanges: Bool {
        guard let club else { return true }
        return CoachClubRules.trimmedName(draft.name) != club.name
            || CoachClubRules.needsJoinerConfirm(original: club, draft: draft)
    }

    private func invite(_ club: CoachClub) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(CoachClubCopy.inviteTitle)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if let code = model.inviteCodes[club.id] {
                    let invite = CoachInvite(code: code)
                    Text(invite.code)
                        .font(.system(size: 36, weight: .bold, design: .monospaced))
                        .tracking(8)
                        .foregroundStyle(Color.accentPrimary)
                        .minimumScaleFactor(0.6)
                        .lineLimit(1)
                        .environment(\.layoutDirection, .leftToRight)
                        .accessibilityLabel("Invite code \(invite.code.map(String.init).joined(separator: " "))")
                        .accessibilityIdentifier("coach-club-invite-code")
                    HStack(spacing: 10) {
                        Button(copied ? "Code copied" : "Copy code") {
                            UIPasteboard.general.string = invite.code
                            copied = true
                        }
                        .font(.buttonLabelScaled)
                        .foregroundStyle(Color.accentPrimary)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous))
                        ShareLink(item: invite.shareMessage()) {
                            Label("Share", systemImage: "square.and.arrow.up")
                                .font(.buttonLabelScaled)
                                .frame(maxWidth: .infinity, minHeight: 44)
                        }
                        .foregroundStyle(Color.accentPrimary)
                        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous))
                    }
                } else if model.failedInvites.contains(club.id) {
                    Text(CoachClubCopy.inviteFailed)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textPrimary)
                    Button("Retry") { Task { await model.loadInvite(club.id) } }
                        .buttonStyle(NeonButtonStyle())
                } else {
                    ProgressView()
                        .tint(Color.accentPrimary)
                        .frame(maxWidth: .infinity, minHeight: 60)
                        .accessibilityLabel("Loading the club's code")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func members(_ club: CoachClub) -> some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                Text(CoachClubCopy.membersTitle)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                let members = model.members(of: club.id)
                if members.isEmpty {
                    Text(CoachClubCopy.noMembers)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                } else {
                    ForEach(members) { member in
                        NavigationLink(value: member) {
                            HStack {
                                Text(member.name)
                                    .font(.bodyLGScaled)
                                    .foregroundStyle(Color.textPrimary)
                                    .multilineTextAlignment(.leading)
                                Spacer(minLength: 8)
                                Text(CoachClubCopy.moveButton)
                                    .font(.bodyMDScaled.weight(.semibold))
                                    .foregroundStyle(Color.accentPrimary)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityIdentifier("coach-club-member")
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func deleteSection(_ club: CoachClub) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Button(CoachClubCopy.deleteButton) {
                model.clearError()
                if CoachClubRules.canDelete(memberCount: model.memberCount(club.id)) {
                    confirmsDelete = true
                } else {
                    Task { _ = await model.delete(club) }
                }
            }
            .buttonStyle(NeonButtonStyle(isDestructive: true))
            .disabled(model.isWorking)
            .accessibilityIdentifier("coach-club-delete")
        }
    }

    private func saveTapped() {
        guard let club else {
            Task { await save() }
            return
        }
        if CoachClubRules.needsJoinerConfirm(original: club, draft: draft) {
            confirmsJoinerChange = true
        } else {
            Task { await save() }
        }
    }

    private func save() async {
        if let club {
            if await model.update(club, with: draft) { onDone() }
        } else if await model.create(draft) != nil {
            onDone()
        }
    }

    private func delete() async {
        guard let club else { return }
        if await model.delete(club) { onDone() }
    }
}

/// One radio for a club's Plan Mode.
struct CoachClubModeRow: View {
    let mode: CoachPlanMode
    let selected: Bool
    let select: () -> Void

    var body: some View {
        Button(action: select) {
            HStack(alignment: .top, spacing: 12) {
                Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                    .font(.bodyLGScaled)
                    .foregroundStyle(selected ? Color.accentPrimary : Color.textSecondary)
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
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("coach-club-mode-\(mode.rawValue)")
    }
}

/// GapClubMember: move one athlete to another club. The plan stays as it is.
struct CoachClubMemberView: View {
    @ObservedObject var model: CoachClubsModel
    let member: CoachClubMember
    @State private var target: UUID?
    @Environment(\.dismiss) private var dismiss

    init(model: CoachClubsModel, member: CoachClubMember) {
        self.model = model
        self.member = member
        _target = State(initialValue: model.memberships[member.id])
    }

    private var current: UUID? { model.memberships[member.id] }

    var body: some View {
        ScrollView(showsIndicators: false) {
            ContentCard {
                VStack(alignment: .leading, spacing: 14) {
                    Text(CoachClubCopy.moveTitle(athlete: member.name))
                        .font(.headingMDScaled)
                        .foregroundStyle(Color.textPrimary)
                        .accessibilityAddTraits(.isHeader)
                    if let current, let club = model.club(current) {
                        Text(CoachClubCopy.currentClub(club.name))
                            .font(.bodyMDScaled.weight(.semibold))
                            .foregroundStyle(Color.textSecondary)
                    }
                    ForEach(model.clubs) { club in
                        Button { target = club.id } label: {
                            HStack(alignment: .top, spacing: 12) {
                                Image(systemName: target == club.id ? "largecircle.fill.circle" : "circle")
                                    .font(.bodyLGScaled)
                                    .foregroundStyle(target == club.id ? Color.accentPrimary : Color.textSecondary)
                                    .padding(.top, 2)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(club.name)
                                        .font(.bodyLGScaled.weight(.semibold))
                                        .foregroundStyle(Color.textPrimary)
                                    Text(CoachClubCopy.summary(club, members: model.memberCount(club.id)))
                                        .font(.bodyMDScaled)
                                        .foregroundStyle(Color.textSecondary)
                                }
                                Spacer(minLength: 0)
                            }
                            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityAddTraits(target == club.id ? .isSelected : [])
                    }
                    Text(CoachClubCopy.moveBody(athlete: member.name))
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let error = model.errorMessage {
                        Text(error)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.accentHeartText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    Button {
                        guard let target else { return }
                        Task { if await model.move(member, to: target) { dismiss() } }
                    } label: {
                        HStack {
                            if model.isWorking { ButtonSpinner() }
                            Text(CoachClubCopy.moveButton)
                        }
                    }
                    .buttonStyle(NeonButtonStyle())
                    .disabled(model.isWorking || target == nil || target == current)
                    .accessibilityIdentifier("coach-club-move")
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 18)
            .padding(.vertical, 14)
        }
        .background(Color.surfaceBase)
        .navigationTitle(member.name)
        .navigationBarTitleDisplayMode(.inline)
        .onAppear { model.clearError() }
    }
}

/// What the roster needs for its club filter. Nil while the server has no clubs.
struct CoachClubFilterState {
    let clubs: [CoachClub]
    let memberships: [UUID: UUID]
    let selected: UUID?
    let select: (UUID?) -> Void
}

/// The roster's club chips. "All clubs" first, then each club, oldest first.
struct CoachClubFilterBar: View {
    let clubs: [CoachClub]
    let selected: UUID?
    let select: (UUID?) -> Void

    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(CoachClubCopy.allClubs, isSelected: selected == nil) { select(nil) }
                    .accessibilityIdentifier("coach-club-filter-all")
                ForEach(clubs) { club in
                    chip(club.name, isSelected: selected == club.id) { select(club.id) }
                        .accessibilityIdentifier("coach-club-filter")
                }
            }
            .padding(.vertical, 2)
        }
    }

    private func chip(_ title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.bodyMDScaled.weight(.semibold))
                .foregroundStyle(isSelected ? Color.onAccent : Color.textPrimary)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(isSelected ? Color.accentPrimary : Color.surfaceElevated, in: Capsule(style: .continuous))
                .overlay(Capsule(style: .continuous).stroke(isSelected ? Color.clear : Color.border, lineWidth: 1))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// The roster when the chosen club has no athletes.
struct CoachClubFilterEmptyCard: View {
    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 8) {
                Text(CoachClubCopy.filterEmpty)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                Text(CoachClubCopy.filterEmptyHint)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .accessibilityIdentifier("coach-club-filter-empty")
    }
}
