import SwiftUI

// C8.3: B3 step builder and B4 step editor (UX spec §B.5, §C.4 accessibility).

/// B3 inside the workout editor: the step list, Add step, the estimate and what the athlete sees.
struct CoachWorkoutStepsSection: View {
    let model: CoachWorkoutEditorModel
    @State private var editing: EditingStep?

    private struct EditingStep: Identifiable {
        let path: CoachStepPath
        var id: CoachStepPath { path }
    }

    private var steps: CoachWorkoutSteps { model.draft.steps ?? CoachWorkoutSteps(items: []) }

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                HStack {
                    Text(CoachStepsCopy.steps).font(.bodyLGScaled.weight(.semibold))
                    Spacer()
                    if model.draft.kind != .intervals {
                        Button(CoachStepsCopy.removeSteps) { model.removeSteps() }
                            .font(.bodyMDScaled)
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("coachSteps.remove")
                    }
                }
                ForEach(Array(steps.items.enumerated()), id: \.element.id) { index, item in
                    itemView(item, index: index)
                }
                if model.undoSteps != nil {
                    HStack {
                        Text(CoachStepsCopy.stepDeleted).font(.bodyMDScaled).foregroundStyle(Color.textSecondary)
                        Spacer()
                        Button(CoachStepsCopy.undo) { model.undoDelete() }
                            .frame(minHeight: 44)
                            .accessibilityIdentifier("coachSteps.undo")
                    }
                }
                addMenu
                if let error = model.errors[.steps] {
                    Text(error)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.accentHeartText)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coachSteps.error")
                }
                preview
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .sheet(item: $editing) { target in
            if let step = steps.step(at: target.path) {
                CoachStepEditorSheet(step: step, inRepeat: target.path.inner != nil) { result in
                    switch result {
                    case .save(let updated): model.updateSteps { $0.replace(at: target.path, with: updated) }
                    case .delete: model.deleteStep(at: target.path)
                    }
                }
            }
        }
    }

    // MARK: Rows

    @ViewBuilder
    private func itemView(_ item: CoachStepItem, index: Int) -> some View {
        switch item {
        case .step(let step):
            stepRow(step, path: CoachStepPath(item: index, inner: nil), spoken: CoachWorkoutSteps.spoken(item))
        case .repeated(let block):
            repeatBlock(block, index: index)
        }
    }

    private func stepRow(_ step: CoachStep, path: CoachStepPath, spoken: String) -> some View {
        Button {
            editing = EditingStep(path: path)
        } label: {
            HStack {
                Text(verbatim: step.rowLabel)
                    .font(.bodyLGScaled)
                    .foregroundStyle(Color.textPrimary)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                Image(systemName: "chevron.forward")
                    .font(.labelSMScaled)
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .contextMenu { rowMenu(path) }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(Text(verbatim: spoken))
        .accessibilityHint("Edit step")
        .accessibilityAddTraits(.isButton)
        .accessibilityAction { editing = EditingStep(path: path) }
        .accessibilityActions { accessibilityMoves(path) }
        .accessibilityIdentifier("coachSteps.step.\(path.item).\(path.inner.map(String.init) ?? "-")")
    }

    private func repeatBlock(_ block: CoachRepeat, index: Int) -> some View {
        let path = CoachStepPath(item: index, inner: nil)
        return VStack(alignment: .leading, spacing: 8) {
                Stepper(value: Binding(get: { block.count }, set: { count in
                    model.updateSteps { $0.setRepeatCount(item: index, count: count) }
                }), in: CoachRepeat.countRange) {
                    Text("Repeat \(block.count)×").font(.bodyLGScaled.weight(.semibold))
                }
                .frame(minHeight: 44)
                .accessibilityLabel("Repeat")
                .accessibilityValue("\(block.count) times")
                .accessibilityIdentifier("coachSteps.repeatCount.\(index)")
                ForEach(Array(block.steps.enumerated()), id: \.element.id) { inner, step in
                    stepRow(step, path: CoachStepPath(item: index, inner: inner), spoken: step.spoken.capitalizedFirst)
                }
                Menu {
                    ForEach(CoachStepKind.allCases.filter { $0 == .run || $0 == .recover }) { kind in
                        Button(kind.label) { model.updateSteps { $0.addToRepeat(item: index, kind: kind) } }
                    }
                } label: {
                    Label("Add to repeat", systemImage: "plus")
                        .font(.bodyMDScaled)
                        .frame(minHeight: 44)
                }
                .accessibilityIdentifier("coachSteps.addToRepeat.\(index)")
        }
        .padding(.leading, 14)
        // The repeat bracket sits on the leading edge (§C.4), as tall as the block.
        .overlay(alignment: .leading) {
            RoundedRectangle(cornerRadius: 2)
                .fill(Color.accentPrimary)
                .frame(width: 4)
                .accessibilityHidden(true)
        }
        .contextMenu { rowMenu(path) }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text(verbatim: CoachWorkoutSteps.spoken(.repeated(block))))
        .accessibilityActions { accessibilityMoves(path) }
        .accessibilityIdentifier("coachSteps.repeat.\(index)")
    }

    @ViewBuilder
    private func rowMenu(_ path: CoachStepPath) -> some View {
        if steps.canMove(path, by: -1) {
            Button(CoachStepsCopy.moveUp, systemImage: "arrow.up") { model.updateSteps { $0.move(path, by: -1) } }
        }
        if steps.canMove(path, by: 1) {
            Button(CoachStepsCopy.moveDown, systemImage: "arrow.down") { model.updateSteps { $0.move(path, by: 1) } }
        }
        Button("Delete", systemImage: "trash", role: .destructive) { model.deleteStep(at: path) }
    }

    @ViewBuilder
    private func accessibilityMoves(_ path: CoachStepPath) -> some View {
        if steps.canMove(path, by: -1) {
            Button(CoachStepsCopy.moveUp) { model.updateSteps { $0.move(path, by: -1) } }
        }
        if steps.canMove(path, by: 1) {
            Button(CoachStepsCopy.moveDown) { model.updateSteps { $0.move(path, by: 1) } }
        }
        Button("Delete") { model.deleteStep(at: path) }
    }

    private var addMenu: some View {
        Menu {
            ForEach(CoachStepKind.allCases) { kind in
                Button(kind.label) { model.updateSteps { $0.items.append(.step(CoachWorkoutSteps.newStep(kind))) } }
            }
            Button("Repeat") { model.updateSteps { $0.items.append(.repeated(CoachWorkoutSteps.newRepeat())) } }
            Divider()
            ForEach(CoachWorkoutSteps.Starter.allCases) { starter in
                Button(starter.label) { model.addSteps(starter) }
            }
        } label: {
            Label(CoachStepsCopy.addStep, systemImage: "plus.circle.fill")
                .font(.bodyLGScaled)
                .frame(minHeight: 44)
        }
        .accessibilityIdentifier("coachSteps.add")
    }

    // MARK: Preview (AC2)

    private var preview: some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: steps.previewLine(athlete: model.athleteName, easyPace: model.easyPace))
                .font(.bodyMDScaled.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityIdentifier("coachSteps.preview")
            if let warning = steps.warning(easyPace: model.easyPace) {
                Text(warning)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachSteps.warning")
            }
            if !model.isOwnPlan, !steps.items.isEmpty {
                Text(verbatim: CoachStepsCopy.athleteSees(model.athleteName))
                    .font(.labelSMScaled)
                    .foregroundStyle(Color.textSecondary)
                Text(verbatim: model.draft.summary)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityIdentifier("coachSteps.athleteSees")
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 10, style: .continuous))
    }
}

/// "Add steps" on Tempo and Long, or an unreadable structure with "Rebuild as steps".
struct CoachWorkoutStepsEntry: View {
    let model: CoachWorkoutEditorModel

    var body: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 10) {
                if model.showsUnreadableSteps {
                    Text(CoachStepsCopy.steps).font(.bodyLGScaled.weight(.semibold))
                    Text(verbatim: unreadableText)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coachSteps.legacy")
                    Button(CoachStepsCopy.rebuildAsSteps) { model.addSteps() }
                        .frame(minHeight: 44)
                        .accessibilityIdentifier("coachSteps.rebuild")
                } else {
                    Button {
                        model.addSteps()
                    } label: {
                        Label(CoachStepsCopy.addSteps, systemImage: "list.bullet.indent")
                            .font(.bodyLGScaled)
                            .frame(minHeight: 44)
                    }
                    .accessibilityIdentifier("coachSteps.addSteps")
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// The row's own text summary (the first paragraph of its notes).
    private var unreadableText: String {
        let head = (model.editing?.notes ?? "").components(separatedBy: "\n\n").first ?? ""
        return head.isEmpty ? model.draft.kind.title : head
    }
}

// MARK: - B4 step editor

enum CoachStepEditorResult {
    case save(CoachStep)
    case delete
}

struct CoachStepEditorSheet: View {
    @State private var step: CoachStep
    @State private var usesDistance: Bool
    @State private var metersText: String
    @State private var minutesText: String
    @State private var secondsText: String
    @State private var usesPace: Bool
    let inRepeat: Bool
    let onFinish: (CoachStepEditorResult) -> Void
    @Environment(\.dismiss) private var dismiss

    init(step: CoachStep, inRepeat: Bool, onFinish: @escaping (CoachStepEditorResult) -> Void) {
        _step = State(initialValue: step)
        self.inRepeat = inRepeat
        self.onFinish = onFinish
        switch step.amount {
        case .distance(let meters):
            _usesDistance = State(initialValue: true)
            _metersText = State(initialValue: String(meters))
            _minutesText = State(initialValue: "5")
            _secondsText = State(initialValue: "0")
        case .time(let seconds):
            _usesDistance = State(initialValue: false)
            _metersText = State(initialValue: "400")
            _minutesText = State(initialValue: String(seconds / 60))
            _secondsText = State(initialValue: String(seconds % 60))
        }
        _usesPace = State(initialValue: step.pace != nil)
    }

    private var amount: CoachStepAmount? {
        if usesDistance {
            return Int(metersText.trimmingCharacters(in: .whitespaces)).map { .distance(meters: $0) }
        }
        let minutes = Int(minutesText.trimmingCharacters(in: .whitespaces)) ?? 0
        let seconds = Int(secondsText.trimmingCharacters(in: .whitespaces)) ?? 0
        return .time(seconds: minutes * 60 + seconds)
    }

    private var edited: CoachStep? {
        guard let amount else { return nil }
        var result = step
        result.amount = amount
        if result.kind == .recover {
            result.recoverKind = result.recoverKind ?? .jog
            result.paceFrom = nil
            result.paceTo = nil
            result.effort = nil
        } else {
            result.recoverKind = nil
            if usesPace {
                result.paceFrom = result.paceFrom ?? 300
                result.paceTo = result.paceTo ?? 315
                result.effort = nil
            } else {
                result.paceFrom = nil
                result.paceTo = nil
            }
        }
        return result
    }

    private var error: String? {
        guard let edited else {
            return usesDistance ? CoachStepsCopy.stepDistanceRange : CoachStepsCopy.stepTimeRange
        }
        return edited.error
    }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    Picker("Step", selection: $step.kind) {
                        ForEach(inRepeat ? [.run, .recover] : CoachStepKind.allCases) { kind in
                            Text(kind.label).tag(kind)
                        }
                    }
                    .accessibilityIdentifier("coachStep.kind")
                    if step.kind == .recover {
                        Picker("Recover", selection: Binding(get: { step.recoverKind ?? .jog }, set: { step.recoverKind = $0 })) {
                            ForEach(CoachRecoverKind.allCases) { Text($0.label).tag($0) }
                        }
                        .pickerStyle(.segmented)
                        .accessibilityIdentifier("coachStep.recoverKind")
                    }
                }
                Section {
                    Picker("Target", selection: $usesDistance) {
                        Text("Distance").tag(true)
                        Text("Time").tag(false)
                    }
                    .pickerStyle(.segmented)
                    .accessibilityIdentifier("coachStep.target")
                    if usesDistance {
                        HStack {
                            TextField("Distance", text: $metersText)
                                .keyboardType(.numberPad)
                                .accessibilityLabel("Distance in meters")
                                .accessibilityIdentifier("coachStep.meters")
                            Text("m").foregroundStyle(Color.textSecondary)
                        }
                    } else {
                        HStack {
                            TextField("Minutes", text: $minutesText)
                                .keyboardType(.numberPad)
                                .accessibilityLabel("Minutes")
                                .accessibilityIdentifier("coachStep.minutes")
                            Text("min").foregroundStyle(Color.textSecondary)
                            TextField("Seconds", text: $secondsText)
                                .keyboardType(.numberPad)
                                .accessibilityLabel("Seconds")
                                .accessibilityIdentifier("coachStep.seconds")
                            Text("s").foregroundStyle(Color.textSecondary)
                        }
                    }
                } footer: {
                    if let error { Text(error).foregroundStyle(Color.accentHeartText) }
                }
                if step.kind != .recover {
                    Section {
                        Toggle("Pace", isOn: $usesPace)
                            .accessibilityIdentifier("coachStep.paceToggle")
                        if usesPace {
                            paceWheel("From", value: Binding(get: { step.paceFrom ?? 300 }, set: { step.paceFrom = $0 }))
                            paceWheel("To", value: Binding(get: { step.paceTo ?? 315 }, set: { step.paceTo = $0 }))
                        } else {
                            Picker("Effort", selection: Binding(get: { step.effort }, set: { step.effort = $0 })) {
                                Text("None").tag(CoachStepEffort?.none)
                                ForEach(CoachStepEffort.allCases) { Text($0.label).tag(CoachStepEffort?.some($0)) }
                            }
                            .pickerStyle(.segmented)
                            .accessibilityIdentifier("coachStep.effort")
                        }
                    }
                }
                Section {
                    Button("Delete step", role: .destructive) {
                        onFinish(.delete)
                        dismiss()
                    }
                    .accessibilityIdentifier("coachStep.delete")
                }
            }
            .navigationTitle(Text(step.kind.label))
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        if let edited { onFinish(.save(edited)) }
                        dismiss()
                    }
                    .disabled(error != nil)
                    .accessibilityIdentifier("coachStep.done")
                }
            }
        }
    }

    private func paceWheel(_ title: String, value: Binding<Int>) -> some View {
        Picker(title, selection: value) {
            ForEach(CoachWorkoutFormat.paceOptions, id: \.self) { seconds in
                Text("\(CoachWorkoutFormat.pace(seconds)) /km")
                    .monospacedDigit()
                    .environment(\.layoutDirection, .leftToRight)
                    .tag(seconds)
            }
        }
        .accessibilityValue(CoachWorkoutFormat.spokenPace(value.wrappedValue))
        .accessibilityIdentifier("coachStep.pace\(title)")
    }
}

private extension String {
    var capitalizedFirst: String { prefix(1).uppercased() + dropFirst() }
}
