import XCTest
import CoreLocation
@testable import IOS_RunSmart_app

/// The Share Run screen shares no location until the runner turns the route map on.
@MainActor
final class RunShareOptionsTests: XCTestCase {
    private let startedAt = Date(timeIntervalSince1970: 1_792_713_600)

    /// A straight 2 km run with a GPS point every 100 m.
    private func makeRun() -> RecordedRun {
        let points = (0...20).map { index in
            RunRoutePoint(latitude: 32 + Double(index) * 100 / 110_850, longitude: 34.78,
                          timestamp: startedAt.addingTimeInterval(Double(index) * 35),
                          horizontalAccuracy: 5, altitude: nil)
        }
        return RecordedRun(
            id: UUID(), providerActivityID: nil, source: .runSmart,
            startedAt: startedAt, endedAt: startedAt.addingTimeInterval(700),
            distanceMeters: 2_000, movingTimeSeconds: 700, averagePaceSecondsPerKm: 350,
            averageHeartRateBPM: nil, routePoints: points, syncedAt: nil, title: "Morning run"
        )
    }

    private func meters(_ first: RunRoutePoint, _ second: RunRoutePoint) -> Double {
        CLLocation(latitude: first.latitude, longitude: first.longitude)
            .distance(from: CLLocation(latitude: second.latitude, longitude: second.longitude))
    }

    func testNewShareHasNoMapInAnyFormat() {
        let run = makeRun()
        for format in RunShareAssetFormat.allCases {
            let options = RunShareOptions(format: format)
            let shared = options.snapshot(run: run, insight: "")
            XCTAssertFalse(options.includeMap, format.rawValue)
            XCTAssertTrue(shared.routePoints.isEmpty, format.rawValue)
            XCTAssertTrue(shared.shareCaption.contains("No location data is included."), format.rawValue)
        }
    }

    func testTurningTheMapOnSharesTheRouteWithBothEndsTrimmed() throws {
        let run = makeRun()
        var options = RunShareOptions()
        options.includeMap = true
        let shared = options.snapshot(run: run, insight: "")
        let start = try XCTUnwrap(run.routePoints.first)
        let finish = try XCTUnwrap(run.routePoints.last)
        XCTAssertGreaterThanOrEqual(shared.routePoints.count, 2)
        for shown in shared.routePoints {
            XCTAssertGreaterThanOrEqual(meters(start, shown), RouteSharePrivacy.trimMeters)
            XCTAssertGreaterThanOrEqual(meters(finish, shown), RouteSharePrivacy.trimMeters)
        }
        XCTAssertTrue(shared.shareCaption.contains(RouteSharePrivacy.privacyNote))
    }

    func testFlippingTheMapSwitchDiscardsTheReadyExport() {
        let run = makeRun()
        var options = RunShareOptions()
        options.includeMap = true
        let ready = RunSharePreparedAsset(
            key: options.renderKey(run: run, insight: ""),
            snapshot: options.snapshot(run: run, insight: ""),
            fileURL: URL(fileURLWithPath: "/tmp/CoachRunner-test-export.png")
        )
        options.includeMap = false
        XCTAssertNil(ready.activityItem(matching: options.renderKey(run: run, insight: "")))
    }
}
