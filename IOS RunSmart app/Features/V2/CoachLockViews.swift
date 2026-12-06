import SwiftUI

// C8.5: what the athlete sees when a coach lock blocks a change (spec §C.5 P3–P5).

/// P3 lock glyph with "Set by {Coach}", or "From {Coach}" for a workout the coach created (C8.2 AC4).
/// C8.4 (G7): "Edited by {Coach}" for a RunSmart workout the coach changed, "Rest (from {Coach})"
/// for a day the coach cleared, and a 48 h "Updated" pill beside the permanent tag.
struct CoachLockTag: View {
    var coachName: String
    var fromCoach = false
    var edited = false
    var rest = false
    var recentlyUpdated = false
    /// C8.15 AC3: the athlete skipped or moved this coach-set row.
    var changedByYou = false
    @Environment(\.dynamicTypeSize) private var typeSize

    static func text(coachName: String, fromCoach: Bool, edited: Bool, rest: Bool, changedByYou: Bool = false) -> String {
        let base: String
        if rest {
            base = CoachWorkoutCopy.restFrom(coachName)
        } else if fromCoach {
            base = CoachWorkoutCopy.fromCoach(coachName)
        } else if edited {
            base = CoachWorkoutCopy.editedBy(coachName)
        } else {
            base = CoachLockCopy.setBy(coach: coachName)
        }
        return changedByYou && !rest ? "\(base) · \(AthleteCoachWorkoutCopy.changedByYou)" : base
    }

    var body: some View {
        // The "Updated" pill goes under the tag at accessibility sizes.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 6))
            : AnyLayout(HStackLayout(spacing: 6))
        layout {
            Label(Self.text(coachName: coachName, fromCoach: fromCoach, edited: edited, rest: rest,
                            changedByYou: changedByYou),
                  systemImage: "lock.fill")
                .font(.caption.weight(.bold))
                .foregroundStyle(Color.accentRecoveryText)
                .padding(.horizontal, 10)
                .padding(.vertical, 5)
                .background(Color.accentRecovery.opacity(0.16), in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                .accessibilityIdentifier("coachLock.tag")
            if recentlyUpdated {
                Text(CoachWorkoutCopy.updatedPill)
                    .font(.caption2.weight(.bold))
                    .foregroundStyle(Color.onAccent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .fixedSize()
                    .background(Color.accentPrimary, in: Capsule())
                    .accessibilityIdentifier("coachLock.updated")
            }
        }
    }
}

extension CoachLockTag {
    /// The tag for one athlete row.
    init(coachName: String, workout: WorkoutSummary) {
        self.init(coachName: coachName, fromCoach: workout.coachCreated, edited: workout.coachEdited,
                  rest: workout.coachRest, recentlyUpdated: workout.showsCoachUpdatedPill(),
                  changedByYou: workout.athleteChange != nil)
    }
}

/// Shown instead of the amend and reschedule editors when the row is coach-set (AC 5 / AC 6),
/// whichever button led there.
struct CoachLockedWorkoutNotice: View {
    var workout: WorkoutSummary
    var coachName: String

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                CoachLockTag(coachName: coachName)
                Text(workout.title)
                    .font(.title3.bold())
                    .foregroundStyle(Color.textPrimary)
                Text(CoachLockCopy.workoutLocked(coach: coachName))
                    .font(.callout)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("coachLock.workoutLocked")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// P5 Phase 2 block (AC 7): a coach-published plan can't be changed or rebuilt here.
struct CoachPlanLockedBlock: View {
    var coachName: String
    /// Only when the coach has written a note (opens the reply thread in My coach).
    var onReply: (() -> Void)?
    var onDismiss: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: RunSmartSpacing.md) {
            Text(CoachLockCopy.planLockedTitle(coach: coachName))
                .font(.title2.bold())
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
            Text(CoachLockCopy.planLockedBody(coach: coachName))
                .font(.body)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
            if let onReply {
                Button(CoachLockCopy.replyToLatestNote(coach: coachName), action: onReply)
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityIdentifier("coachLock.planReply")
            }
            Button(CoachLockCopy.ok, action: onDismiss)
                .font(.headline)
                .frame(maxWidth: .infinity)
                .padding(.vertical, 12)
                .accessibilityIdentifier("coachLock.planOK")
        }
        .padding(24)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceCard.ignoresSafeArea())
        .preferredColorScheme(.light)
        .accessibilityIdentifier("coachLock.planBlock")
    }
}

/// Listens for `runSmartCoachLockNotice` and shows the copy: an alert for a locked workout
/// or a taken day, the P5 block for a coach-published plan. Never a raw server error.
struct CoachLockNoticeModifier: ViewModifier {
    @ObservedObject var links: CoachLinkStore
    @ObservedObject var feedback: AthleteFeedbackStore
    /// False while another presenter owns the screen (the root while a sheet is up).
    var isActive: () -> Bool
    var openReply: () -> Void

    /// C7.9: the counted goal-change warning and the offline line.
    @ObservedObject var goalChange: GoalChangeWarningCenter = .shared

    @State private var alertText: String?
    @State private var showsPlanBlock = false

    private var coachName: String { CoachLockCopy.coachName(links.currentLink) }

    /// "Reply to {Coach}'s latest note" shows only when that coach has written one.
    private var hasLatestNote: Bool {
        guard let coachID = links.currentLink?.coachID else { return false }
        return feedback.notes.contains { $0.coachID == coachID }
    }

    func body(content: Content) -> some View {
        content
            .onReceive(NotificationCenter.default.publisher(for: .runSmartCoachLockNotice)) { note in
                guard isActive(), let notice = note.object as? CoachLockNotice else { return }
                switch notice {
                case .workoutLocked: alertText = CoachLockCopy.workoutLocked(coach: coachName)
                case .dateTaken: alertText = CoachLockCopy.dateTaken
                case .planLocked: showsPlanBlock = true
                }
            }
            .alert(
                alertText ?? "",
                isPresented: Binding(get: { alertText != nil }, set: { if !$0 { alertText = nil } })
            ) {
                Button(CoachLockCopy.ok, role: .cancel) { alertText = nil }
            }
            .background(goalChangeAlerts)
            .sheet(isPresented: $showsPlanBlock) {
                CoachPlanLockedBlock(
                    coachName: coachName,
                    onReply: hasLatestNote ? {
                        showsPlanBlock = false
                        openReply()
                    } : nil,
                    onDismiss: { showsPlanBlock = false }
                )
                .presentationDetents([.medium])
                .presentationDragIndicator(.visible)
            }
    }
}

extension CoachLockNoticeModifier {
    /// P5 Phase 1 (C7.9 AC 1, AC 3, AC 4) and AC 6. Separate views so each alert owns
    /// its own presentation.
    @ViewBuilder
    var goalChangeAlerts: some View {
        ZStack {
            Color.clear
                .alert(
                    GoalChangeCopy.title,
                    isPresented: Binding(
                        get: { goalChange.pending != nil && isActive() },
                        set: { if !$0 { goalChange.resolve(false) } }
                    ),
                    presenting: goalChange.pending
                ) { _ in
                    Button(GoalChangeCopy.cancel, role: .cancel) { goalChange.resolve(false) }
                    Button(GoalChangeCopy.changeAnyway, role: .destructive) { goalChange.resolve(true) }
                } message: { request in
                    Text(request.isGroupPlan
                         ? GoalChangeCopy.groupBody(coach: coachName)
                         : GoalChangeCopy.body(coach: coachName, count: request.count))
                }
            Color.clear
                .alert(
                    GoalChangeCopy.needsConnection,
                    isPresented: Binding(
                        get: { goalChange.showsOfflineNotice && isActive() },
                        set: { if !$0 { goalChange.dismissOfflineNotice() } }
                    )
                ) {
                    Button(CoachLockCopy.ok, role: .cancel) { goalChange.dismissOfflineNotice() }
                }
        }
        .accessibilityHidden(true)
    }
}

extension View {
    func coachLockNotices(
        links: CoachLinkStore,
        feedback: AthleteFeedbackStore,
        isActive: @escaping () -> Bool = { true },
        openReply: @escaping () -> Void
    ) -> some View {
        modifier(CoachLockNoticeModifier(links: links, feedback: feedback, isActive: isActive, openReply: openReply))
    }
}
