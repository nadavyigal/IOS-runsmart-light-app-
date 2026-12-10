import Foundation

/// Typed analytics for Coach Experience v2 (refined plan S3, v1.3 §3.8).
///
/// C7.0 ships this with no events. Each later story adds its own cases from v1.3 §3.8
/// in the PR that fires them, so events are reviewed with the code that sends them.
///
/// Property rules (v1.3 §3.8): only internal uuids, enums, counts and durations.
/// Never names, note, flag or reply text, or RPE values tied to a person. Use
/// `CoachV2Analytics.Value` so a free-text property cannot compile.
nonisolated enum CoachV2Analytics {
    /// The only property values an event may carry.
    enum Value: Equatable, Sendable {
        case id(UUID)
        case count(Int)
        case seconds(Int)
        case flag(Bool)
        /// A fixed enum case from code, never user text.
        case kind(String)

        var raw: Any {
            switch self {
            case .id(let id): id.uuidString.lowercased()
            case .count(let value): value
            case .seconds(let value): value
            case .flag(let value): value
            case .kind(let value): value
            }
        }
    }

    /// One case per event. Each story adds its own (v1.3 section 3.8).
    enum Event: Sendable, Equatable {
        /// C7.1: Coach Today first has data on screen. Counts only.
        case coachTodayViewed(athleteCount: Int, needCount: Int)
        /// C7.1: a Today row was opened. `reason` is a `CoachTodayReason` raw value, or "none".
        case coachTodayRowOpened(reason: String)
        /// C7.2: the coach opened an athlete's detail and it was marked seen. `newCount` is how many new
        /// items the marker showed (0 when nothing was new).
        case coachAthleteSeen(newCount: Int)
        /// C7.2: a linked v2 athlete saved a new goal and the goal change was queued for the coach.
        case athleteGoalChangeLogged
        /// C7.8: the v2 consent copy was shown (P8 at join, P9 on Today).
        case consentV2Shown(surface: CoachConsentSurface)
        /// C7.8: the athlete accepted the v2 copy and the server recorded it.
        case consentV2Acked(surface: CoachConsentSurface)
        /// C7.8: P9 "Leave {Coach}" opened the leave sheet.
        case consentV2LeaveTapped(surface: CoachConsentSurface)
        /// C7.3: the athlete set effort. `shared` = it was queued for the coach. Never the value.
        case runRPESet(shared: Bool)
        /// C7.3: the athlete saved a run note. Never the text.
        case runNoteSaved(shared: Bool)
        /// C7.3: "Hide note from {Coach}" was turned on or off.
        case runNoteHiddenToggled(hidden: Bool)
        /// C7.3: the one-time RPE backfill after the ack queued `count` runs (D7).
        case rpeBackfillDone(count: Int)
        /// C7.4: the athlete sent a flag. `hasRun` = it is about a run (false for Today's run-less entry).
        /// Never the note.
        case flagCreated(kind: RunFlagKind, hasRun: Bool)
        /// C7.4: the athlete removed an unhandled flag.
        case flagRemoved
        /// C7.4: the coach's "Mark handled" reached the server. Minutes from the flag to the resolve.
        case flagResolved(minutesOpen: Int)
        /// C7.16: a milestone tag was on Coach Today. `kind` is a `CoachMilestoneKind` raw value. Once per
        /// milestone per session, never the athlete.
        case milestoneShown(kind: String)
        /// C7.16: the coach tapped a one-tap reaction on a milestone. Never which reaction or the athlete.
        case praiseSent(kind: String)
        /// C7.7: the athlete's reply to a coach note reached the server. `target` says what kind of note
        /// it answers. Never the text.
        case coachNoteReplySent(target: FeedbackReplyTarget)
        /// C7.11: the coach removed an athlete and the server ended the link. No properties.
        case coachRemovedAthlete
        /// C7.11: the athlete left their coach (A13 or P9) and the server ended the link. No properties.
        case athleteLeftCoach
        /// C7.14: a notification toggle saved. `kind` is a `NotificationPrefKind` raw value. Never a name.
        case notificationPrefChanged(kind: NotificationPrefKind, enabled: Bool)
        /// C7.10: T6 or P10 shown (once per account and role).
        case pushPermissionPrompted(role: RemotePushRole)
        /// C7.10: the system prompt's answer.
        case pushPermissionResult(role: RemotePushRole, granted: Bool)
        /// C7.10: a remote push was tapped.
        case pushOpened(kind: RemotePushKind)
        /// C8.2: a coach saved a workout. `action` is "create" (C8.4 adds update/move/delete), `sourceBefore`
        /// is "none", "ai" or "coach". Never the athlete, date or note.
        case coachWorkoutSaved(action: String, sourceBefore: String, hasSteps: Bool)
        /// C8.15: the athlete's skip or move of a coach-set workout reached the server. `action` is "skip"
        /// or "move". Never the workout, date or coach.
        case athleteChangedCoachWorkout(action: String)
        /// C8.6: the coach tapped Draft plan and the draft started. No properties: never the athlete or inputs.
        case planDraftRequested
        /// C8.6: the draft ended. `ok` = a draft was saved; `seconds` from the tap to the answer.
        case planDraftResult(ok: Bool, seconds: Int)
        /// C8.7: publish succeeded. Counts only; never the athlete or workout text.
        case planPublished(weeks: Int, workouts: Int, editsInDraft: Int)
        /// C8.7: the coach discarded an open draft. No properties.
        case planDraftDiscarded
        /// C8.11: one assign call finished. Counts only; never the athletes, date or workout.
        case coachAssignDone(added: Int, skipped: Int)
        /// C8.12: a club message was sent. `recipients` is the confirmed active v2 count. Never the text.
        case broadcastSent(recipients: Int)

        var name: String {
            switch self {
            case .coachTodayViewed: "coach_today_viewed"
            case .coachTodayRowOpened: "coach_today_row_opened"
            case .coachAthleteSeen: "coach_athlete_seen"
            case .athleteGoalChangeLogged: "athlete_goal_change_logged"
            case .consentV2Shown: "consent_v2_shown"
            case .consentV2Acked: "consent_v2_acked"
            case .consentV2LeaveTapped: "consent_v2_leave_tapped"
            case .runRPESet: "run_rpe_set"
            case .runNoteSaved: "run_note_saved"
            case .runNoteHiddenToggled: "run_note_hidden_toggled"
            case .rpeBackfillDone: "rpe_backfill_done"
            case .flagCreated: "flag_created"
            case .flagRemoved: "flag_removed"
            case .flagResolved: "flag_resolved"
            case .milestoneShown: "milestone_shown"
            case .praiseSent: "praise_sent"
            case .coachNoteReplySent: "coach_note_reply_sent"
            case .coachRemovedAthlete: "coach_removed_athlete"
            case .athleteLeftCoach: "athlete_left_coach"
            case .notificationPrefChanged: "notification_pref_changed"
            case .pushPermissionPrompted: "push_permission_prompted"
            case .pushPermissionResult: "push_permission_result"
            case .pushOpened: "push_opened"
            case .coachWorkoutSaved: "coach_workout_saved"
            case .athleteChangedCoachWorkout: "athlete_changed_coach_workout"
            case .planDraftRequested: "plan_draft_requested"
            case .planDraftResult: "plan_draft_result"
            case .planPublished: "plan_published"
            case .planDraftDiscarded: "plan_draft_discarded"
            case .coachAssignDone: "coach_assign_done"
            case .broadcastSent: "broadcast_sent"
            }
        }

        var properties: [String: Value] {
            switch self {
            case .coachTodayViewed(let athleteCount, let needCount):
                ["athlete_count": .count(athleteCount), "need_count": .count(needCount)]
            case .coachTodayRowOpened(let reason):
                ["reason": .kind(reason)]
            case .coachAthleteSeen(let newCount):
                ["new_count": .count(newCount)]
            case .athleteGoalChangeLogged, .coachRemovedAthlete, .athleteLeftCoach, .planDraftDiscarded:
                [:]
            case .consentV2Shown(let surface), .consentV2Acked(let surface), .consentV2LeaveTapped(let surface):
                ["surface": .kind(surface.rawValue)]
            case .runRPESet(let shared), .runNoteSaved(let shared):
                ["shared": .flag(shared)]
            case .runNoteHiddenToggled(let hidden):
                ["hidden": .flag(hidden)]
            case .rpeBackfillDone(let count):
                ["count": .count(count)]
            case .flagCreated(let kind, let hasRun):
                ["kind": .kind(kind.rawValue), "has_run": .flag(hasRun)]
            case .flagRemoved:
                [:]
            case .flagResolved(let minutesOpen):
                ["minutes_open": .count(minutesOpen)]
            case .milestoneShown(let kind), .praiseSent(let kind):
                ["kind": .kind(kind)]
            case .coachNoteReplySent(let target):
                ["target": .kind(target.rawValue)]
            case .notificationPrefChanged(let kind, let enabled):
                ["kind": .kind(kind.rawValue), "enabled": .flag(enabled)]
            case .pushPermissionPrompted(let role):
                ["role": .kind(role.rawValue)]
            case .pushPermissionResult(let role, let granted):
                ["role": .kind(role.rawValue), "granted": .flag(granted)]
            case .pushOpened(let kind):
                ["kind": .kind(kind.rawValue)]
            case .coachWorkoutSaved(let action, let sourceBefore, let hasSteps):
                ["action": .kind(action), "source_before": .kind(sourceBefore), "has_steps": .flag(hasSteps)]
            case .athleteChangedCoachWorkout(let action):
                ["action": .kind(action)]
            case .planDraftRequested:
                [:]
            case .planDraftResult(let ok, let seconds):
                ["ok": .flag(ok), "seconds": .seconds(seconds)]
            case .planPublished(let weeks, let workouts, let editsInDraft):
                ["weeks": .count(weeks), "workouts": .count(workouts), "edits_in_draft": .count(editsInDraft)]
            case .coachAssignDone(let added, let skipped):
                ["added": .count(added), "skipped": .count(skipped)]
            case .broadcastSent(let recipients):
                ["recipients": .count(recipients)]
            }
        }
    }

    /// Sends one event through the app's analytics path (PostHog via `Analytics.shared`).
    @MainActor
    static func track(_ event: Event, to tracker: any AnalyticsTracking = Analytics.shared) {
        tracker.track(event.name, properties: event.properties.mapValues(\.raw))
    }
}
