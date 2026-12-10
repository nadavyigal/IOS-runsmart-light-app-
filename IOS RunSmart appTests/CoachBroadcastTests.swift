import Supabase
import XCTest
@testable import IOS_RunSmart_app

/// C8.12: confirm copy, the 80-character push, the 15-minute delete, and a missing M9 RPC.
@MainActor
final class CoachBroadcastTests: XCTestCase {
    func testConfirmCopyUsesTheAppNameAndCounts() {
        XCTAssertEqual(CoachBroadcastCopy.sendConfirm(count: 1), "Send to 1 athlete?")
        XCTAssertEqual(CoachBroadcastCopy.sendConfirm(count: 8), "Send to 8 athletes?")
        XCTAssertEqual(
            CoachBroadcastCopy.needsLatest(count: 2),
            BidiText.fill("{x} need the latest {App}", ["x": "2", "App": RunSmartBrand.appName])
        )
        XCTAssertFalse(CoachBroadcastCopy.needsLatest(count: 2).contains("RunSmart") && RunSmartBrand.appName != "RunSmart")
        XCTAssertTrue(CoachBroadcastCopy.needsLatest(count: 3).contains(RunSmartBrand.appName))
        XCTAssertEqual(CoachBroadcastCopy.readBy(read: 3, of: 8), "Read by 3 of 8")
        XCTAssertEqual(CoachBroadcastCopy.messagesTitle(coach: "Dana"), BidiText.fill("Messages from {Coach}", ["Coach": "Dana"]))
    }

    func testPushPreviewKeepsTheFirst80Characters() {
        let short = "Meet at the park at 07:00"
        XCTAssertEqual(CoachBroadcastCopy.pushPreview(short), short)
        XCTAssertEqual(CoachBroadcastCopy.pushBody(short, coach: "Dana"), BidiText.isolate(short))

        let long = String(repeating: "a", count: 90)
        let preview = CoachBroadcastCopy.pushPreview(long)
        XCTAssertLessThanOrEqual(BidiText.serverLength(preview), 80)
        XCTAssertTrue(preview.hasSuffix("…"))
        XCTAssertEqual(CoachBroadcastCopy.pushBody(long, coach: "Dana"), BidiText.isolate(preview))
        XCTAssertEqual(
            CoachBroadcastCopy.pushBody("   ", coach: "Dana"),
            BidiText.fill("New message from {Coach}", ["Coach": "Dana"])
        )
    }

    func testDeleteIsOnlyTheFirst15Minutes() {
        let created = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(CoachBroadcastCopy.canDelete(createdAt: created, now: created.addingTimeInterval(15 * 60)))
        XCTAssertFalse(CoachBroadcastCopy.canDelete(createdAt: created, now: created.addingTimeInterval(15 * 60 + 1)))
        XCTAssertFalse(CoachBroadcastCopy.canSend("   "))
        XCTAssertFalse(CoachBroadcastCopy.canSend(String(repeating: "a", count: 2001)))
        XCTAssertTrue(CoachBroadcastCopy.canSend("Meet at the park"))
    }

    func testMissingBroadcastRpcCountsAsUnavailable() {
        XCTAssertTrue(CoachBroadcastAvailability.isMissing(PostgrestError(
            code: "PGRST202",
            message: "Could not find the function public.send_coach_broadcast"
        )))
        XCTAssertFalse(CoachBroadcastAvailability.isMissing(PostgrestError(
            code: "P0001",
            message: "invalid_text"
        )))
    }

    func testSendRefusesAnEmptyAudience() async {
        let repo = ScriptedBroadcasts()
        repo.audience = CoachBroadcastAudience(recipients: 0, needsLatest: 2)
        let model = CoachBroadcastsModel(groupID: nil, repository: repo)
        await model.load()
        let sent = await model.send("Meet at the park")
        XCTAssertNil(sent)
        XCTAssertEqual(repo.sends, 0)
    }
}

private final class ScriptedBroadcasts: CoachBroadcastServing, @unchecked Sendable {
    var audience = CoachBroadcastAudience(recipients: 2, needsLatest: 1)
    var sends = 0
    func audience(groupID: UUID?) async throws -> CoachBroadcastAudience { audience }
    func send(groupID: UUID?, text: String) async throws -> UUID {
        sends += 1
        return UUID()
    }
    func list(groupID: UUID?) async throws -> [CoachBroadcastSent] { [] }
    func delete(id: UUID) async throws {}
    func athleteList() async throws -> [AthleteBroadcast] { [] }
    func markRead(id: UUID) async throws -> Bool { false }
}
