import SwiftUI

/// B1 and B1a use the same dates and day actions.
struct CoachAthleteCalendar: View {
    let weeks: [CoachAthleteWeekDays]
    let calendar: Calendar
    let today: Date
    let planEndISO: String?
    let athleteName: String
    let restRows: [String: CoachWorkoutSummary]
    let pending: [PendingCoachWorkout]
    let isHeld: (UUID) -> Bool
    let actions: CoachWorkoutActionsContext?
    let add: CoachAddWorkoutContext?
    let onOpen: (CoachDay) -> Void
    let onAdd: (Date) -> Void
    let onMessage: (String) -> Void

    @Environment(\.dynamicTypeSize) private var size
    @Environment(\.locale) private var locale
    @State private var prefersList = false
    @State private var dragScope = UUID()
    @State private var picker: CoachWorkoutSummary?
    @State private var pickerConflict: CoachMoveConflict?
    @State private var conflict: CoachMoveConflict?

    private var showsList: Bool { prefersList || size >= .xLarge }
    private var todayISO: String { CoachReadDay.iso(today, calendar: calendar) }
    private var guards: CoachCalendarGuards { CoachCalendarGuards(todayISO: todayISO, planEndISO: planEndISO) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            header
            ForEach(Array(weeks.enumerated()), id: \.element.start) { index, week in
                VStack(alignment: .leading, spacing: 8) {
                    Text(weekTitle(week, index: index))
                        .font(.headingMDScaled)
                        .accessibilityAddTraits(.isHeader)
                    if showsList {
                        VStack(spacing: 4) {
                            ForEach(week.days) { day in dayButton(day) }
                        }
                    } else {
                        HStack(spacing: 3) {
                            ForEach(week.days) { day in dayButton(day) }
                        }
                        ForEach(week.days) { day in
                            if let changed = changeLabel(day) {
                                Label("\(shortDate(day.date)) · \(changed)", systemImage: "arrow.triangle.swap")
                                    .font(.labelLGScaled)
                                    .foregroundStyle(Color.accentEnergyText)
                                    .accessibilityHidden(true)
                            }
                        }
                    }
                }
            }
        }
        .sheet(item: $picker, onDismiss: {
            conflict = pickerConflict
            pickerConflict = nil
        }) { workout in
            if let actions {
                CoachMoveWorkoutSheet(workout: workout, context: actions, lastDayISO: planEndISO) { iso in
                    move(workout, to: iso) { pickerConflict = $0 }
                }
            }
        }
        .coachMoveConflict($conflict, actions: actions) { change, toast in
            actions?.hold(change, toast)
        }
    }

    private var header: some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .top) { calendarTitle; Spacer(); listToggle }
            VStack(alignment: .leading, spacing: 8) { calendarTitle; listToggle }
        }
    }

    private var calendarTitle: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Plan").font(.headingMDScaled).accessibilityAddTraits(.isHeader)
            Text("Training week starts \(format("EEEE", weeks.first?.start ?? today))")
                .font(.labelLGScaled)
                .foregroundStyle(Color.textSecondary)
            if let planEndLabel {
                Text(planEndLabel).font(.labelLGScaled).foregroundStyle(Color.textSecondary)
            }
        }
    }

    @ViewBuilder
    private var listToggle: some View {
        if size < .xLarge {
            Button {
                prefersList.toggle()
            } label: {
                Label(prefersList ? "Calendar" : "List", systemImage: prefersList ? "calendar" : "list.bullet")
                    .font(.labelLGScaled.weight(.semibold))
                    .padding(.horizontal, 10)
                    .frame(minHeight: 44)
            }
            .buttonStyle(.plain)
            .foregroundStyle(Color.accentPrimary)
            .accessibilityIdentifier("coachCalendar.layout")
        }
    }

    private var planEndLabel: String? {
        guard let planEndISO, let date = CoachWorkoutDraft.date(planEndISO, calendar: calendar) else { return nil }
        return "Plan ends \(shortDate(date))"
    }

    private func weekTitle(_ week: CoachAthleteWeekDays, index: Int) -> String {
        let label = switch index {
        case 0: "This week"
        case 1: "Next week"
        default: "Week of \(shortDate(week.start))"
        }
        if let planEndLabel, let last = week.days.last, guards.isAfterPlanEnd(last.iso) {
            return "\(label) · \(planEndLabel)"
        }
        return label
    }

    @ViewBuilder
    private func dayButton(_ day: CoachDay) -> some View {
        let queued = waiting(on: day.iso)
        let workout = displayWorkout(day)
        let editable = day.workouts.count == 1 && queued == nil
            && actions?.canChange(day.workouts[0].workout) == true
        let offersAdd = canAdd(day, queued: queued)
        let button = Button {
            if offersAdd { onAdd(day.date) } else { onOpen(day) }
        } label: {
            dayLabel(day, workout: workout, queued: queued, offersAdd: offersAdd)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spokenDay(day, workout: workout, queued: queued))
        .accessibilityHint(offersAdd ? "Adds a workout" : "")
        .accessibilityIdentifier("coachCalendar.day.\(day.iso)")

        if editable, let workout {
            let movable = button
                .contextMenu {
                    Button("Move to…", systemImage: "calendar") {
                        // The context menu is still dismissing when its action runs.
                        Task { @MainActor in
                            try? await Task.sleep(for: .milliseconds(350))
                            guard !Task.isCancelled else { return }
                            picker = workout
                        }
                    }
                    .accessibilityIdentifier("coachCalendar.moveTo")
                    Button("Workout details", systemImage: "info.circle") { onOpen(day) }
                }
                .accessibilityAction(named: Text("Move to…")) { picker = workout }
            if showsList {
                movable
            } else {
                dropTarget(day) {
                    movable.onDrag {
                        UIImpactFeedbackGenerator(style: .light).impactOccurred()
                        return NSItemProvider(object: dragPayload(workout.id) as NSString)
                    }
                }
            }
        } else if showsList {
            button
        } else {
            dropTarget(day) { button }
        }
    }

    @ViewBuilder
    private func dropTarget<Content: View>(_ day: CoachDay, @ViewBuilder content: () -> Content) -> some View {
        // Past cells still receive the drop so the coach hears why it snapped back.
        if actions != nil && guards.receivesDrop(day.iso, canReceiveMove: canReceiveMove(day)) {
            content().dropDestination(for: String.self) { items, _ in
                guard let item = items.first,
                      let workout = actions?.upcoming.first(where: { dragPayload($0.id) == item }),
                      actions?.canChange(workout) == true else { return false }
                if day.iso < todayISO {
                    onMessage(CoachCalendarGuards.pastDay)
                    return false
                }
                guard workout.scheduledDate != day.iso else { return false }
                if let message = move(workout, to: day.iso, occupied: { conflict = $0 }) {
                    onMessage(message)
                    return false
                }
                UIImpactFeedbackGenerator(style: .light).impactOccurred()
                return true
            }
        } else {
            content()
        }
    }

    private func canReceiveMove(_ day: CoachDay) -> Bool {
        guard allowedDestination(day.iso), waiting(on: day.iso) == nil, day.workouts.count <= 1 else { return false }
        guard let occupant = displayWorkout(day) else { return true }
        return actions?.canChange(occupant) == true
    }

    private func dragPayload(_ id: UUID) -> String { "\(dragScope.uuidString)/\(id.uuidString)" }

    private func allowedDestination(_ iso: String) -> Bool { !guards.isAfterPlanEnd(iso) }

    private func move(_ workout: CoachWorkoutSummary, to iso: String, occupied: (CoachMoveConflict) -> Void) -> String? {
        guard let actions, actions.canChange(workout) else { return CoachWorkoutCopy.dateTaken }
        if let blocked = guards.blockedMove(to: iso, waiting: waiting(on: iso) != nil, planEndLabel: planEndLabel) {
            return blocked
        }
        return actions.pickMove(workout, iso: iso, onHold: actions.hold, onOccupied: occupied)
    }

    private func canAdd(_ day: CoachDay, queued: PendingCoachWorkout?) -> Bool {
        guard let add, !add.needsLatestApp, queued == nil, allowedDestination(day.iso) else { return false }
        let empty = day.workouts.isEmpty && day.extraRuns.isEmpty && day.notCountedRuns.isEmpty
        return add.offersAdd(on: day.date, isEmpty: empty, today: today)
    }

    private func waiting(on iso: String) -> PendingCoachWorkout? {
        pending.first { $0.dateISO == iso && $0.status == .waiting }
    }

    private func displayWorkout(_ day: CoachDay) -> CoachWorkoutSummary? {
        day.workouts.first?.workout ?? restRows[day.iso]
    }

    private func changeLabel(_ day: CoachDay) -> String? {
        guard let workout = displayWorkout(day) else { return nil }
        return AthleteCoachWorkoutRules.coachTag(for: workout, athlete: athleteName, calendar: calendar, locale: locale)
    }

    private func spokenDay(_ day: CoachDay, workout: CoachWorkoutSummary?, queued: PendingCoachWorkout?) -> String {
        var line = CoachMetricFormat.spokenDay(day, calendar: calendar, locale: locale)
        if let workout, let source = sourceLabel(workout), !workout.isCoachSet || workout.coachEdited || day.workouts.isEmpty {
            line += " \(source)."
        }
        if let workout, workout.locked, !workout.isCoachSet { line += " Locked." }
        if let changed = changeLabel(day) { line += " \(changed)." }
        if let queued {
            line += " \(queued.title), \(queued.summary), waiting to sync."
        } else if let workout, isHeld(workout.id) {
            line += " Waiting to sync."
        }
        if guards.isAfterPlanEnd(day.iso), let planEndLabel { line += " \(planEndLabel)." }
        return line
    }

    private func dayLabel(
        _ day: CoachDay, workout: CoachWorkoutSummary?, queued: PendingCoachWorkout?, offersAdd: Bool
    ) -> some View {
        Group {
            if showsList {
                VStack(alignment: .leading, spacing: 4) {
                    Text(shortDate(day.date)).font(.labelLGScaled.weight(.semibold))
                    let title = day.workouts.first.map { CoachMetricFormat.workoutTitle($0.workout.type) }
                        ?? queued?.title ?? (offersAdd ? "Add workout" : afterPlanTitle(day) ?? day.marker.label)
                    Text(title).font(.bodyMDScaled)
                    if let workout, let metric = workoutMetric(workout) {
                        Text(metric).font(.labelLGScaled)
                    } else if let queued {
                        Text(queued.summary).font(.labelLGScaled)
                    }
                    agendaMarkers(day, workout: workout, queued: queued)
                }
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                .padding(10)
            } else {
                VStack(spacing: 5) {
                    Text(format("EEEEE d", day.date)).font(.system(size: 11, weight: .semibold))
                        .fixedSize(horizontal: true, vertical: false)
                    Image(systemName: dayIcon(day, workout: workout, queued: queued, offersAdd: offersAdd))
                        .font(.system(size: 14, weight: .medium))
                        .frame(height: 17)
                    Text(workout.flatMap(workoutMetric) ?? queued.flatMap(queuedMetric) ?? " ")
                        .font(.system(size: 10, weight: .medium))
                        .lineLimit(1)
                        .minimumScaleFactor(0.65)
                    HStack(spacing: 2) {
                        if let workout, let glyph = sourceIcon(workout) { Image(systemName: glyph) }
                        if changeLabel(day) != nil { Image(systemName: "arrow.triangle.swap") }
                        if queued != nil || workout.map({ isHeld($0.id) }) == true { Image(systemName: "clock") }
                        if day.iso < todayISO || workout?.completed == true {
                            Image(systemName: day.marker.icon)
                        }
                    }
                    .font(.system(size: 9, weight: .semibold))
                    .frame(height: 11)
                }
                .padding(.vertical, 7)
                .frame(maxWidth: .infinity, minHeight: 68)
            }
        }
        .foregroundStyle(day.iso < todayISO || guards.isAfterPlanEnd(day.iso) ? Color.textSecondary : Color.textPrimary)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 9))
        .overlay {
            if day.iso == todayISO {
                RoundedRectangle(cornerRadius: 9).strokeBorder(Color.accentPrimary, lineWidth: 1)
            }
        }
        .contentShape(.rect)
    }

    @ViewBuilder
    private func agendaMarkers(_ day: CoachDay, workout: CoachWorkoutSummary?, queued: PendingCoachWorkout?) -> some View {
        if let workout, let source = sourceLabel(workout), let icon = sourceIcon(workout) {
            Label(source, systemImage: icon).foregroundStyle(Color.textSecondary)
        }
        if let changed = changeLabel(day) {
            Label(changed, systemImage: "arrow.triangle.swap").foregroundStyle(Color.accentEnergyText)
        }
        if queued != nil || workout.map({ isHeld($0.id) }) == true {
            Label("Waiting to sync", systemImage: "clock").foregroundStyle(Color.textSecondary)
        }
        if day.iso < todayISO && !day.workouts.isEmpty || workout?.completed == true {
            Label(day.marker.label, systemImage: day.marker.icon).foregroundStyle(Color.textSecondary)
        }
    }

    private func afterPlanTitle(_ day: CoachDay) -> String? {
        guards.isAfterPlanEnd(day.iso) && day.workouts.isEmpty ? CoachCalendarGuards.afterPlan : nil
    }

    private func sourceLabel(_ workout: CoachWorkoutSummary) -> String? {
        if workout.coachEdited { return workout.isCoachSet ? "Edited by you" : "Edited by a coach" }
        if workout.isCoachSet { return "Set by you" }
        return workout.source == "coach" ? "From a coach" : nil
    }

    private func sourceIcon(_ workout: CoachWorkoutSummary) -> String? {
        if workout.locked { return "lock.fill" }
        if workout.coachEdited { return "pencil" }
        return workout.source == "coach" ? "person.fill" : nil
    }

    private func dayIcon(
        _ day: CoachDay, workout: CoachWorkoutSummary?, queued: PendingCoachWorkout?, offersAdd: Bool
    ) -> String {
        if offersAdd { return "plus" }
        switch workout?.type ?? queued?.params.p_type {
        case "hill": return "mountain.2"
        case "intervals", "fartlek": return "timer"
        case "race-pace", "race", "time-trial": return "flag.checkered"
        case "tempo": return "speedometer"
        case "rest", nil: return day.marker == .extra ? "figure.run" : "moon"
        default: return "figure.run"
        }
    }

    private func workoutMetric(_ workout: CoachWorkoutSummary) -> String? {
        metric(distance: workout.plannedDistance, minutes: workout.plannedDurationMinutes)
    }

    private func queuedMetric(_ item: PendingCoachWorkout) -> String? {
        metric(distance: item.params.p_distance, minutes: item.params.p_duration)
    }

    private func metric(distance: Double, minutes: Int?) -> String? {
        if distance > 0 { return "\(CoachWorkoutFormat.distance(distance)) km" }
        if let minutes, minutes > 0 { return "\(minutes) min" }
        return nil
    }

    private func shortDate(_ date: Date) -> String { format("d MMM", date) }

    private func format(_ template: String, _ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.setLocalizedDateFormatFromTemplate(template)
        return formatter.string(from: date)
    }
}

/// C8.9 drop and move rules for the calendar, kept apart from the view so CI tests them
/// (the interactive smoke test only runs with COACH_CALENDAR_SMOKE set).
nonisolated struct CoachCalendarGuards: Equatable, Sendable {
    static let pastDay = "Can't move to a past day"
    static let afterPlan = "After the plan"

    let todayISO: String
    let planEndISO: String?

    func isAfterPlanEnd(_ iso: String) -> Bool { planEndISO.map { iso > $0 } ?? false }

    /// Past days take the drop only to say why it snapped back; other days need room for it.
    func receivesDrop(_ iso: String, canReceiveMove: Bool) -> Bool {
        iso < todayISO || canReceiveMove
    }

    /// Why a workout can't move to `iso`, or nil when the move can go ahead.
    func blockedMove(to iso: String, waiting: Bool, planEndLabel: String?) -> String? {
        if iso < todayISO { return Self.pastDay }
        if isAfterPlanEnd(iso) { return planEndLabel ?? CoachWorkoutCopy.dateTaken }
        if waiting { return CoachWorkoutCopy.dateTaken }
        return nil
    }
}
