import SwiftUI

// C8.15: the athlete's Skip / Move on a coach-set workout (canvas WorkoutCoach and
// AthleteConfirm boards, spec v1.3 C8.15). The actions sit on the shared
// `WorkoutPlanActions` component; there is no second menu.

/// What the confirm is about to do.
enum AthleteCoachChangeRequest: Identifiable, Equatable {
    case skip
    case move(Date)

    var id: String {
        switch self {
        case .skip: "skip"
        case .move(let date): "move-\(date.timeIntervalSince1970)"
        }
    }
}

/// The block under the workout: two actions, the caption, and the undo toast or the last error.
struct AthleteCoachWorkoutChangeSection: View {
    @Environment(\.runSmartServices) private var services
    @Environment(\.dismiss) private var dismiss

    var workout: WorkoutSummary
    var coachName: String
    var ownerID: UUID?
    var changes: AthleteCoachWorkoutChanges = .shared
    var calendar: Calendar = .current

    @State private var showsPicker = false
    @State private var request: AthleteCoachChangeRequest?
    @State private var message: String?
    /// The server row is not what this screen shows: hide the actions until the athlete reopens it.
    @State private var isStale = false

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if let held = changes.held.first(where: { $0.change.workoutID == workout.id }) {
                AthleteCoachUndoToast(text: held.toast) { changes.undo(held.id) }
            } else if isStale {
                EmptyView()
            } else if changes.isPending(workout.id) {
                Text(AthleteCoachWorkoutCopy.savedOffline)
                    .font(.callout)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityIdentifier("athleteCoachChange.queued")
            } else {
                WorkoutPlanActions.athleteCoachSet(
                    offersSkip: AthleteCoachWorkoutRules.offersSkip(workout),
                    coachName: coachName,
                    onSkip: { request = .skip },
                    onMove: { showsPicker = true }
                )
            }
            Text(AthleteCoachWorkoutCopy.caption(coachName))
                .font(.footnote)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("athleteCoachChange.caption")
            if let message {
                Text(message)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(Color.accentHeartText)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("athleteCoachChange.error")
            }
        }
        .sheet(isPresented: $showsPicker) {
            AthleteCoachMoveDayPicker(workout: workout, calendar: calendar) { day in
                showsPicker = false
                // The picker closes first; then the confirm opens (same as the C8.4 day detail).
                Task { @MainActor in
                    try? await Task.sleep(for: .milliseconds(400))
                    request = .move(day)
                }
            } onCancel: {
                showsPicker = false
            }
            .presentationDetents([.medium, .large])
            .presentationDragIndicator(.visible)
        }
        .sheet(item: $request) { request in
            AthleteCoachChangeConfirmCard(request: request, workout: workout, coachName: coachName,
                                          calendar: calendar) {
                confirm(request)
            } onKeep: {
                self.request = nil
            }
            .presentationDetents([.height(320)])
            .presentationDragIndicator(.visible)
            .presentationBackground(Color.surfaceCard)
        }
        .onChange(of: changes.results[workout.id]) { _, outcome in
            guard let outcome else { return }
            _ = changes.consume(workout.id)
            switch outcome {
            case .saved:
                dismiss()
            case .failed(let error):
                message = error.message(coach: coachName)
                // The tabs reload behind this sheet (`onSaved`); this screen's copy is stale.
                if error.reloads { isStale = true }
            case .queued, .undone:
                message = nil
            }
        }
    }

    private func confirm(_ request: AthleteCoachChangeRequest) {
        self.request = nil
        message = nil
        guard let ownerID, let seen = AthleteCoachWorkoutRules.snapshot(of: workout, calendar: calendar) else {
            message = AthleteCoachWorkoutCopy.couldNotSave
            return
        }
        let change: AthleteCoachWorkoutChange
        let toast: String
        switch request {
        case .skip:
            change = AthleteCoachWorkoutChange(id: UUID(), ownerID: ownerID, action: .skip, seen: seen,
                                               newDateISO: nil, createdAt: .now)
            toast = AthleteCoachWorkoutCopy.skippedToast(coachName)
        case .move(let day):
            change = AthleteCoachWorkoutChange(id: UUID(), ownerID: ownerID, action: .move, seen: seen,
                                               newDateISO: AthleteCoachWorkoutRules.iso(day, calendar: calendar),
                                               createdAt: .now)
            toast = AthleteCoachWorkoutCopy.movedToast(
                weekday: AthleteCoachWorkoutRules.weekday(day, short: true, calendar: calendar), coach: coachName)
        }
        changes.hold(change, toast: toast)
    }
}

/// AthleteConfirm board: spec AC2 copy, berry confirm, plain Keep, on the soft berry-grey card.
struct AthleteCoachChangeConfirmCard: View {
    var request: AthleteCoachChangeRequest
    var workout: WorkoutSummary
    var coachName: String
    var calendar: Calendar = .current
    var onConfirm: () -> Void
    var onKeep: () -> Void

    private var confirmTitle: String {
        switch request {
        case .skip: AthleteCoachWorkoutCopy.skipIt
        case .move(let day):
            AthleteCoachWorkoutCopy.moveTo(weekday: AthleteCoachWorkoutRules.weekday(day, short: false, calendar: calendar))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 10) {
                CoachLockTag(coachName: coachName, workout: workout)
                Text(AthleteCoachWorkoutCopy.confirmTitle)
                    .font(.title3.weight(.heavy))
                    .fixedSize(horizontal: false, vertical: true)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityIdentifier("athleteCoachChange.confirmTitle")
                Text(AthleteCoachWorkoutCopy.confirmBody(coachName))
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textBody)
                    .fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 8) {
                Button(confirmTitle, action: onConfirm)
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityIdentifier("athleteCoachChange.confirm")
                Button(AthleteCoachWorkoutCopy.keepIt, action: onKeep)
                    .font(.bodyMDScaled.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityIdentifier("athleteCoachChange.keep")
            }
        }
        .padding(22)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceElevated)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("athleteCoachChange.confirmCard")
    }
}

/// The 5 s "… · Undo" toast (canvas AthleteConfirm).
struct AthleteCoachUndoToast: View {
    var text: String
    var onUndo: () -> Void
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        // At accessibility sizes "Undo" goes under the text, so words never break mid-word.
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 0))
            : AnyLayout(HStackLayout(spacing: 12))
        layout {
            Text(text)
                .font(.callout.weight(.semibold))
                .foregroundStyle(Color.surfaceCard)
                .fixedSize(horizontal: false, vertical: true)
            if !typeSize.isAccessibilitySize { Spacer(minLength: 8) }
            Button(AthleteCoachWorkoutCopy.undo, action: onUndo)
                .font(.callout.weight(.heavy))
                .foregroundStyle(Color.accentPrimaryOnNight)
                .frame(minHeight: 44)
                .accessibilityIdentifier("athleteCoachChange.undo")
        }
        .padding(.horizontal, 20)
        .padding(.vertical, typeSize.isAccessibilitySize ? 12 : 4)
        .frame(maxWidth: typeSize.isAccessibilitySize ? .infinity : nil, alignment: .leading)
        .background(Color.textPrimary, in: RoundedRectangle(cornerRadius: 26, style: .continuous))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("athleteCoachChange.toast")
    }
}

/// AC7: only free days from today to today + 27. Days with any workout are not offered.
struct AthleteCoachMoveDayPicker: View {
    @Environment(\.runSmartServices) private var services

    var workout: WorkoutSummary
    var calendar: Calendar = .current
    /// Set by tests and previews; otherwise loaded from the plan.
    var planned: [WorkoutSummary]?
    var onPick: (Date) -> Void
    var onCancel: () -> Void

    @State private var loaded: [WorkoutSummary]?

    private var days: [Date]? {
        guard let rows = planned ?? loaded else { return nil }
        return AthleteCoachWorkoutRules.freeDays(moving: workout, planned: rows, calendar: calendar)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(AthleteCoachWorkoutCopy.pickDayTitle)
                    .font(.title3.weight(.heavy))
                    .foregroundStyle(Color.textPrimary)
                Spacer()
                Button(AthleteCoachWorkoutCopy.cancel, action: onCancel)
                    .foregroundStyle(Color.textSecondary)
                    .frame(minHeight: 44)
            }
            if let days {
                if days.isEmpty {
                    Text(AthleteCoachWorkoutCopy.noFreeDays)
                        .foregroundStyle(Color.textSecondary)
                } else {
                    ScrollView {
                        VStack(spacing: 8) {
                            ForEach(days, id: \.self) { day in
                                Button { onPick(day) } label: {
                                    HStack {
                                        Text(AthleteCoachWorkoutRules.dayLabel(day, calendar: calendar))
                                            .font(.body.weight(.semibold))
                                            .foregroundStyle(Color.textPrimary)
                                        Spacer()
                                        Image(systemName: "chevron.right")
                                            .font(.caption.weight(.bold))
                                            .foregroundStyle(Color.textSecondary)
                                    }
                                    .padding(.horizontal, 16)
                                    .frame(minHeight: 48)
                                    .background(Color.surfaceElevated,
                                                in: RoundedRectangle(cornerRadius: 14, style: .continuous))
                                }
                                .buttonStyle(.plain)
                                .accessibilityIdentifier("athleteCoachChange.day")
                            }
                        }
                    }
                }
            } else {
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 120)
            }
        }
        .padding(20)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background(Color.surfaceCard.ignoresSafeArea())
        .task {
            guard planned == nil, loaded == nil else { return }
            let start = calendar.startOfDay(for: .now)
            let end = calendar.date(byAdding: .day, value: AthleteCoachWorkoutRules.maxDaysAhead + 1, to: start) ?? start
            loaded = await services.planWorkouts(from: start, to: end)
        }
    }
}
