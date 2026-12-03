import SwiftUI

// The workout's change / move / remove actions. One component for both sides
// (founder decision 2026-12-03, C8.4: "reuse it"):
//   - athlete: the workout detail's "Reschedule Workout" and "Amend Workout" rows, as before;
//   - coach:   the day detail's Edit / Move to… / Delete, backed by coach_update_workout,
//              coach_move_workout and coach_delete_workout (each with p_revision);
//   - athlete on a coach-set workout (C8.15): Skip this one / Move to a day, backed by
//              athlete_change_coach_workout after a confirm.

/// One row of the actions list. Was private to SecondaryFlowView; shared now.
struct ActionRow: View {
    var title: String
    var detail: String
    var symbol: String
    var tint: Color = Color.lime
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                RunSmartIconMark(size: 42, tint: tint)
                VStack(alignment: .leading, spacing: 3) {
                    Text(title)
                        .font(.headline)
                        .foregroundStyle(tint == .red ? Color.red : Color.textPrimary)
                    Text(detail)
                        .font(.caption)
                        .foregroundStyle(Color.mutedText)
                        .fixedSize(horizontal: false, vertical: true)
                }
                Spacer()
                RunSmartIconMark(size: 22, tint: .mutedText)
            }
            .padding(10)
            .frame(minHeight: 44)
            .background(.white.opacity(0.045))
            .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

struct WorkoutPlanActions: View {
    struct Item: Identifiable {
        let id: String
        let title: String
        let detail: String
        let symbol: String
        var isDestructive = false
        let action: () -> Void
    }

    let items: [Item]

    var body: some View {
        VStack(spacing: 12) {
            ForEach(items) { item in
                ActionRow(title: item.title, detail: item.detail, symbol: item.symbol,
                          tint: item.isDestructive ? .red : Color.lime, action: item.action)
                    .accessibilityIdentifier("workoutActions.\(item.id)")
            }
        }
    }

    /// The athlete's own workout (unchanged copy).
    static func athlete(onReschedule: @escaping () -> Void, onAmend: @escaping () -> Void) -> WorkoutPlanActions {
        WorkoutPlanActions(items: [
            Item(id: "reschedule", title: "Reschedule Workout", detail: "Move this session and preserve weekly balance.",
                 symbol: "calendar.badge.clock", action: onReschedule),
            Item(id: "amend", title: "Amend Workout", detail: "Update distance, duration, pace, or notes.",
                 symbol: "slider.horizontal.3", action: onAmend),
        ])
    }

    /// C8.4: a coach changing an athlete's upcoming workout. Edit opens the C8.2 editor; Move to…
    /// opens the B5 day picker; Delete asks first (B7). Move and Delete wait 5 s behind Undo.
    static func coach(athleteName: String, onEdit: @escaping () -> Void, onMove: @escaping () -> Void,
                      onDelete: @escaping () -> Void) -> WorkoutPlanActions {
        WorkoutPlanActions(items: [
            Item(id: "edit", title: CoachWorkoutCopy.edit, detail: CoachWorkoutCopy.editDetail,
                 symbol: "pencil", action: onEdit),
            Item(id: "move", title: CoachWorkoutCopy.moveTo, detail: CoachWorkoutCopy.moveDetail,
                 symbol: "calendar.badge.clock", action: onMove),
            Item(id: "delete", title: CoachWorkoutCopy.delete,
                 detail: CoachWorkoutCopy.deleteBody(athlete: athleteName),
                 symbol: "trash", isDestructive: true, action: onDelete),
        ])
    }

    /// C8.15: the athlete's own Skip and Move on a workout their coach set (canvas WorkoutCoach).
    /// Both open the confirm first. Distance, steps and pace stay the coach's (AC5): no Amend here.
    static func athleteCoachSet(offersSkip: Bool, coachName: String, onSkip: @escaping () -> Void,
                                onMove: @escaping () -> Void) -> WorkoutPlanActions {
        var items: [Item] = []
        if offersSkip {
            items.append(Item(id: "skip", title: AthleteCoachWorkoutCopy.skipThisOne,
                              detail: AthleteCoachWorkoutCopy.skipDetail(coachName),
                              symbol: "forward.end", action: onSkip))
        }
        items.append(Item(id: "moveDay", title: AthleteCoachWorkoutCopy.moveToADay,
                          detail: AthleteCoachWorkoutCopy.moveDetail,
                          symbol: "calendar.badge.clock", action: onMove))
        return WorkoutPlanActions(items: items)
    }
}
