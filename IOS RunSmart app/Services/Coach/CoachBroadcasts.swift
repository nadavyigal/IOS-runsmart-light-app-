import Combine
import Foundation
import Supabase
import SwiftUI

/// C8.12 club messages. M9 is applied separately. Until the RPCs exist, the composer
/// and the athlete lists stay hidden and the Story 1.7 / clubs screens keep working.
enum CoachBroadcastAvailability {
    static func isMissing(_ error: Error) -> Bool {
        if let postgrest = error as? PostgrestError {
            if postgrest.code == "PGRST202" { return true }
            let message = postgrest.message.lowercased()
            return message.contains("could not find the function")
                && (message.contains("coach_broadcast") || message.contains("send_coach_broadcast")
                    || message.contains("my_coach_broadcasts"))
        }
        return false
    }
}

enum CoachBroadcastCopy {
    static let limit = 2000
    static let pushLimit = 80
    static let deleteWindow: TimeInterval = 15 * 60

    static let composerTitle = "Message"
    static let sendButton = "Send"
    static let emptyCoach = "Send one message to all your athletes."
    static let messageAll = "Message all athletes"
    static let messageClub = "Message this club"
    static let noReply = "No reply"
    static let deleteButton = "Delete message"
    static let couldNotSend = "Couldn't send that message. Try again."
    static let couldNotLoad = "Couldn't load messages. Try again."

    static func sendConfirm(count: Int) -> String {
        count == 1 ? "Send to 1 athlete?" : "Send to \(count) athletes?"
    }

    /// "{x} need the latest {App}". The app name comes from `RunSmartBrand.appName`.
    static func needsLatest(count: Int) -> String {
        BidiText.fill("{x} need the latest {App}", ["x": "\(count)", "App": RunSmartBrand.appName])
    }

    static func readBy(read: Int, of total: Int) -> String {
        "Read by \(read) of \(total)"
    }

    static func messagesTitle(coach: String) -> String {
        BidiText.fill("Messages from {Coach}", ["Coach": coach])
    }

    static func emptyAthlete(coach: String) -> String {
        BidiText.fill("No messages from {Coach} yet.", ["Coach": coach])
    }

    /// The first 80 characters, cut on a grapheme. Empty when there is nothing to send.
    static func pushPreview(_ text: String) -> String {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return "" }
        return BidiText.truncate(trimmed, limit: pushLimit)
    }

    /// What the push says. An empty body falls back to "New message from {Coach}".
    static func pushBody(_ text: String, coach: String) -> String {
        let preview = pushPreview(text)
        if preview.isEmpty {
            return BidiText.fill("New message from {Coach}", ["Coach": coach])
        }
        return BidiText.isolate(preview)
    }

    static func canDelete(createdAt: Date, now: Date = Date()) -> Bool {
        now.timeIntervalSince(createdAt) <= deleteWindow
    }

    static func canSend(_ text: String) -> Bool {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return !trimmed.isEmpty && BidiText.fits(text, limit: limit)
    }
}

struct CoachBroadcastAudience: Equatable, Sendable {
    var recipients: Int
    var needsLatest: Int
}

struct CoachBroadcastSent: Identifiable, Equatable, Sendable {
    var id: UUID
    var groupID: UUID?
    var text: String
    var createdAt: Date
    var readCount: Int
    var recipientCount: Int
}

struct AthleteBroadcast: Identifiable, Equatable, Sendable {
    var id: UUID
    var coachID: UUID
    var text: String
    var createdAt: Date
    var readAt: Date?
}

nonisolated protocol CoachBroadcastServing: Sendable {
    func audience(groupID: UUID?) async throws -> CoachBroadcastAudience
    func send(groupID: UUID?, text: String) async throws -> UUID
    func list(groupID: UUID?) async throws -> [CoachBroadcastSent]
    func delete(id: UUID) async throws
    func athleteList() async throws -> [AthleteBroadcast]
    func markRead(id: UUID) async throws -> Bool
}

nonisolated struct SupabaseCoachBroadcastRepository: CoachBroadcastServing {
    func audience(groupID: UUID?) async throws -> CoachBroadcastAudience {
        let rows: [AudienceRow] = try await SupabaseManager.client
            .rpc("coach_broadcast_audience", params: GroupParams(groupID: groupID))
            .execute()
            .value
        return rows.first.map { CoachBroadcastAudience(recipients: $0.recipients, needsLatest: $0.needsLatest) }
            ?? CoachBroadcastAudience(recipients: 0, needsLatest: 0)
    }

    func send(groupID: UUID?, text: String) async throws -> UUID {
        try await SupabaseManager.client
            .rpc("send_coach_broadcast", params: SendParams(groupID: groupID, text: text))
            .execute()
            .value
    }

    func list(groupID: UUID?) async throws -> [CoachBroadcastSent] {
        let rows: [SentRow] = try await SupabaseManager.client
            .rpc("coach_list_broadcasts", params: GroupParams(groupID: groupID))
            .execute()
            .value
        return try rows.map { row in
            CoachBroadcastSent(
                id: row.id, groupID: row.groupID, text: row.text,
                createdAt: try AthleteFeedbackTimestamp.date(row.createdAt),
                readCount: row.readCount, recipientCount: row.recipientCount
            )
        }
    }

    func delete(id: UUID) async throws {
        try await SupabaseManager.client
            .rpc("delete_coach_broadcast", params: ["p_id": id])
            .execute()
    }

    func athleteList() async throws -> [AthleteBroadcast] {
        let rows: [AthleteRow] = try await SupabaseManager.client
            .rpc("my_coach_broadcasts")
            .execute()
            .value
        return try rows.map { row in
            AthleteBroadcast(
                id: row.id, coachID: row.coachID, text: row.text,
                createdAt: try AthleteFeedbackTimestamp.date(row.createdAt),
                readAt: try row.readAt.map(AthleteFeedbackTimestamp.date)
            )
        }
    }

    func markRead(id: UUID) async throws -> Bool {
        try await SupabaseManager.client
            .rpc("mark_coach_broadcast_read", params: ["p_id": id])
            .execute()
            .value
    }
}

/// The coach's composer for one club, or for every athlete when `groupID` is nil.
@MainActor
final class CoachBroadcastsModel: ObservableObject {
    enum LoadState: Equatable {
        case loading
        case loaded
        case unavailable
        case failed
    }

    @Published private(set) var state: LoadState = .loading
    @Published private(set) var audience = CoachBroadcastAudience(recipients: 0, needsLatest: 0)
    @Published private(set) var sent: [CoachBroadcastSent] = []
    @Published private(set) var isSending = false
    @Published var errorMessage: String?
    let groupID: UUID?

    private let repository: any CoachBroadcastServing
    private let now: () -> Date

    init(groupID: UUID? = nil, repository: any CoachBroadcastServing = SupabaseCoachBroadcastRepository(), now: @escaping () -> Date = { Date() }) {
        self.groupID = groupID
        self.repository = repository
        self.now = now
    }

    func loadPreview(audience: CoachBroadcastAudience, sent: [CoachBroadcastSent]) {
        self.audience = audience
        self.sent = sent
        state = .loaded
    }

    func load() async {
        do {
            async let audienceCall = repository.audience(groupID: groupID)
            async let listCall = repository.list(groupID: groupID)
            let (nextAudience, nextSent) = try await (audienceCall, listCall)
            audience = nextAudience
            sent = nextSent
            state = .loaded
        } catch is CancellationError {
            return
        } catch {
            if CoachBroadcastAvailability.isMissing(error) {
                state = .unavailable
            } else if state != .loaded {
                state = .failed
            }
        }
    }

    func canDelete(_ message: CoachBroadcastSent) -> Bool {
        CoachBroadcastCopy.canDelete(createdAt: message.createdAt, now: now())
    }

    /// Nil means the message was sent. The caller keeps the sheet open on a failure.
    func send(_ text: String) async -> UUID? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !isSending, CoachBroadcastCopy.canSend(trimmed), audience.recipients > 0 else { return nil }
        isSending = true
        errorMessage = nil
        defer { isSending = false }
        do {
            let id = try await repository.send(groupID: groupID, text: trimmed)
            CoachV2Analytics.track(.broadcastSent(recipients: audience.recipients))
            await load()
            return id
        } catch {
            errorMessage = CoachBroadcastCopy.couldNotSend
            return nil
        }
    }

    func delete(_ id: UUID) async {
        guard let message = sent.first(where: { $0.id == id }), canDelete(message) else { return }
        do {
            try await repository.delete(id: id)
            sent.removeAll { $0.id == id }
        } catch {
            errorMessage = CoachBroadcastCopy.couldNotSend
        }
    }
}

/// Messages the signed-in athlete can read. A missing M9 RPC hides the section.
@MainActor
final class AthleteBroadcastsModel: ObservableObject {
    enum LoadState: Equatable {
        case idle
        case loaded
        case unavailable
        case failed
    }

    @Published private(set) var state: LoadState = .idle
    @Published private(set) var messages: [AthleteBroadcast] = []

    private let repository: any CoachBroadcastServing

    init(repository: any CoachBroadcastServing = SupabaseCoachBroadcastRepository()) {
        self.repository = repository
    }

    func loadPreview(_ messages: [AthleteBroadcast]) {
        self.messages = messages
        state = .loaded
    }

    func load() async {
        do {
            messages = try await repository.athleteList()
            state = .loaded
        } catch is CancellationError {
            return
        } catch {
            if CoachBroadcastAvailability.isMissing(error) {
                messages = []
                state = .unavailable
            } else if state != .loaded {
                state = .failed
            }
        }
    }

    func markRead(_ message: AthleteBroadcast) async {
        guard message.readAt == nil else { return }
        do {
            guard try await repository.markRead(id: message.id) else { return }
            guard let index = messages.firstIndex(where: { $0.id == message.id }) else { return }
            messages[index].readAt = Date()
        } catch {
            return
        }
    }
}

private struct AthleteBroadcastsKey: EnvironmentKey {
    static let defaultValue = AthleteBroadcastsModel(repository: EmptyCoachBroadcastRepository())
}

extension EnvironmentValues {
    var athleteBroadcasts: AthleteBroadcastsModel {
        get { self[AthleteBroadcastsKey.self] }
        set { self[AthleteBroadcastsKey.self] = newValue }
    }
}

/// Used when a screen is rendered without the app shell. It never calls the network.
private struct EmptyCoachBroadcastRepository: CoachBroadcastServing {
    func audience(groupID: UUID?) async throws -> CoachBroadcastAudience {
        CoachBroadcastAudience(recipients: 0, needsLatest: 0)
    }
    func send(groupID: UUID?, text: String) async throws -> UUID { UUID() }
    func list(groupID: UUID?) async throws -> [CoachBroadcastSent] { [] }
    func delete(id: UUID) async throws {}
    func athleteList() async throws -> [AthleteBroadcast] { [] }
    func markRead(id: UUID) async throws -> Bool { false }
}

private struct GroupParams: Encodable {
    let groupID: UUID?
    enum CodingKeys: String, CodingKey { case groupID = "p_group_id" }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        if let groupID {
            try container.encode(groupID, forKey: .groupID)
        } else {
            try container.encodeNil(forKey: .groupID)
        }
    }
}

private struct SendParams: Encodable {
    let groupID: UUID?
    let text: String
    enum CodingKeys: String, CodingKey {
        case groupID = "p_group_id"
        case text = "p_text"
    }
    func encode(to encoder: Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(text, forKey: .text)
        if let groupID {
            try container.encode(groupID, forKey: .groupID)
        } else {
            try container.encodeNil(forKey: .groupID)
        }
    }
}

private struct AudienceRow: Decodable {
    let recipients: Int
    let needsLatest: Int
    enum CodingKeys: String, CodingKey {
        case recipients
        case needsLatest = "needs_latest"
    }
}

private struct SentRow: Decodable {
    let id: UUID
    let groupID: UUID?
    let text: String
    let createdAt: String
    let readCount: Int
    let recipientCount: Int
    enum CodingKeys: String, CodingKey {
        case id, text
        case groupID = "group_id"
        case createdAt = "created_at"
        case readCount = "read_count"
        case recipientCount = "recipient_count"
    }
}

private struct AthleteRow: Decodable {
    let id: UUID
    let coachID: UUID
    let text: String
    let createdAt: String
    let readAt: String?
    enum CodingKeys: String, CodingKey {
        case id, text
        case coachID = "coach_id"
        case createdAt = "created_at"
        case readAt = "read_at"
    }
}
