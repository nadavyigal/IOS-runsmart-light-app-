import SwiftUI

/// C8.12: the coach writes one message for every athlete, or for one club.
struct CoachBroadcastScreen: View {
    @StateObject private var model: CoachBroadcastsModel
    @Environment(\.dismiss) private var dismiss
    @State private var draft = ""
    @State private var confirmsSend = false

    init(groupID: UUID?, model: CoachBroadcastsModel? = nil) {
        _model = StateObject(wrappedValue: model ?? CoachBroadcastsModel(groupID: groupID))
    }

    var body: some View {
        NavigationStack {
            ScrollView(showsIndicators: false) {
                VStack(alignment: .leading, spacing: 14) {
                    switch model.state {
                    case .loading:
                        ProgressView()
                            .frame(maxWidth: .infinity, minHeight: 80)
                    case .unavailable:
                        EmptyView()
                    case .failed:
                        Text(CoachBroadcastCopy.couldNotLoad)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textPrimary)
                        Button("Retry") { Task { await model.load() } }
                            .buttonStyle(NeonButtonStyle())
                    case .loaded:
                        composer
                        sentList
                    }
                    if let error = model.errorMessage {
                        Text(error)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.accentHeartText)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 18)
                .padding(.vertical, 14)
            }
            .background(Color.surfaceBase)
            .navigationTitle(CoachBroadcastCopy.composerTitle)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Close") { dismiss() }
                }
            }
        }
        .task { await model.load() }
        .alert(CoachBroadcastCopy.sendConfirm(count: model.audience.recipients), isPresented: $confirmsSend) {
            Button(CoachBroadcastCopy.sendButton) { Task { await send() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            if model.audience.needsLatest > 0 {
                Text(CoachBroadcastCopy.needsLatest(count: model.audience.needsLatest))
            }
        }
    }

    private var composer: some View {
        ContentCard {
            VStack(alignment: .leading, spacing: 12) {
                Text(CoachBroadcastCopy.sendConfirm(count: model.audience.recipients))
                    .font(.headingMDScaled)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                if model.audience.needsLatest > 0 {
                    Text(CoachBroadcastCopy.needsLatest(count: model.audience.needsLatest))
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .accessibilityIdentifier("coach-broadcast-needs-latest")
                }
                TextField("Message", text: $draft, axis: .vertical)
                    .lineLimit(4...8)
                    .font(.bodyLGScaled)
                    .padding(12)
                    .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: RunSmartRadius.md, style: .continuous))
                    .accessibilityIdentifier("coach-broadcast-text")
                if !CoachBroadcastCopy.pushPreview(draft).isEmpty {
                    Text(verbatim: CoachBroadcastCopy.pushPreview(draft))
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                        .accessibilityLabel("Athletes see \(CoachBroadcastCopy.pushPreview(draft))")
                        .accessibilityIdentifier("coach-broadcast-preview")
                }
                Button(CoachBroadcastCopy.sendButton) { confirmsSend = true }
                    .buttonStyle(NeonButtonStyle())
                    .disabled(model.isSending || !CoachBroadcastCopy.canSend(draft) || model.audience.recipients == 0)
                    .accessibilityIdentifier("coach-broadcast-send")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private var sentList: some View {
        VStack(alignment: .leading, spacing: 10) {
            if model.sent.isEmpty {
                Text(CoachBroadcastCopy.emptyCoach)
                    .font(.bodyMDScaled)
                    .foregroundStyle(Color.textSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(model.sent) { message in
                ContentCard {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(verbatim: message.text)
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Text(CoachBroadcastCopy.readBy(read: message.readCount, of: message.recipientCount))
                            .font(.bodyMDScaled)
                            .foregroundStyle(Color.textSecondary)
                            .accessibilityIdentifier("coach-broadcast-read-by")
                        if model.canDelete(message) {
                            Button(CoachBroadcastCopy.deleteButton, role: .destructive) {
                                Task { await model.delete(message.id) }
                            }
                            .font(.bodyMDScaled.weight(.semibold))
                            .frame(minHeight: 44, alignment: .leading)
                            .accessibilityIdentifier("coach-broadcast-delete")
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
    }

    private func send() async {
        if await model.send(draft) != nil { draft = "" }
    }
}

/// Today and My coach. Reads the shell's model, and does nothing when M9 is not applied.
struct AthleteBroadcastToday: View {
    @Environment(\.athleteBroadcasts) private var model
    var coachName: String
    var showsEmpty = false

    var body: some View {
        AthleteBroadcastList(model: model, coachName: coachName, showsEmpty: showsEmpty)
            .task { await model.load() }
    }
}

/// Read-only messages. No reply. Shared by Today and My coach.
struct AthleteBroadcastList: View {
    @ObservedObject var model: AthleteBroadcastsModel
    var coachName: String
    var showsEmpty: Bool

    var body: some View {
        if model.state == .unavailable || (model.state == .loaded && model.messages.isEmpty && !showsEmpty) {
            EmptyView()
        } else if model.state == .idle {
            EmptyView()
        } else {
            VStack(alignment: .leading, spacing: 8) {
                Text(verbatim: CoachBroadcastCopy.messagesTitle(coach: coachName))
                    .font(.headline)
                    .foregroundStyle(Color.textPrimary)
                    .accessibilityAddTraits(.isHeader)
                    .accessibilityIdentifier("athlete-broadcast-title")
                if model.state == .failed {
                    Text(CoachBroadcastCopy.couldNotLoad)
                        .font(.bodyMDScaled)
                        .foregroundStyle(Color.textSecondary)
                } else if model.messages.isEmpty {
                    Text(verbatim: CoachBroadcastCopy.emptyAthlete(coach: coachName))
                        .font(.body)
                        .foregroundStyle(Color.textSecondary)
                }
                ForEach(model.messages) { message in
                    VStack(alignment: .leading, spacing: 4) {
                        Text(verbatim: message.text)
                            .font(.body)
                            .foregroundStyle(Color.textPrimary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .environment(\.layoutDirection,
                                         BidiText.paragraphDirection(message.text) == .rightToLeft ? .rightToLeft : .leftToRight)
                        Text(CoachBroadcastCopy.noReply)
                            .font(.caption)
                            .foregroundStyle(Color.textSecondary)
                    }
                    .padding(12)
                    .frame(minHeight: 44)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(Color.surfaceElevated, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(message.text). \(CoachBroadcastCopy.noReply)")
                    .accessibilityIdentifier("athlete-broadcast-message")
                    .task { await model.markRead(message) }
                }
            }
        }
    }
}
