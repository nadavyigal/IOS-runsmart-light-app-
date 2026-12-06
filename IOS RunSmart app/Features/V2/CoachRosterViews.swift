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

    static func groups(_ rows: [CoachAthleteRow]) -> [(section: CoachRosterSection, rows: [CoachAthleteRow])] {
        allCases.compactMap { section in
            let matching = rows.filter { section.statuses.contains($0.status) }
            return matching.isEmpty ? nil : (section, matching)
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
    static func chip(_ row: CoachAthleteRow) -> String? {
        switch row.status {
        case .behind: row.missed > 0 ? "Missed \(row.missed)" : CoachAthleteRow.Status.behind.rawValue
        case .onTrack: nil
        case .noPlan, .joining: row.status.rawValue
        }
    }
}

/// P4.3: one group card: the label and count on top, rows with a divider between them.
struct CoachRosterGroupCard: View {
    let section: CoachRosterSection
    let rows: [CoachAthleteRow]
    let coachV2: Bool
    let athletesNeedingUpdate: Set<UUID>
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
                            CoachRosterRow(row: row, needsLatestApp: needsUpdate)
                        }
                        .buttonStyle(.plain)
                    } else {
                        CoachRosterRow(row: row, needsLatestApp: needsUpdate, showsChevron: false)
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
    var needsLatestApp = false
    var showsChevron = true
    @Environment(\.dynamicTypeSize) private var size

    private var detail: String { CoachRosterRowCopy.detail(row) }
    private var chip: String? { CoachRosterRowCopy.chip(row) }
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
        switch row.status {
        case .behind: Color.accentEnergy
        case .onTrack: Color.accentSuccess
        case .noPlan, .joining: Color.textSecondary
        }
    }

    private var accessibilityText: String {
        let name = row.athlete.displayName
        var parts = [name, detail, row.status.rawValue]
        if let chip, chip != row.status.rawValue { parts.append(chip) }
        if needsLatestApp { parts.append(CoachAthleteUpdateCopy.needsUpdate(name)) }
        return parts.joined(separator: ". ") + "."
    }
}
