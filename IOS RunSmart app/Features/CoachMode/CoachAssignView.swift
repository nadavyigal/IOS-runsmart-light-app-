import Network
import SwiftUI

// C8.11: B9 assign flow (workout → date → athletes → review) and B10 result (UX spec §B.7, §B.8).
// Opened from the Coach tab's ⋯ menu and from a template's "Assign" swipe, behind `coachV2Enabled`.
// One `coach_assign_workout` call; offline is blocked (no outbox for an all-or-nothing add).

struct CoachAssignView: View {
    @State var model: CoachAssignModel
    /// Tests and screenshots set this; the app reads the network path.
    var watchesNetwork = true
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var buildsWorkout = false
    @State private var pathMonitor: NWPathMonitor?

    var body: some View {
        NavigationStack {
            content
                .background(Color.surfaceBase.ignoresSafeArea())
                .navigationTitle(CoachAssignCopy.title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        if isFinished {
                            Button(CoachAssignCopy.done) { dismiss() }
                                .accessibilityIdentifier("coachAssign.done")
                        } else {
                            Button(CoachAssignCopy.cancel) { dismiss() }
                                .disabled(model.isSubmitting)
                                .accessibilityIdentifier("coachAssign.cancel")
                        }
                    }
                }
        }
        // Nothing is written until "Add for {n}", so a swipe-down only loses the picks; not while sending.
        .interactiveDismissDisabled(model.isSubmitting)
        .task {
            if model.step == .workout { await model.loadTemplates() }
        }
        .onAppear(perform: startMonitor)
        .onDisappear(perform: stopMonitor)
        .sheet(isPresented: $buildsWorkout) {
            CoachWorkoutEditorView(
                model: CoachWorkoutEditorModel(assigning: newDraft, today: model.today, calendar: model.calendar) { draft in
                    model.choose(.new(draft))
                },
                onFinish: { _ in }
            )
        }
    }

    private var newDraft: CoachWorkoutDraft? {
        if case .new(let draft) = model.workout { return draft }
        return nil
    }

    private var isFinished: Bool {
        if case .done = model.submit { return true }
        return false
    }

    @ViewBuilder
    private var content: some View {
        switch model.submit {
        case .done(let outcome):
            result(outcome)
        default:
            VStack(spacing: 0) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        stepHeader
                        if !model.isOnline {
                            banner(CoachAssignCopy.offline, systemImage: "wifi.slash", id: "coachAssign.offline")
                        }
                        switch model.step {
                        case .workout: workoutStep
                        case .date: dateStep
                        case .athletes: athletesStep
                        case .review: reviewStep
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                }
                footer
            }
        }
    }

    // MARK: Header and footer

    private var stepHeader: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(verbatim: CoachAssignCopy.step(model.stepNumber, of: model.stepCount))
                .font(.labelSMScaled)
                .foregroundStyle(Color.textSecondary)
            Text(verbatim: stepTitle)
                .font(.headingMDScaled)
                .foregroundStyle(Color.textPrimary)
                .accessibilityAddTraits(.isHeader)
            if model.step != .workout, let workout = model.workout {
                Text(verbatim: workout.name)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .naturalTextDirection(workout.name)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coachAssign.step")
    }

    private var stepTitle: String {
        switch model.step {
        case .workout: CoachAssignCopy.stepWorkout
        case .date: CoachAssignCopy.stepDate
        case .athletes: CoachAssignCopy.stepAthletes
        case .review: CoachAssignCopy.stepReview
        }
    }

    private var footer: some View {
        let layout = typeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(spacing: 10))
            : AnyLayout(HStackLayout(spacing: 12))
        return layout {
            if model.canGoBack {
                Button(CoachAssignCopy.back) { model.back() }
                    .buttonStyle(NeonButtonStyle(isDestructive: true))
                    .accessibilityIdentifier("coachAssign.back")
            }
            if model.step == .review {
                submitButton
            } else {
                Button(CoachAssignCopy.next) { Task { await model.next() } }
                    .buttonStyle(NeonButtonStyle())
                    .disabled(!model.canGoNext)
                    .accessibilityIdentifier("coachAssign.next")
            }
        }
        .padding()
        .background(Color.surfaceBase)
    }

    private var submitButton: some View {
        Button {
            Task { await model.send() }
        } label: {
            Group {
                if model.isSubmitting {
                    HStack(spacing: 8) {
                        ButtonSpinner()
                        Text(verbatim: CoachAssignCopy.adding(model.review.count))
                    }
                } else {
                    Text(verbatim: CoachAssignCopy.addFor(model.review.count))
                }
            }
            .frame(maxWidth: .infinity, minHeight: 20)
        }
        .buttonStyle(NeonButtonStyle())
        .disabled(!model.canSubmit)
        .accessibilityIdentifier("coachAssign.submit")
    }

    // MARK: Step 1: workout

    private var workoutStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Button { buildsWorkout = true } label: {
                choiceRow(title: newDraft?.summary ?? CoachAssignCopy.newWorkout,
                          detail: newDraft == nil ? CoachAssignCopy.newWorkoutDetail : CoachAssignCopy.newWorkout,
                          isSelected: newDraft != nil, systemImage: "plus.circle")
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("coachAssign.newWorkout")

            Text(CoachAssignCopy.templates)
                .font(.labelSMScaled.weight(.semibold))
                .foregroundStyle(Color.textSecondary)
                .padding(.top, 4)
                .accessibilityAddTraits(.isHeader)

            switch model.templatesLoad {
            case .idle, .loading:
                ProgressView()
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .accessibilityLabel("Loading templates")
            case .failed:
                note(CoachAssignCopy.templatesFailed, id: "coachAssign.templatesFailed")
            case .loaded:
                if model.templates.isEmpty {
                    note(CoachAssignCopy.noTemplates, id: "coachAssign.noTemplates")
                }
                ForEach(model.templates) { template in
                    Button { model.choose(.template(template)) } label: {
                        choiceRow(title: template.name, detail: template.summary,
                                  isSelected: model.workout == .template(template), systemImage: nil)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("coachAssign.template")
                }
            }
        }
    }

    private func choiceRow(title: String, detail: String, isSelected: Bool, systemImage: String?) -> some View {
        ContentCard {
            HStack(alignment: .top, spacing: 12) {
                if let systemImage {
                    Image(systemName: systemImage)
                        .font(.title3)
                        .foregroundStyle(Color.accentPrimary)
                        .accessibilityHidden(true)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: title)
                        .font(.bodyLGScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .naturalTextDirection(title)
                    Text(verbatim: detail)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                checkmark(isSelected)
            }
            .frame(minHeight: 44)
        }
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
        .accessibilityAddTraits(isSelected ? [.isButton, .isSelected] : .isButton)
    }

    private func checkmark(_ on: Bool) -> some View {
        Image(systemName: on ? "checkmark.circle.fill" : "circle")
            .font(.title3)
            .foregroundStyle(on ? Color.accentPrimary : Color.textTertiary)
            .accessibilityHidden(true)
    }

    // MARK: Step 2: date

    private var dateStep: some View {
        ContentCard {
            DatePicker(selection: $model.date, in: model.dateRange, displayedComponents: .date) {
                Text(CoachAssignCopy.stepDate).font(.bodyLGScaled)
            }
            .datePickerStyle(.graphical)
            .environment(\.calendar, model.calendar)
            .tint(Color.accentPrimary)
            .accessibilityIdentifier("coachAssign.date")
        }
    }

    // MARK: Step 3: athletes

    @ViewBuilder
    private var athletesStep: some View {
        Text(verbatim: model.dateText)
            .font(.bodyMDScaled)
            .foregroundStyle(Color.textSecondary)
        if model.rosterLoad == .failed || model.dayLoad == .failed {
            VStack(alignment: .leading, spacing: 12) {
                note(model.rosterLoad == .failed ? CoachAssignCopy.rosterFailed : CoachAssignCopy.dayFailed,
                     id: "coachAssign.loadFailed")
                Button(CoachAssignCopy.tryAgain) { Task { await model.retryAthletes() } }
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityIdentifier("coachAssign.retry")
            }
        } else if model.rosterLoad != .loaded || model.dayLoad != .loaded {
            VStack(spacing: 8) {
                ProgressView()
                Text(CoachAssignCopy.checking)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
            }
            .frame(maxWidth: .infinity, minHeight: 120)
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("coachAssign.loading")
        } else if model.athletes.isEmpty {
            note(CoachAssignCopy.noAthletes, id: "coachAssign.noAthletes")
        } else {
            if model.showsNoOneEligible {
                banner(CoachAssignCopy.noOneEligible(date: model.dateText), systemImage: "person.crop.circle.badge.xmark",
                       id: "coachAssign.noOneEligible")
            } else {
                selectionControls
            }
            if model.showsTooMany {
                banner(CoachAssignCopy.tooMany, systemImage: "exclamationmark.circle", id: "coachAssign.tooMany")
            }
            VStack(spacing: 8) {
                ForEach(model.athletes) { athlete in
                    athleteRow(athlete)
                }
            }
            Text(CoachAssignCopy.estimateNote)
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    private var selectionControls: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                chip(model.allEligibleSelected ? CoachAssignCopy.clearAll : CoachAssignCopy.selectAll,
                     isOn: model.scope == .all, id: "coachAssign.selectAll") { model.toggleAll() }
                if model.showsClubChips {
                    ForEach(model.clubs) { club in
                        chip(club.name, isOn: model.isClubSelected(club.id), id: "coachAssign.club") {
                            model.selectClub(club.id)
                        }
                    }
                }
            }
        }
    }

    private func chip(_ title: String, isOn: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: title)
                .font(.bodyMDScaled.weight(.semibold))
                .foregroundStyle(isOn ? Color.onAccent : Color.textPrimary)
                .padding(.horizontal, 14)
                .frame(minHeight: 44)
                .background(isOn ? Color.accentPrimary : Color.surfaceElevated, in: Capsule(style: .continuous))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func athleteRow(_ athlete: CoachAssignAthlete) -> some View {
        let eligibility = model.eligibility[athlete.id] ?? .blocked(.other)
        let isSelected = model.selected.contains(athlete.id)
        let card = HStack(alignment: .top, spacing: 12) {
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: athlete.name)
                        .font(.bodyLGScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .naturalTextDirection(athlete.name)
                    // Ineligible rows show the reason as text at full contrast, not dimmed (§B.7).
                    Text(verbatim: eligibility.label)
                        .font(.bodyMDScaled)
                        .foregroundStyle(eligibility.isEligible ? Color.textSecondary : Color.textBody)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if eligibility.isEligible {
                    checkmark(isSelected)
                }
            }
            .padding(12)
            .frame(minHeight: 44)
            .background(Color.surfaceCard, in: RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous)
                    .stroke(isSelected ? Color.accentPrimary : Color.border, lineWidth: isSelected ? 2 : 1)
            )
            .contentShape(Rectangle())
        // An ineligible row is plain text at full contrast, not a dimmed disabled button (§B.7).
        return Group {
            if eligibility.isEligible {
                Button { model.toggle(athlete.id) } label: { card }
                    .buttonStyle(.plain)
                    .accessibilityAddTraits(isSelected ? .isSelected : [])
            } else {
                card
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier("coachAssign.athlete")
    }

    // MARK: Step 4: review

    private var reviewStep: some View {
        let review = model.review
        return VStack(alignment: .leading, spacing: 12) {
            ContentCard {
                VStack(alignment: .leading, spacing: 8) {
                    Text(verbatim: model.reviewTitle)
                        .font(.bodyLGScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        .fixedSize(horizontal: false, vertical: true)
                    if let workout = model.workout {
                        Text(verbatim: workout.summary)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    if let line = review.replacesLine {
                        Text(verbatim: line)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textPrimary)
                            .fixedSize(horizontal: false, vertical: true)
                            .accessibilityIdentifier("coachAssign.replaces")
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .accessibilityElement(children: .combine)
            .accessibilityIdentifier("coachAssign.review")

            if let pace = review.pace {
                ContentCard {
                    VStack(alignment: .leading, spacing: 6) {
                        Label {
                            Text(verbatim: CoachAssignCopy.paceWarning(pace))
                                .fixedSize(horizontal: false, vertical: true)
                        } icon: {
                            Image(systemName: "exclamationmark.triangle")
                                .foregroundStyle(Color.accentEnergyText)
                        }
                        .font(.bodyMDScaled.weight(.semibold))
                        .foregroundStyle(Color.textPrimary)
                        Text(CoachAssignCopy.paceHint)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textSecondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .accessibilityElement(children: .combine)
                .accessibilityIdentifier("coachAssign.paceWarning")
            }

            if let line = review.blockedLine {
                Text(verbatim: line)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachAssign.blocked")
            }

            if case .failed(let error) = model.submit {
                VStack(alignment: .leading, spacing: 10) {
                    Label(error.message, systemImage: "exclamationmark.circle")
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .fixedSize(horizontal: false, vertical: true)
                    Button(CoachAssignCopy.tryAgain) { model.dismissFailure() }
                        .buttonStyle(.bordered)
                        .tint(Color.accentPrimary)
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("coachAssign.failureRetry")
                }
                .accessibilityIdentifier("coachAssign.failure")
            }
        }
    }

    // MARK: B10 result

    private func result(_ outcome: CoachAssignOutcome) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Label {
                    Text(verbatim: outcome.title)
                        .fixedSize(horizontal: false, vertical: true)
                } icon: {
                    Image(systemName: "checkmark.circle.fill").foregroundStyle(Color.accentSuccessText)
                }
                .font(.headingMDScaled)
                .foregroundStyle(Color.textPrimary)
                .accessibilityIdentifier("coachAssign.resultTitle")
                if !outcome.skipped.isEmpty {
                    Text(CoachAssignCopy.skippedHeader)
                        .font(.labelSMScaled.weight(.semibold))
                        .foregroundStyle(Color.textSecondary)
                        .accessibilityAddTraits(.isHeader)
                    VStack(spacing: 8) {
                        ForEach(outcome.skipped) { skip in
                            ContentCard {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text(verbatim: skip.name)
                                        .font(.bodyLGScaled.weight(.semibold))
                                        .foregroundStyle(Color.textPrimary)
                                        .naturalTextDirection(skip.name)
                                    Text(verbatim: skip.reason.sentence)
                                        .font(.bodyMDScaled)
                                        .foregroundStyle(Color.textSecondary)
                                        .fixedSize(horizontal: false, vertical: true)
                                }
                                .frame(maxWidth: .infinity, alignment: .leading)
                            }
                            .accessibilityElement(children: .combine)
                            .accessibilityIdentifier("coachAssign.skipped")
                        }
                    }
                }
                Button(CoachAssignCopy.done) { dismiss() }
                    .buttonStyle(NeonButtonStyle())
                    .accessibilityIdentifier("coachAssign.resultDone")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding()
        }
        .accessibilityIdentifier("coachAssign.result")
    }

    // MARK: Shared

    private func note(_ text: String, id: String) -> some View {
        Text(verbatim: text)
            .font(.bodyMDScaled)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .accessibilityIdentifier(id)
    }

    private func banner(_ text: String, systemImage: String, id: String) -> some View {
        Label {
            Text(verbatim: text).fixedSize(horizontal: false, vertical: true)
        } icon: {
            Image(systemName: systemImage)
        }
        .font(.bodyMDScaled)
        .foregroundStyle(Color.textPrimary)
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.sm, style: .continuous))
        .accessibilityElement(children: .combine)
        .accessibilityIdentifier(id)
    }

    private func startMonitor() {
        guard watchesNetwork, pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in model.isOnline = path.status == .satisfied }
        }
        monitor.start(queue: DispatchQueue(label: "coach.assign.path"))
        pathMonitor = monitor
    }

    private func stopMonitor() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }
}
