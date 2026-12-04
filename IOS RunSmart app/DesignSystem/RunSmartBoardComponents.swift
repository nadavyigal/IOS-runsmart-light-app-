import SwiftUI

// Step 2 building blocks drawn on the canvas boards (DESIGN.md section 5 and 6).
// Look only: each one takes plain values and callbacks, no services.

// MARK: Workout type tile

/// 38 pt gradient tile with a white glyph (DESIGN.md "Workout type tiles").
struct WorkoutTypeTile: View {
    var kind: WorkoutKind?
    var size: CGFloat = 38

    var body: some View {
        RoundedRectangle(cornerRadius: RunSmartRadius.icon, style: .continuous)
            .fill(fill)
            .frame(width: size, height: size)
            .overlay {
                if let kind {
                    Image(systemName: kind.symbol)
                        .font(.system(size: size * 0.42, weight: .bold))
                        .foregroundStyle(Color.onAccent)
                } else {
                    Capsule()
                        .fill(Color.textDisabled)
                        .frame(width: size * 0.32, height: 2)
                }
            }
            .accessibilityHidden(true)
    }

    private var fill: AnyShapeStyle {
        guard let kind else { return AnyShapeStyle(Color.surfaceElevated) }
        let colors = Self.gradient(for: kind)
        return AnyShapeStyle(LinearGradient(colors: colors, startPoint: .topLeading, endPoint: .bottomTrailing))
    }

    static func gradient(for kind: WorkoutKind) -> [Color] {
        switch kind {
        case .easy, .recovery, .parkrun:
            return [Color(rgbHex: 0x34D399), Color(rgbHex: 0x2DDC82)]
        case .tempo, .intervals, .hills, .race:
            return [Color(rgbHex: 0xFACC15), Color(rgbHex: 0xFB923C)]
        case .strength:
            return [Color(rgbHex: 0x5EEAD4), Color(rgbHex: 0x60A5FA)]
        case .long:
            return [Color(rgbHex: 0x34D399), Color(rgbHex: 0xA78BFA)]
        }
    }
}

// MARK: Week dots

enum WeekDotState: Hashable {
    case done
    case today
    case planned
    case rest
}

struct WeekDotDay: Identifiable, Hashable {
    var id: Date { date }
    var date: Date
    var letter: String
    var state: WeekDotState
    /// Every workout on this day, the one the dot shows first.
    var workouts: [WorkoutSummary]
    var accessibilityText: String

    var workout: WorkoutSummary? { workouts.first }
}

/// Seven 30 pt dots with day letters (DESIGN.md "Week strip").
struct WeekDotStrip: View {
    var days: [WeekDotDay]
    var onDay: (WorkoutSummary) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(days) { day in
                if day.workouts.count > 1 {
                    // Two or more sessions: tap opens a menu, so each one is reachable.
                    Menu {
                        ForEach(day.workouts) { workout in
                            Button {
                                onDay(workout)
                            } label: {
                                Label(
                                    workout.isComplete ? "\(workout.title), done" : workout.title,
                                    systemImage: workout.isComplete ? "checkmark.circle" : workout.kind.symbol
                                )
                            }
                        }
                    } label: {
                        dayLabel(day)
                    }
                    .menuStyle(.button)
                    .buttonStyle(.plain)
                    .accessibilityLabel(day.accessibilityText)
                    .accessibilityHint("Choose a workout")
                } else {
                    Button {
                        if let workout = day.workout { onDay(workout) }
                    } label: {
                        dayLabel(day)
                    }
                    .buttonStyle(.plain)
                    .disabled(day.workout == nil)
                    .accessibilityLabel(day.accessibilityText)
                }
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("today.weekDots")
    }

    private func dayLabel(_ day: WeekDotDay) -> some View {
        VStack(spacing: 5) {
            Text(day.letter)
                .font(.tabLabel)
                .foregroundStyle(day.state == .today ? Color.accentPrimary : Color.textTertiary)
            dot(for: day.state)
                .overlay(alignment: .topTrailing) {
                    if day.workouts.count > 1 {
                        Text(verbatim: "\(day.workouts.count)")
                            .font(.system(size: 10, weight: .heavy))
                            .foregroundStyle(Color.onAccent)
                            .frame(minWidth: 16, minHeight: 16)
                            .background(Color.textPrimary, in: Circle())
                            .overlay(Circle().stroke(Color.surfaceBase, lineWidth: 1.5))
                            .offset(x: 5, y: -4)
                            .accessibilityHidden(true)
                    }
                }
        }
        .frame(maxWidth: .infinity, minHeight: 44)
        .contentShape(Rectangle())
    }

    @ViewBuilder
    private func dot(for state: WeekDotState) -> some View {
        switch state {
        case .done:
            Circle()
                .fill(Color.accentPrimary)
                .frame(width: 30, height: 30)
                .overlay(
                    Image(systemName: "checkmark")
                        .font(.system(size: 12, weight: .heavy))
                        .foregroundStyle(Color.onAccent)
                )
        case .today:
            Circle()
                .strokeBorder(Color.accentPrimary, lineWidth: 2)
                .frame(width: 30, height: 30)
        case .planned:
            Circle()
                .strokeBorder(Color.borderStrong, lineWidth: 1.5)
                .frame(width: 30, height: 30)
        case .rest:
            Capsule()
                .fill(Color.textDisabled)
                .frame(width: 10, height: 2)
                .frame(width: 30, height: 30)
        }
    }

    /// Builds the seven days of the week that holds `today`, in the calendar's own order.
    static func days(
        for workouts: [WorkoutSummary],
        today: Date = Date(),
        calendar: Calendar = .current
    ) -> [WeekDotDay] {
        guard let interval = calendar.dateInterval(of: .weekOfYear, for: today) else { return [] }
        let letterFormatter = DateFormatter()
        letterFormatter.calendar = calendar
        letterFormatter.dateFormat = "EEEEE"
        let nameFormatter = DateFormatter()
        nameFormatter.calendar = calendar
        nameFormatter.dateFormat = "EEEE"
        return (0..<7).compactMap { offset -> WeekDotDay? in
            guard let date = calendar.date(byAdding: .day, value: offset, to: interval.start) else { return nil }
            let dayWorkouts = workouts.filter { calendar.isDate($0.scheduledDate, inSameDayAs: date) }
            // Open sessions first, so the dot and a single tap go to what is still to do.
            let ordered = dayWorkouts.filter { !$0.isComplete } + dayWorkouts.filter(\.isComplete)
            let workout = ordered.first
            let isToday = calendar.isDate(date, inSameDayAs: today)
            let state: WeekDotState
            if let workout, workout.isComplete {
                state = .done
            } else if isToday {
                state = .today
            } else if workout != nil {
                state = .planned
            } else {
                state = .rest
            }
            let name = nameFormatter.string(from: date)
            var detail: String
            switch state {
            case .done: detail = "\(workout?.title ?? "Workout"), done"
            case .today: detail = workout.map { "today, \($0.title)" } ?? "today, rest"
            case .planned: detail = workout?.title ?? "Workout"
            case .rest: detail = "rest"
            }
            if ordered.count > 1 {
                let list = ordered.map { $0.isComplete ? "\($0.title), done" : $0.title }.joined(separator: "; ")
                detail = (isToday ? "today, " : "") + "\(ordered.count) workouts: \(list)"
            }
            return WeekDotDay(
                date: date,
                letter: letterFormatter.string(from: date),
                state: state,
                workouts: ordered,
                accessibilityText: "\(name), \(detail)"
            )
        }
    }
}

// MARK: Nudge row

/// A one-line prompt with an action word (DESIGN.md "Nudge row").
/// Berry for AI Coach, blue for a human coach.
struct NudgeRow<Leading: View>: View {
    enum Tone { case berry, coach }

    var tone: Tone = .berry
    var text: String
    var actionTitle: String
    var action: () -> Void
    @ViewBuilder var leading: Leading

    var body: some View {
        Button(action: action) {
            HStack(spacing: 12) {
                leading
                Text(verbatim: text)
                    .font(.bodySM)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: .infinity, alignment: .leading)
                Text(verbatim: actionTitle)
                    .font(.bodySM.weight(.bold))
                    .foregroundStyle(accentText)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 44)
            .background(accent.opacity(tone == .berry ? 0.06 : 0.08), in: RoundedRectangle(cornerRadius: RunSmartRadius.tile, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RunSmartRadius.tile, style: .continuous)
                    .stroke(accent.opacity(tone == .berry ? 0.18 : 0.25), lineWidth: 1)
            )
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private var accent: Color { tone == .berry ? .accentPrimary : .accentRecovery }
    private var accentText: Color { tone == .berry ? .accentPrimary : .accentRecoveryText }
}

// MARK: Stat tile

/// Small white tile: value 19 bold, label 11 semibold (TodayAthlete stat row).
struct BoardStatTile: View {
    var value: String
    var label: String

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(verbatim: value)
                .font(.metricSM)
                .foregroundStyle(Color.textPrimary)
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            Text(verbatim: label)
                .font(.tabLabel)
                .foregroundStyle(Color.textTertiary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(12)
        .background(Color.surfaceCard, in: RoundedRectangle(cornerRadius: RunSmartRadius.tile, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: RunSmartRadius.tile, style: .continuous).stroke(Color.border, lineWidth: 1))
        .accessibilityElement(children: .combine)
    }
}

// MARK: AI Coach header button

/// 44 x 44 berry-soft button with the sparkle glyph (DESIGN.md "Header").
struct AICoachHeaderButton: View {
    var action: () -> Void

    var body: some View {
        Button(action: action) {
            Image(systemName: "sparkles")
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(Color.accentPrimary)
                .frame(width: 44, height: 44)
                .background(Color.accentPrimarySoft, in: RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous)
                        .stroke(Color.accentPrimary.opacity(0.3), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Ask AI Coach")
    }
}

// MARK: Board header

/// Screen header: 27 heavy title over a 14 pt meta line (TodayAthlete, PlanAthlete).
struct BoardScreenTitle: View {
    var title: String
    var font: Font = .displayMD

    var body: some View {
        Text(verbatim: title)
            .font(font)
            .foregroundStyle(Color.textPrimary)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityAddTraits(.isHeader)
    }
}

// MARK: Coach badge

/// "From Dana" pill on a coach-set workout (TodayCoach pin 1, PlanCoach pin 2).
struct CoachSetBadge: View {
    var coachName: String
    /// When set, the pill shows the full coach tag (C8.2 "From", C8.4 "Edited by", C8.15 "Changed by you").
    var workout: WorkoutSummary? = nil

    private var label: String {
        guard let workout else { return CoachWorkoutCopy.fromCoach(coachName) }
        return CoachLockTag.text(coachName: coachName, fromCoach: workout.coachCreated, edited: workout.coachEdited,
                                 rest: workout.coachRest, changedByYou: workout.athleteChange != nil)
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(systemName: "person.fill")
                .font(.system(size: 10, weight: .bold))
            Text(verbatim: label)
        }
        .font(.labelSM)
        .foregroundStyle(Color.accentPrimary)
        .padding(.horizontal, 9)
        .padding(.vertical, 4)
        .background(Color.accentPrimary.opacity(0.12), in: Capsule())
        .accessibilityElement(children: .combine)
    }
}

// MARK: States (DESIGN.md section 6)

/// Skeleton block: radius 12, cream-berry shimmer gradient.
struct SkeletonBlock: View {
    var height: CGFloat
    var cornerRadius: CGFloat = 12

    var body: some View {
        RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
            .fill(
                LinearGradient(
                    colors: [Color.shimmer, Color.shimmerHighlight, Color.shimmer],
                    startPoint: .leading,
                    endPoint: .trailing
                )
            )
            .frame(maxWidth: .infinity)
            .frame(height: height)
            .accessibilityHidden(true)
    }
}

/// Empty and error layout: 64 pt disc, 21 heavy title, 15 body, then the buttons.
struct BoardStateMessage<Actions: View>: View {
    var symbol: String
    var title: String
    var message: String
    @ViewBuilder var actions: Actions

    var body: some View {
        VStack(spacing: 12) {
            Image(systemName: symbol)
                .font(.system(size: 24, weight: .semibold))
                .foregroundStyle(Color.accentPrimary)
                .frame(width: 64, height: 64)
                .background(Color.surfaceElevated, in: Circle())
                .accessibilityHidden(true)
            Text(verbatim: title)
                .font(.headingLG)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            Text(verbatim: message)
                .font(.bodyMD)
                .foregroundStyle(Color.textBody)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            actions
                .padding(.top, 6)
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 18)
        .padding(.vertical, 24)
    }
}

/// Secondary pill: white, 1 px strong border, Night 15 bold (DESIGN.md Buttons).
struct BoardSecondaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .bold))
            .foregroundStyle(Color.textPrimary)
            .padding(.vertical, 14)
            .padding(.horizontal, 16)
            .frame(maxWidth: .infinity, minHeight: 48)
            .background(configuration.isPressed ? Color.surfaceElevated : Color.surfaceCard, in: Capsule(style: .continuous))
            .overlay(Capsule(style: .continuous).stroke(Color.borderStrong, lineWidth: 1))
    }
}

/// Tertiary: no fill, 15 semibold grey, 44 pt tall.
struct BoardTertiaryButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 15, weight: .semibold))
            .foregroundStyle(Color.textSecondary)
            .frame(minHeight: 44)
            .opacity(configuration.isPressed ? 0.6 : 1)
    }
}

/// Hero CTA ("Start run"): primary pill at 17 heavy with the berry glow.
struct HeroCTAButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.system(size: 17, weight: .heavy))
            .foregroundStyle(isEnabled ? Color.onAccent : Color.textSecondary)
            .padding(.vertical, 16)
            .padding(.horizontal, 18)
            .frame(maxWidth: .infinity, minHeight: 52)
            .background(
                isEnabled ? (configuration.isPressed ? Color.accentPrimaryPressed : Color.accentPrimary) : Color.controlDisabled,
                in: Capsule(style: .continuous)
            )
            .shadow(color: Color.accentPrimary.opacity(isEnabled ? 0.25 : 0), radius: 15, y: 8)
            .scaleEffect(configuration.isPressed && isEnabled ? 0.98 : 1)
            .animation(.spring(response: 0.24, dampingFraction: 0.74), value: configuration.isPressed)
    }
}
