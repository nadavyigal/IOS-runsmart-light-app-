import Network
import SwiftUI

// C8.10: B8 templates list (UX spec §B.7, §B.8 B8 row). Opened from the Coach tab's ⋯ menu,
// behind `coachV2Enabled`. Search, tap to edit, swipe to delete or assign (C8.11, B9).

struct CoachTemplatesView: View {
    @State var model: CoachTemplatesModel
    /// Tests and screenshots set this; the app reads the network path.
    var watchesNetwork = true
    @Environment(\.dismiss) private var dismiss
    @State private var editing: CoachWorkoutTemplate?
    @State private var confirmsDelete: CoachWorkoutTemplate?
    /// C8.11: the template whose "Assign" opened B9.
    @State private var assigning: CoachWorkoutTemplate?
    @State private var pathMonitor: NWPathMonitor?

    var body: some View {
        NavigationStack {
            content
                .background(Color.surfaceBase.ignoresSafeArea())
                .navigationTitle(CoachTemplateCopy.title)
                .navigationBarTitleDisplayMode(.inline)
                .searchable(text: $model.query, placement: .navigationBarDrawer(displayMode: .always),
                            prompt: Text(CoachTemplateCopy.search))
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Done") { dismiss() }
                            .accessibilityIdentifier("coachTemplates.done")
                    }
                }
        }
        .task { await model.load() }
        .onAppear(perform: startMonitor)
        .onDisappear(perform: stopMonitor)
        .sheet(item: $editing) { template in
            CoachWorkoutEditorView(
                model: CoachWorkoutEditorModel(template: template, calendar: .current, service: model.service),
                onFinish: { _ in }
            )
            .onDisappear {
                // The editor's model is gone by now; reload to show the saved fields.
                Task { await model.load() }
            }
        }
        .sheet(item: $assigning) { template in
            CoachAssignView(model: CoachAssignModel(template: template))
        }
        .confirmationDialog(
            confirmsDelete.map { CoachTemplateCopy.deleteTitle($0.name) } ?? "",
            isPresented: Binding(get: { confirmsDelete != nil }, set: { if !$0 { confirmsDelete = nil } }),
            titleVisibility: .visible,
            presenting: confirmsDelete
        ) { template in
            Button(CoachTemplateCopy.delete, role: .destructive) {
                Task { await model.delete(template) }
            }
            Button(CoachTemplateCopy.cancel, role: .cancel) {}
        }
    }

    @ViewBuilder
    private var content: some View {
        switch model.phase {
        case .loading:
            skeleton
        case .failed:
            failure
        case .loaded:
            if model.showsEmpty {
                empty
            } else {
                list
            }
        }
    }

    private var list: some View {
        List {
            if model.isReadOnly {
                banner(CoachTemplateCopy.offline, systemImage: "wifi.slash", id: "coachTemplates.offline")
            }
            if let message = model.message {
                banner(message, systemImage: "exclamationmark.circle", id: "coachTemplates.message")
            }
            if model.showsNoResults {
                Text(verbatim: CoachTemplateCopy.noResults(model.trimmedQuery))
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .listRowBackground(Color.clear)
                    .accessibilityIdentifier("coachTemplates.noResults")
            }
            ForEach(model.filtered) { template in
                row(template)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
    }

    private func row(_ template: CoachWorkoutTemplate) -> some View {
        // Offline the row is plain text (read-only) at full contrast, not a dimmed button.
        Group {
            if model.isReadOnly {
                rowLabel(template)
            } else {
                Button { editing = template } label: { rowLabel(template) }
                    .buttonStyle(.plain)
            }
        }
        .listRowBackground(Color.surfaceCard)
        .swipeActions(edge: .trailing, allowsFullSwipe: false) {
            if !model.isReadOnly {
                Button(CoachTemplateCopy.delete, role: .destructive) { confirmsDelete = template }
                    .accessibilityIdentifier("coachTemplates.delete")
                if CoachTemplateFeatures.assignEnabled {
                    Button(CoachTemplateCopy.assign) { assigning = template }
                        .tint(Color.accentPrimary)
                        .accessibilityIdentifier("coachTemplates.assign")
                }
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityHint(model.isReadOnly ? "" : "Opens the template")
        .accessibilityActions {
            if !model.isReadOnly {
                if CoachTemplateFeatures.assignEnabled {
                    Button(CoachTemplateCopy.assign) { assigning = template }
                }
                Button(CoachTemplateCopy.delete) { confirmsDelete = template }
            }
        }
        .accessibilityIdentifier("coachTemplates.row")
    }

    private func rowLabel(_ template: CoachWorkoutTemplate) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            // Free text: natural paragraph direction (§3.9).
            Text(verbatim: template.name)
                .font(.bodyLGScaled.weight(.semibold))
                .foregroundStyle(Color.textPrimary)
                .fixedSize(horizontal: false, vertical: true)
                .frame(maxWidth: .infinity, alignment: .leading)
                .naturalTextDirection(template.name)
            Text(verbatim: template.summary)
                .font(.bodyMDScaled)
                .foregroundStyle(Color.textSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var empty: some View {
        ScrollView {
            VStack(spacing: 10) {
                if model.isReadOnly {
                    banner(CoachTemplateCopy.offline, systemImage: "wifi.slash", id: "coachTemplates.offline")
                }
                Image(systemName: "square.on.square")
                    .font(.system(size: 36, weight: .regular))
                    .foregroundStyle(Color.textSecondary)
                    .accessibilityHidden(true)
                    .padding(.top, 48)
                Text(CoachTemplateCopy.emptyTitle)
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                Text(CoachTemplateCopy.emptyBody)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 24)
        }
        .accessibilityIdentifier("coachTemplates.empty")
    }

    private var skeleton: some View {
        List {
            ForEach(0..<4, id: \.self) { _ in
                VStack(alignment: .leading, spacing: 4) {
                    Text(verbatim: "Template name here").font(.bodyLGScaled.weight(.semibold))
                    Text(verbatim: "6 × 800 m · about 52 min").font(.bodyMDScaled)
                }
                .frame(minHeight: 44, alignment: .leading)
                .redacted(reason: .placeholder)
                .listRowBackground(Color.surfaceCard)
            }
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .accessibilityLabel("Loading templates")
        .accessibilityIdentifier("coachTemplates.loading")
    }

    private var failure: some View {
        VStack(spacing: 14) {
            Text(CoachTemplateCopy.loadFailed)
                .font(.bodyLGScaled)
                .foregroundStyle(Color.textPrimary)
                .multilineTextAlignment(.center)
            Button(CoachTemplateCopy.tryAgain) { Task { await model.load() } }
                .buttonStyle(NeonButtonStyle())
                .accessibilityIdentifier("coachTemplates.retry")
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .accessibilityIdentifier("coachTemplates.error")
    }

    private func banner(_ text: String, systemImage: String, id: String) -> some View {
        Label(text, systemImage: systemImage)
            .font(.bodyMDScaled)
            .foregroundStyle(Color.textSecondary)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
            .listRowBackground(Color.surfaceElevated)
            .accessibilityIdentifier(id)
    }

    private func startMonitor() {
        guard watchesNetwork, pathMonitor == nil else { return }
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            Task { @MainActor in
                let online = path.status == .satisfied
                let cameBack = online && !model.isOnline
                model.isOnline = online
                if cameBack { await model.load() }
            }
        }
        monitor.start(queue: DispatchQueue(label: "coach.templates.path"))
        pathMonitor = monitor
    }

    private func stopMonitor() {
        pathMonitor?.cancel()
        pathMonitor = nil
    }
}

#if DEBUG
#Preview("Templates") {
    CoachTemplatesView(
        model: CoachTemplatesModel(
            service: MockCoachTemplateService(templates: [
                CoachWorkoutTemplate(id: UUID(), name: "Easy 5 km", type: "easy", distance: 5, duration: 30),
            ]),
            cache: CoachTemplateCache(defaults: UserDefaults(suiteName: "preview.templates")!),
            coachID: { UUID() }),
        watchesNetwork: false
    )
}
#endif
