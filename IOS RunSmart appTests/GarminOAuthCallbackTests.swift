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
}
