import XCTest
@testable import IOS_RunSmart_app

final class GarminOAuthCallbackTests: XCTestCase {
    private func authorizationURL(redirect: String?) -> URL {
        var components = URLComponents(string: "https://connect.garmin.com/oauth2Confirm")!
        var items = [
            URLQueryItem(name: "client_id", value: "client"),
            URLQueryItem(name: "state", value: "v2.n.iv.ct.tag"),
        ]
        if let redirect { items.append(URLQueryItem(name: "redirect_uri", value: redirect)) }
        components.queryItems = items
        return components.url!
    }

    func testUsesTheRegisteredHTTPSRedirectOnIOS174AndLater() {
        let callback = GarminOAuthCallback.resolve(
            authorizationURL: authorizationURL(redirect: "https://www.runsmart-ai.com/garmin/callback"),
            supportsHTTPSCallback: true
        )
        XCTAssertEqual(callback, .https(host: "www.runsmart-ai.com", path: "/garmin/callback"))
    }

    func testFallsBackToTheAppSchemeBeforeIOS174() {
        let callback = GarminOAuthCallback.resolve(
            authorizationURL: authorizationURL(redirect: "https://www.runsmart-ai.com/garmin/callback"),
            supportsHTTPSCallback: false
        )
        XCTAssertEqual(callback, .customScheme("runsmart"))
    }

    func testFallsBackToTheAppSchemeWhenTheGatewayStillReturnsACustomSchemeRedirect() {
        let callback = GarminOAuthCallback.resolve(
            authorizationURL: authorizationURL(redirect: "runsmart://garmin/callback"),
            supportsHTTPSCallback: true
        )
        XCTAssertEqual(callback, .customScheme("runsmart"))
    }

    func testFallsBackToTheAppSchemeWithoutARedirect() {
        let callback = GarminOAuthCallback.resolve(
            authorizationURL: authorizationURL(redirect: nil),
            supportsHTTPSCallback: true
        )
        XCTAssertEqual(callback, .customScheme("runsmart"))
    }

    func testHTTPSCallbackMatchesOnlyTheExactHostAndPath() {
        let callback = GarminOAuthCallback.https(host: "www.runsmart-ai.com", path: "/garmin/callback")
        XCTAssertTrue(callback.matches(URL(string: "https://www.runsmart-ai.com/garmin/callback?code=a&state=b")!))
        XCTAssertFalse(callback.matches(URL(string: "https://evil.example/garmin/callback?code=a")!))
        XCTAssertFalse(callback.matches(URL(string: "https://www.runsmart-ai.com/other?code=a")!))
        XCTAssertFalse(callback.matches(URL(string: "runsmart://garmin/callback?code=a&state=b")!))
    }

    func testAppReturnMatchesTheRelayURLsOnly() {
        let callback = GarminOAuthCallback.customScheme("runsmart")
        XCTAssertTrue(callback.matches(URL(string: "runsmart://garmin/callback?code=a&state=b")!))
        XCTAssertTrue(callback.matches(URL(string: "runsmart://garmin/connected?error=access_denied&state=b")!))
        XCTAssertFalse(callback.matches(URL(string: "runsmart://auth/callback?code=a")!))
        XCTAssertFalse(callback.matches(URL(string: "otherapp://garmin/callback?code=a")!))
    }

    func testTheGatewayRedirectStaysTheAllowlistedAppReturnURL() {
        XCTAssertEqual(GarminOAuthCallback.appReturnURI, "runsmart://garmin/callback")
    }

    // MARK: - Session runner (HTTPS start, then scheme fallback)

    private struct StartFailed: Error {}
    private struct Canceled: Error {}

    private final class FakeSessions {
        var started: [GarminOAuthCallback] = []
        var completions: [GarminCallbackSessionRunner.Completion] = []
        var startResults: [Bool]
        /// Fires the session's completion before `start()` returns, like a session that fails at once.
        var failSynchronously = false

        init(startResults: [Bool]) { self.startResults = startResults }

        func start(_ callback: GarminOAuthCallback, _ completion: @escaping GarminCallbackSessionRunner.Completion) -> Bool {
            started.append(callback)
            completions.append(completion)
            let result = startResults.removeFirst()
            if !result && failSynchronously { completion(nil, StartFailed()) }
            return result
        }
    }

    private func makeRunner(_ outcomes: @escaping (GarminCallbackSessionRunner.Outcome) -> Void) -> GarminCallbackSessionRunner {
        GarminCallbackSessionRunner(isCancellation: { $0 is Canceled }, finish: outcomes)
    }

    private let httpsCallback = GarminOAuthCallback.https(host: "www.runsmart-ai.com", path: "/garmin/callback")

    func testHTTPSStartFailureFallsBackAndTheSchemeRelaySucceeds() {
        let sessions = FakeSessions(startResults: [false, true])
        var outcomes: [GarminCallbackSessionRunner.Outcome] = []
        let runner = makeRunner { outcomes.append($0) }

        runner.run(primary: httpsCallback, start: sessions.start)

        XCTAssertEqual(sessions.started, [httpsCallback, .customScheme("runsmart")])
        XCTAssertTrue(outcomes.isEmpty)

        let relay = URL(string: "runsmart://garmin/callback?code=abc&state=xyz")!
        sessions.completions[1](relay, nil)

        XCTAssertEqual(outcomes.count, 1)
        guard case .callback(let url) = outcomes.first else { return XCTFail("expected the relay callback, got \(outcomes)") }
        XCTAssertEqual(url, relay)
    }

    func testAStaleCompletionFromTheFailedHTTPSSessionDoesNotEndTheFlow() {
        let sessions = FakeSessions(startResults: [false, true])
        sessions.failSynchronously = true
        var outcomes: [GarminCallbackSessionRunner.Outcome] = []
        let runner = makeRunner { outcomes.append($0) }

        runner.run(primary: httpsCallback, start: sessions.start)
        // The failed HTTPS session reports again later; it must be ignored.
        sessions.completions[0](nil, StartFailed())
        XCTAssertTrue(outcomes.isEmpty)

        sessions.completions[1](URL(string: "runsmart://garmin/callback?code=abc&state=xyz")!, nil)
        XCTAssertEqual(outcomes.count, 1)
        guard case .callback = outcomes.first else { return XCTFail("expected the relay callback, got \(outcomes)") }
    }

    func testTheHTTPSSessionFinishesOnlyOnItsOwnURL() {
        let sessions = FakeSessions(startResults: [true])
        var outcomes: [GarminCallbackSessionRunner.Outcome] = []
        let runner = makeRunner { outcomes.append($0) }

        runner.run(primary: httpsCallback, start: sessions.start)
        sessions.completions[0](URL(string: "https://www.runsmart-ai.com/garmin/callback?code=a&state=b")!, nil)
        sessions.completions[0](URL(string: "https://www.runsmart-ai.com/garmin/callback?code=c&state=d")!, nil)

        XCTAssertEqual(sessions.started, [httpsCallback])
        XCTAssertEqual(outcomes.count, 1, "only one outcome is delivered")
        guard case .callback = outcomes.first else { return XCTFail("expected the HTTPS callback, got \(outcomes)") }
    }

    func testTheSchemeSessionRejectsAnUnexpectedURL() {
        let sessions = FakeSessions(startResults: [true])
        var outcomes: [GarminCallbackSessionRunner.Outcome] = []
        let runner = makeRunner { outcomes.append($0) }

        runner.run(primary: .customScheme("runsmart"), start: sessions.start)
        sessions.completions[0](URL(string: "https://www.runsmart-ai.com/garmin/callback?code=a")!, nil)

        guard case .unexpectedCallback = outcomes.first else { return XCTFail("expected rejection, got \(outcomes)") }
    }

    func testCancelAndStartFailureAreReported() {
        let canceledSessions = FakeSessions(startResults: [true])
        var canceled: [GarminCallbackSessionRunner.Outcome] = []
        makeRunner { canceled.append($0) }.run(primary: httpsCallback, start: canceledSessions.start)
        canceledSessions.completions[0](nil, Canceled())
        guard case .canceled = canceled.first else { return XCTFail("expected cancel, got \(canceled)") }

        let deadSessions = FakeSessions(startResults: [false, false])
        var dead: [GarminCallbackSessionRunner.Outcome] = []
        makeRunner { dead.append($0) }.run(primary: httpsCallback, start: deadSessions.start)
        XCTAssertEqual(deadSessions.started.count, 2)
        guard case .couldNotStart = dead.first else { return XCTFail("expected couldNotStart, got \(dead)") }
    }
}
