import XCTest
@testable import Beacons

final class SingleWindowTests: XCTestCase {
    /// The app is one window everywhere but Beacons Dev on the Mac, and code depends on it (one
    /// BLEManager screen, SystemBars). Info.plist carries the switch as the string "NO"
    /// (APP_MULTIPLE_WINDOWS, project.yml), so this reads the built value, then asks UIKit what it
    /// made of it. An iPhone, which CI uses, can fail only the first: there UIKit answers false
    /// whatever the plist says.
    @MainActor
    func testTheAppHasOneWindow() throws {
        let scenes = try XCTUnwrap(Bundle.main.object(forInfoDictionaryKey: "UIApplicationSceneManifest") as? [String: Any])
        XCTAssertEqual(scenes["UIApplicationSupportsMultipleScenes"] as? String, "NO")
        XCTAssertFalse(UIApplication.shared.supportsMultipleScenes)
    }
}
