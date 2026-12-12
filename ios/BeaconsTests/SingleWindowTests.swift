import XCTest
@testable import Beacons

final class SingleWindowTests: XCTestCase {
    /// The app is one window everywhere but Beacons Dev on the Mac, and code depends on it (one
    /// BLEManager screen, SystemBars). Info.plist carries the switch as the string "NO"
    /// (APP_MULTIPLE_WINDOWS, project.yml), so this asks UIKit what it made of it. Only an iPad can
    /// fail this: an iPhone answers false whatever the plist says.
    @MainActor
    func testTheAppHasOneWindow() {
        XCTAssertFalse(UIApplication.shared.supportsMultipleScenes)
    }
}
