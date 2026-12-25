import SwiftUI

// P4.3: the coach's athlete list (board CoachPlanAthletes). One card per group, rows inside it.

/// P4.3: the Athletes navigation path lives above the screen, so switching Plan to My plan and back
/// (which rebuilds the Athletes screen) keeps the athlete the coach had open.
@Observable
@MainActor
final class CoachAthletesNavigation {
    var path = NavigationPath()
    private(set) var ownerID: UUID?

    /// A different coach signed in: start from the list.
    func prepare(for owner: UUID) {
        guard ownerID != owner else { return }
        ownerID = owner
        path = NavigationPath()
    }

    /// Sign-out or the account is no longer a coach: drop any open athlete.
    func reset() {
        ownerID = nil
        path = NavigationPath()
    }
}

/// P4.3: the count on the Athletes pill. Nil until the roster is honest to show.
enum CoachAthletesPillCount {
    /// A real zero is fine. An empty list after a failed runs read, or a failed load with no rows, is not.
    static func resolve(
        ownerID: UUID?,
        rosterOwnerID: UUID?,
        updatedAt: Date?,
        rowCount: Int,
        runsLoaded: Bool?,
        failure: Bool
    ) -> Int? {
        guard updatedAt != nil, rosterOwnerID == ownerID else { return nil }
        if rowCount == 0 {
            if failure { return nil }
            if runsLoaded == false { return nil }
        }
        return rowCount
    }
}

/// P4.3: the roster groups, in screen order. Empty groups are left out.
enum CoachRosterSection: String, CaseIterable, Equatable {
    case needsYou = "Needs you"
    case onTrack = "On track"
    case noPlan = "No plan yet"

    var statuses: Set<CoachAthleteRow.Status> {
        switch self {
        case .needsYou: [.behind]
        case .onTrack: [.onTrack]
        case .noPlan: [.noPlan, .joining]
        }
    }

    /// F24: with Today's verdict, Today decides who needs the coach, so both lists name the same people.
    static func section(_ row: CoachAthleteRow, today: CoachTodayRow? = nil) -> CoachRosterSection {
        if let today, today.group.needsYou { return .needsYou }
        if noPlan.statuses.contains(row.status) { return .noPlan }
        return today == nil && needsYou.statuses.contains(row.status) ? .needsYou : .onTrack
    }

    /// "Needs you" keeps Today's order (pain first). The other groups keep the roster's.
    static func groups(
        _ rows: [CoachAthleteRow], today: CoachTodaySnapshot? = nil
    ) -> [(section: CoachRosterSection, rows: [CoachAthleteRow])] {
        let order = Dictionary((today?.rows ?? []).enumerated().map { ($0.element.id, $0.offset) }, uniquingKeysWith: min)
        let sections = Dictionary(grouping: rows) { section($0, today: today?.row(for: $0.id)) }
        return allCases.compactMap { section in
            guard var matching = sections[section] else { return nil }
            if section == .needsYou, today?.runsLoaded == true {
                matching = matching.enumerated().sorted { lhs, rhs in
                    (order[lhs.element.id] ?? .max, lhs.offset) < (order[rhs.element.id] ?? .max, rhs.offset)
                }.map(\.element)
            }
            return (section, matching)
        }
    }
}

/// P4.3: the words on a roster row.
enum CoachRosterRowCopy {
    /// "2 of 3 this week · Ran today". No week count when nothing is planned.
    static func detail(_ row: CoachAthleteRow, now: Date = .now, calendar: Calendar = .current) -> String {
        let last = lastRun(row.lastRun, now: now, calendar: calendar)
        guard row.planned > 0 else { return last }
        return "\(row.done) of \(row.planned) this week · \(last)"
    }

    static func lastRun(_ date: Date?, now: Date = .now, calendar: Calendar = .current) -> String {
        guard let date else { return "No runs yet" }
        let day = calendar.startOfDay(for: date)
        let today = calendar.startOfDay(for: now)
        if day == today { return "Ran today" }
        let relative = RelativeDateTimeFormatter()
        relative.dateTimeStyle = .named
        relative.calendar = calendar
        return "Ran \(relative.localizedString(for: day, relativeTo: today))"
    }

    /// The chip on the right. On track rows have none (board CoachPlanAthletes).
    /// With Today's verdict the chip is Today's chip (F24).
    static func chip(_ row: CoachAthleteRow, today: CoachTodayRow? = nil) -> String? {
        switch CoachRosterSection.section(row, today: today) {
        case .needsYou:
            today?.chipText ?? (row.missed > 0 ? "Missed \(row.missed)" : CoachAthleteRow.Status.behind.rawValue)
        case .onTrack: nil
        case .noPlan: row.status.rawValue
        }
    }

    /// VoiceOver: the group, then the chip when it adds something.
    static func spokenStatus(_ row: CoachAthleteRow, today: CoachTodayRow? = nil) -> String {
        let status: String
        switch CoachRosterSection.section(row, today: today) {
        case .needsYou: status = today == nil ? CoachAthleteRow.Status.behind.rawValue : CoachRosterSection.needsYou.rawValue
        case .onTrack: status = CoachAthleteRow.Status.onTrack.rawValue
        case .noPlan: status = row.status.rawValue
        }
        guard let chip = chip(row, today: today), chip != status else { return status }
        return "\(status). \(chip)"
    }
}

/// P4.3: one group card: the label and count on top, rows with a divider between them.
struct CoachRosterGroupCard: View {
    let section: CoachRosterSection
    let rows: [CoachAthleteRow]
    let coachV2: Bool
    let athletesNeedingUpdate: Set<UUID>
    /// F24: Today's verdicts, so a row says here what it says on Today. Nil with v2 off.
    var today: CoachTodaySnapshot? = nil
    /// Plan Mode failed to load: the stack holds navigation until it loads, so rows show without a link.
    var opensDetail = true

    var body: some View {
        ContentCard(padding: 0) {
            VStack(alignment: .leading, spacing: 0) {
                SectionLabel(title: "\(section.rawValue) · \(rows.count)")
                    .padding(.horizontal, 18)
                    .padding(.top, 14)
                    .padding(.bottom, 2)
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("\(section.rawValue), \(rows.count)")
                    .accessibilityAddTraits(.isHeader)
                ForEach(Array(rows.enumerated()), id: \.element.id) { index, row in
                    let needsUpdate = athletesNeedingUpdate.contains(row.id)
                    if opensDetail {
                        NavigationLink(value: CoachAthleteDestination(
                            athleteID: row.id, name: row.athlete.displayName, coachV2: coachV2,
                            needsLatestApp: needsUpdate
                        )) {
                            CoachRosterRow(row: row, today: today?.row(for: row.id), needsLatestApp: needsUpdate)
                        }
                        .buttonStyle(.plain)
                    } else {
                        CoachRosterRow(row: row, today: today?.row(for: row.id), needsLatestApp: needsUpdate, showsChevron: false)
                    }
                    if index < rows.count - 1 {
                        Divider().overlay(Color.border).padding(.leading, 18)
                    }
                }
            }
            .padding(.bottom, 4)
        }
        .accessibilityIdentifier("coach-roster-\(section)")
    }
}

/// P4.3: an athlete row: monogram, name, week line, chip, chevron.
struct CoachRosterRow: View {
    let row: CoachAthleteRow
    var today: CoachTodayRow? = nil
    var needsLatestApp = false
    var showsChevron = true
    @Environment(\.dynamicTypeSize) private var size

    private var detail: String { CoachRosterRowCopy.detail(row) }
    private var chip: String? { CoachRosterRowCopy.chip(row, today: today) }
    /// From XXL the chip moves under the name (as the Coach Today rows do).
    private var stacked: Bool { size >= .xxLarge }

    var body: some View {
        HStack(alignment: stacked ? .top : .center, spacing: 12) {
            // Fixed size: the initials fill a fixed circle and would truncate at AX sizes. The row reads the name.
            Text(LeaveCoachCopy.monogram(for: row.athlete.displayName))
                .font(.system(size: 13, weight: .bold))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
                .foregroundStyle(Color.accentPrimary)
                .frame(width: 40, height: 40)
                .background(Color.surfaceElevated, in: Circle())
            VStack(alignment: .leading, spacing: 2) {
                Text(row.athlete.displayName)
                    .font(.bodyLGScaled.weight(.bold))
                    .foregroundStyle(Color.textPrimary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(detail)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                if needsLatestApp {
                    // UX spec A.5, mixed versions (C7.0 AC6). Later v2 actions use this as their disabled reason.
                    Text(CoachAthleteUpdateCopy.needsUpdate(row.athlete.displayName))
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if stacked, let chip { chipView(chip).padding(.top, 4) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !stacked, let chip { chipView(chip) }
            if showsChevron {
                Image(systemName: "chevron.right")
                    .font(.labelLGScaled.weight(.semibold))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
        }
        .padding(.horizontal, 18)
        .padding(.vertical, 11)
        .frame(minHeight: 44)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(accessibilityText)
    }

    private func chipView(_ text: String) -> some View {
        Text(text)
            .font(.labelLGScaled.weight(.bold))
            .foregroundStyle(Color.chipText(for: chipColor))
            .padding(.horizontal, 10)
            .padding(.vertical, 5)
            .background(chipColor.opacity(0.16), in: Capsule())
            .fixedSize()
    }

    private var chipColor: Color {
        switch CoachRosterSection.section(row, today: today) {
        case .needsYou: Color.accentEnergy
        case .onTrack: Color.accentSuccess
        case .noPlan: Color.textSecondary
        }
    }

    private var accessibilityText: String {
        let name = row.athlete.displayName
        var parts = [name, detail, CoachRosterRowCopy.spokenStatus(row, today: today)]
        if needsLatestApp { parts.append(CoachAthleteUpdateCopy.needsUpdate(name)) }
        return parts.joined(separator: ". ") + "."
    }
}
