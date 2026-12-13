import XCTest
@testable import Beacons

/// An activity started by an older build has no `battery` in its stored state. It must still
/// decode, or the app could neither adopt nor end it (DetectionState's decoder).
final class LiveActivityBatteryTests: XCTestCase {
    typealias State = DetectionActivityAttributes.DetectionState

    func testStateWithoutBatteryStillDecodes() throws {
        var json = try XCTUnwrap(JSONSerialization.jsonObject(with: JSONEncoder().encode(state(18))) as? [String: Any])
        XCTAssertNotNil(json.removeValue(forKey: "battery"))
        let old = try JSONDecoder().decode(State.self, from: JSONSerialization.data(withJSONObject: json))
        XCTAssertNil(old.battery)
        XCTAssertEqual(old.alpr, 2)
    }

    func testBatteryRoundTrips() throws {
        let back = try JSONDecoder().decode(State.self, from: JSONEncoder().encode(state(18)))
        XCTAssertEqual(back.battery, 18)
    }

    private func state(_ battery: Int?) -> State {
        State(alpr: 2, drones: 0, bodyCams: 0, trackers: 0, glasses: 0, cameras: 0, lastKind: "ALPR",
              lastSeen: Date(timeIntervalSince1970: 1_000), connected: true, redact: false,
              enabled: nil, battery: battery)
    }
}
