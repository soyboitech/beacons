import XCTest
import CarPlay
import CoreLocation
@testable import Beacons

/// The CarPlay screens' rules (CarPlayCopy) and the Nearby map's query (ALPRStore.nearestIndices).
/// The screens and limits are what Apple was told when it granted the driving task entitlement, so a
/// change here is a change to that promise (CarPlaySceneDelegate).
final class CarPlayTests: XCTestCase {
    private func detection(_ type: DeviceType, history: Bool = false, mac: String = "aa:bb:cc:dd:ee:01",
                           confidence: Int = 75) throws -> Detection {
        var json: [String: Any] = ["t": type.rawValue, "s": 0, "meth": 1, "c": confidence,
                                   "mac": mac, "rssi": -60, "n": 1]
        if history { json["hist"] = true }
        return try Detection.decodeWireJSON(JSONSerialization.data(withJSONObject: json))
    }

    // MARK: - Nearby

    /// FAILS IF the query answers from the latitude slice it scans instead of the circle inside it:
    /// at the first 2 km ring the slice already holds two nodes, 50 km and 9 km east, while the
    /// nearest is 3 km north, just outside the slice.
    func testNearestIsExactBeyondTheScannedSlice() {
        let here = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let km = 1 / 111.32
        let coords = [
            CLLocationCoordinate2D(latitude: 1.9 * km, longitude: 50 * km),   // in the slice, ~50 km
            CLLocationCoordinate2D(latitude: 3 * km, longitude: 0),           // 3 km, outside it
            CLLocationCoordinate2D(latitude: 0, longitude: 9 * km),           // 9 km
        ]
        let order = ALPRStore.makeLatitudeOrder(for: coords)
        let found = ALPRStore.nearestIndices(2, to: here, coordinates: coords, confirmed: [true, true, true],
                                             latitudeOrder: order, includeUnverified: false)
        XCTAssertEqual(found, [1, 2])
    }

    /// FAILS IF a rural road stops at the first 2 km ring, or the search runs past its limit.
    func testNearestGrowsToFarCamerasButStopsAtTheLimit() {
        let here = CLLocationCoordinate2D(latitude: 45, longitude: -100)
        let coords = [
            CLLocationCoordinate2D(latitude: 45.5, longitude: -100),   // ~56 km
            CLLocationCoordinate2D(latitude: 47, longitude: -100),     // ~223 km, past 200 km
        ]
        let order = ALPRStore.makeLatitudeOrder(for: coords)
        let found = ALPRStore.nearestIndices(12, to: here, coordinates: coords, confirmed: [true, true],
                                             latitudeOrder: order, includeUnverified: false)
        XCTAssertEqual(found, [0])
    }

    /// FAILS IF the car map shows a node the phone's map hides, or ties come back in a shifting order.
    func testNearestHidesUnverifiedAndBreaksTiesByIndex() {
        // The tied pair sits north and south, so the latitude order alone would list index 1 first.
        let here = CLLocationCoordinate2D(latitude: 0, longitude: 0)
        let coords = [CLLocationCoordinate2D(latitude: 0.001, longitude: 0),
                      CLLocationCoordinate2D(latitude: -0.001, longitude: 0),
                      CLLocationCoordinate2D(latitude: 0.0001, longitude: 0)]
        let order = ALPRStore.makeLatitudeOrder(for: coords)
        let confirmed = [true, true, false]
        XCTAssertEqual(ALPRStore.nearestIndices(3, to: here, coordinates: coords, confirmed: confirmed,
                                                latitudeOrder: order, includeUnverified: false), [0, 1])
        XCTAssertEqual(ALPRStore.nearestIndices(3, to: here, coordinates: coords, confirmed: confirmed,
                                                latitudeOrder: order, includeUnverified: true), [2, 0, 1])
        XCTAssertEqual(ALPRStore.nearestIndices(3, to: here, coordinates: [], confirmed: [],
                                                latitudeOrder: [], includeUnverified: true), [])
    }

    /// FAILS IF Sound Off in the car can leave a Vibrate user on Silent: on a phone that was on
    /// Vibrate before the record existed, or after Desert's app-set Silent was replaced by Buzzer.
    func testSoundOffGivesBackTheLastQuietPick() {
        let ble = BLEManager(defaults: isolatedDefaults())
        XCTAssertEqual(ble.lastQuietAlertMode, .silent)
        ble.setAlertMode(.vibrate, origin: .app)    // already on Vibrate, nothing recorded
        ble.setAlertMode(.buzzer, origin: .user)
        XCTAssertEqual(ble.lastQuietAlertMode, .vibrate)
        ble.setAlertMode(.silent, origin: .app)     // Desert mutes
        ble.setAlertMode(.buzzer, origin: .user)
        XCTAssertEqual(ble.lastQuietAlertMode, .vibrate)
        ble.setAlertMode(.silent, origin: .user)
        XCTAssertEqual(ble.lastQuietAlertMode, .silent)
        // No record yet, and Desert's own mute in between: Buzzer replaces Desert's Silent, but
        // the user's quiet mode is the Vibrate Desert is holding.
        let desert = BLEManager(defaults: isolatedDefaults())
        desert.setAlertMode(.vibrate, origin: .app)
        desert.setDesertMode(true)
        XCTAssertEqual(desert.alertMode, .silent)
        desert.setAlertMode(.buzzer, origin: .user)
        XCTAssertEqual(desert.lastQuietAlertMode, .vibrate)
    }

    func testNearbyTitleNamesWhyTheMapIsEmpty() {
        func title(enabled: Bool = true, loading: Bool = false, noData: Bool = false,
                   notPublished: Bool = false, hasCenter: Bool = true, found: Int = 3) -> String {
            CarPlayCopy.nearbyTitle(enabled: enabled, loading: loading, noData: noData,
                                    notPublished: notPublished, hasCenter: hasCenter, found: found)
        }
        XCTAssertEqual(title(), "Mapped cameras")
        XCTAssertEqual(title(enabled: false), "mapped cameras are off")
        XCTAssertEqual(title(loading: true, noData: true), "loading camera data")
        // The car's own words: the phone's hint sends the driver to a screen they cannot use.
        XCTAssertEqual(title(noData: true, notPublished: true), "camera data not published yet")
        XCTAssertEqual(title(noData: true), "camera data not loaded")
        XCTAssertEqual(title(hasCenter: false), "waiting for location")
        // No fix will come, and sample pins must not pass for real ones.
        XCTAssertEqual(CarPlayCopy.nearbyTitle(enabled: true, loading: false, noData: false, notPublished: false,
                                               hasCenter: false, found: 0, locationOff: true), "Location is off")
        XCTAssertEqual(CarPlayCopy.nearbyTitle(enabled: true, loading: false, noData: false, notPublished: false,
                                               hasCenter: true, found: 3, heard: true, sample: true), "sample data")
        XCTAssertEqual(title(found: 0), "no mapped cameras within 200 km")
        XCTAssertEqual(CarPlayCopy.nearbyTitle(enabled: true, loading: false, noData: false, notPublished: false,
                                               hasCenter: true, found: 3, heard: true), "Heard and mapped")
    }

    /// FAILS IF the car's map pins a type other than the ALPR camera with the switch off (its
    /// default), pins a row Recent leaves out, or parts from the phone map's Recent scope: past 15
    /// minutes, a stamp ahead of the clock, or a sample row the phone still draws.
    func testHeardDevicesOnTheMap() throws {
        let now = Date()
        func on(_ type: DeviceType, ago: TimeInterval? = 60, history: Bool = false, all: Bool = false,
                demo: Bool = false) throws -> Bool {
            CarPlayCopy.onMap(try detection(type, history: history), lastSeen: ago.map { now - $0 }, basis: .exact,
                              now: now, isDemoMode: demo, allTypes: all, refiled: false)
        }
        XCTAssertTrue(try on(.flockCamera))
        XCTAssertFalse(try on(.axonBodyCam))
        XCTAssertFalse(try on(.drone))
        XCTAssertTrue(try on(.axonBodyCam, all: true))
        XCTAssertTrue(try on(.drone, all: true))
        XCTAssertFalse(try on(.tracker, all: true))
        XCTAssertFalse(try on(.nearbyDevice, all: true))
        XCTAssertFalse(try on(.flockCamera, history: true))
        XCTAssertTrue(try on(.flockCamera, ago: 15 * 60))
        XCTAssertFalse(try on(.flockCamera, ago: 15 * 60 + 1))
        XCTAssertFalse(try on(.flockCamera, ago: nil))
        XCTAssertFalse(try on(.flockCamera, ago: -120), "a stamp ahead of the clock")
        XCTAssertTrue(try on(.flockCamera, ago: 3 * 3600, demo: true), "sample data keeps its rows")
        XCTAssertFalse(try on(.axonBodyCam, demo: true), "sample data keeps the switch")
        // The alert's hedge, so the pin never says more than the alert did.
        XCTAssertEqual(CarPlayCopy.heardTitle(try detection(.flockCamera, confidence: 80)), "ALPR camera heard")
        XCTAssertEqual(CarPlayCopy.heardTitle(try detection(.flockCamera, confidence: 79)), "Possible ALPR camera")
        XCTAssertEqual(CarPlayCopy.heardTitle(try detection(.drone, confidence: 95)), "Other device heard")
        XCTAssertEqual(CarPlayCopy.heardAgo(now - 59, now: now), "just now")
        XCTAssertEqual(CarPlayCopy.heardAgo(now - 3 * 60 - 5, now: now), "3m ago")
        XCTAssertEqual(CarPlayCopy.heardAgo(now - 3 * 3600, now: now), "3h ago")
        XCTAssertEqual(CarPlayCopy.heardAgo(nil, now: now), "-")
    }

    /// FAILS IF the card's direction goes back to the phone's long words, which the car cuts.
    func testFacingIsACompassPoint() {
        XCTAssertEqual(CarPlayCopy.facing(cdeg: 0), "faces N")
        XCTAssertEqual(CarPlayCopy.facing(cdeg: 4_500), "faces NE")
        XCTAssertEqual(CarPlayCopy.facing(cdeg: 2_249), "faces N")
        XCTAssertEqual(CarPlayCopy.facing(cdeg: 2_250), "faces NE")
        XCTAssertEqual(CarPlayCopy.facing(cdeg: 33_750), "faces N")
        XCTAssertEqual(CarPlayCopy.facing(cdeg: 27_000), "faces W")
        XCTAssertNil(CarPlayCopy.facing(cdeg: 36_000))
        XCTAssertNil(CarPlayCopy.facing(cdeg: nil))
    }

    /// FAILS IF heard devices stop sharing the 12 pins the way the guide says: heard ALPR cameras
    /// before other types, one pin per spot, at least half the pins for mapped cameras when there
    /// are that many, and an order that hearing a device again does not change.
    func testHeardAndMappedShareTheTwelvePins() throws {
        let t0 = Date(timeIntervalSince1970: 1_800_000_000)
        func pin(_ type: DeviceType, _ n: Int, spot: Int? = nil, first: TimeInterval = 0) throws -> CarPlayCopy.HeardPin {
            (d: try detection(type, mac: String(format: "aa:bb:cc:dd:ee:%02x", n)),
             coord: CLLocationCoordinate2D(latitude: 32.7 + Double(spot ?? n) * 0.001, longitude: -117.1),
             firstSeen: t0 + first)
        }
        let cameras = Array(0..<12)
        func ids(_ r: (heard: [CarPlayCopy.HeardPin], cameras: [Int])) -> [String] { r.heard.map(\.d.id) }

        // Heard first, then the cameras in what is left.
        let alpr = try pin(.flockCamera, 1, first: 10), cam = try pin(.axonBodyCam, 2, first: 20)
        var r = CarPlayCopy.nearbyPins(heard: [cam, alpr], cameras: cameras)
        XCTAssertEqual(ids(r), [alpr.d.id, cam.d.id], "ALPR first, even though heard less recently")
        XCTAssertEqual(r.cameras, Array(0..<10))

        // Mapped cameras keep half; with none, heard devices may take all 12.
        let many = try (10..<24).map { try pin(.drone, $0, first: Double($0)) }
        r = CarPlayCopy.nearbyPins(heard: many, cameras: cameras)
        XCTAssertEqual(r.heard.count, 6)
        XCTAssertEqual(r.cameras.count, 6)
        XCTAssertEqual(CarPlayCopy.nearbyPins(heard: many, cameras: [Int]()).heard.count, 12)
        XCTAssertEqual(CarPlayCopy.nearbyPins(heard: many, cameras: [0, 1]).cameras, [0, 1])

        // One pin per spot, and the ALPR camera keeps it.
        let sameSpot = try pin(.recordingGlasses, 3, spot: 1, first: 30)
        r = CarPlayCopy.nearbyPins(heard: [sameSpot, alpr], cameras: cameras)
        XCTAssertEqual(ids(r), [alpr.d.id])

        // Hearing them again reorders ble.detections, not the pins.
        let a = try pin(.drone, 4, first: 40), b = try pin(.drone, 5, first: 50)
        XCTAssertEqual(ids(CarPlayCopy.nearbyPins(heard: [a, b], cameras: cameras)),
                       ids(CarPlayCopy.nearbyPins(heard: [b, a], cameras: cameras)))
    }

    /// FAILS IF a pin's name goes back to the phone map's long headline (cut to "Ubiquia · mapped
    /// A…" in the CarPlay Simulator 2026-12-14), drops the phone map's hedges, or names "Other".
    func testPinTitlesAreShortAndKeepTheHedges() {
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 1, maker: "Ubicquia"), "Ubicquia camera")
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 1, maker: ""), "ALPR camera")
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 0, maker: "Flock Safety"), "Flock Safety? camera")
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 0, maker: ""), "ALPR camera")
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 2, maker: "Flock Safety"), "ALPR candidate")
        // The dataset's catch-all maker: "Other" in the car means a non-ALPR device.
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 1, maker: "Other"), "ALPR camera")
        XCTAssertEqual(CarPlayCopy.pinTitle(tier: 0, maker: "Other"), "ALPR camera")
    }

    func testDistanceUsesRoadUnits() {
        let us = Locale(identifier: "en_US"), fr = Locale(identifier: "fr_FR")
        XCTAssertEqual(CarPlayCopy.distance(meters: 483, locale: us), "0.3 mi")
        XCTAssertEqual(CarPlayCopy.distance(meters: 60, locale: us), "200 ft")
        XCTAssertTrue(CarPlayCopy.distance(meters: 450, locale: fr).hasSuffix("m"), CarPlayCopy.distance(meters: 450, locale: fr))
    }

    // MARK: - Detector, Recent and the alert

    /// FAILS IF the car's screens or the Dashboard cell name a type other than the ALPR camera
    /// (Apple was told the car does not), or the cell drops the alert's hedge.
    func testOnlyALPRCamerasAreNamed() {
        XCTAssertEqual(CarPlayCopy.name(.flockCamera), "ALPR camera")
        for type in DeviceType.allCases where type != .flockCamera {
            XCTAssertEqual(CarPlayCopy.name(type), "Other device", "\(type)")
        }
        func cell(_ confidence: Int?) -> String {
            var s = DetectionActivityAttributes.DetectionState.empty
            s.lastALPRConfidence = confidence
            return s.lastCarKind
        }
        XCTAssertEqual(cell(80), "ALPR camera")
        XCTAssertEqual(cell(79), "possible ALPR")
        XCTAssertEqual(cell(nil), "other device")
    }

    /// FAILS IF Recent lists a row that never sounds: a tracker, an ambient device or a replay.
    func testRecentLeavesOutRowsThatNeverSound() throws {
        XCTAssertTrue(CarPlayCopy.inRecent(try detection(.flockCamera)))
        XCTAssertTrue(CarPlayCopy.inRecent(try detection(.axonBodyCam)))
        XCTAssertFalse(CarPlayCopy.inRecent(try detection(.tracker)))
        XCTAssertFalse(CarPlayCopy.inRecent(try detection(.nearbyDevice)))
        XCTAssertFalse(CarPlayCopy.inRecent(try detection(.flockCamera, history: true)))
        let replayed = try detection(.flockCamera, history: true)
        XCTAssertEqual(CarPlayCopy.recentRows([replayed], refiled: { _ in true }).map(\.id), [replayed.id])
        XCTAssertTrue(CarPlayCopy.onMap(replayed, lastSeen: Date() - 60, basis: .exact, now: Date(),
                                        isDemoMode: false, allTypes: false, refiled: true))
        XCTAssertFalse(CarPlayCopy.inRecent(try detection(.nearbyDevice, history: true), refiled: true))
    }

    /// FAILS IF the camera the driver was alerted to leaves the car once the board replays a newer
    /// sighting of it, or a camera only ever heard offline gets in.
    func testAReplayDoesNotTakeALiveCameraOffTheCar() throws {
        let ble = BLEManager(defaults: isolatedDefaults())
        func camera(_ mac: String, replayedAt: Int? = nil) throws -> Detection {
            var json: [String: Any] = ["t": DeviceType.flockCamera.rawValue, "s": 0, "meth": 1, "c": 90,
                                       "mac": mac, "rssi": -60, "n": 1]
            if let replayedAt { json["hist"] = true; json["seq"] = replayedAt % 1000; json["at"] = replayedAt; json["boot"] = 3 }
            return try Detection.decodeWireJSON(JSONSerialization.data(withJSONObject: json))
        }
        let at = 1_790_000_000, liveAt = Date(timeIntervalSince1970: TimeInterval(at))
        func live(_ mac: String) throws { ble.testSeedContributionDetection(try camera(mac), firstSeen: liveAt, lastSeen: liveAt) }
        func replay(_ mac: String, _ t: Int) throws { ble.testIngestHistory(try camera(mac, replayedAt: t)) }
        func kept(_ mac: String) throws -> Bool { ble.replayRefiledLiveRow(try XCTUnwrap(ble.detection(for: camera(mac).id))) }

        let first = "aa:bb:cc:dd:ee:01", offline = "aa:bb:cc:dd:ee:02", both = "aa:bb:cc:dd:ee:03"
        try live(first); try replay(first, at + 180)
        XCTAssertTrue(try kept(first))
        try replay(offline, at + 180)
        XCTAssertFalse(try kept(offline), "only ever heard offline")
        // Logged offline before it was heard live, so its first-seen is the board's, not exact.
        try live(both); try replay(both, at - 120); try replay(both, at + 180)
        XCTAssertNotEqual(ble.timeBasis(for: try camera(both).id), .exact)
        XCTAssertTrue(try kept(both))
    }

    func testAlertTitleHedgesBelowAStrongMatch() {
        XCTAssertEqual(CarPlayCopy.alertTitle(confidence: 80), "ALPR camera heard")
        XCTAssertEqual(CarPlayCopy.alertTitle(confidence: 79), "Possible ALPR camera")
    }

    /// FAILS IF alerts can come faster than one every 10 s, or one camera can repeat within 10 min.
    func testAlertLimits() {
        let t0 = Date(timeIntervalSince1970: 1_000_000)
        XCTAssertTrue(CarPlayCopy.alertDue("a", now: t0, lastAlertAt: .distantPast, alertedAt: [:]))
        XCTAssertFalse(CarPlayCopy.alertDue("b", now: t0 + 9, lastAlertAt: t0, alertedAt: ["a": t0]))
        XCTAssertTrue(CarPlayCopy.alertDue("b", now: t0 + 10, lastAlertAt: t0, alertedAt: ["a": t0]))
        XCTAssertFalse(CarPlayCopy.alertDue("a", now: t0 + 599, lastAlertAt: t0, alertedAt: ["a": t0]))
        XCTAssertTrue(CarPlayCopy.alertDue("a", now: t0 + 600, lastAlertAt: t0, alertedAt: ["a": t0]))
    }

    func testConnectionWord() {
        XCTAssertEqual(CarPlayCopy.connectionWord(awaitingUnlock: true, chip: "CONNECTED"), "waiting for iPhone unlock")
        XCTAssertEqual(CarPlayCopy.connectionWord(awaitingUnlock: false, chip: "CONNECTED"), "connected")
        XCTAssertEqual(CarPlayCopy.connectionWord(awaitingUnlock: false, chip: LinkChip.sampleLabel), "sample data")
        XCTAssertEqual(CarPlayCopy.connectionWord(awaitingUnlock: false, chip: "BT OFF"), "Bluetooth off")
    }

    /// FAILS IF Detector stops leading with the last of each kind, a locked launch gets more than
    /// one row, or a missing battery reads as a number.
    func testDetectorRows() throws {
        let rows = CarPlayCopy.detectorItems(lastALPR: "4m ago", lastOther: nil, empty: CarPlayCopy.noAlerts,
                                             beacon: "connected \u{00B7} sound on", battery: nil)
        XCTAssertEqual(rows.map(\.title), ["Last ALPR camera", "Last other device", "Beacon"])
        XCTAssertEqual(rows.map(\.detail), ["4m ago", "none yet", "connected \u{00B7} sound on"])
        let loading = CarPlayCopy.detectorItems(lastALPR: nil, lastOther: "just now", empty: "loading alerts",
                                                beacon: "connected", battery: "82%")
        XCTAssertEqual(loading.map(\.detail), ["loading alerts", "just now", "connected", "82%"])
        let locked = CarPlayCopy.detectorItems(lastALPR: nil, lastOther: nil, empty: CarPlayCopy.waitingForUnlock,
                                               beacon: CarPlayCopy.waitingForUnlock, battery: nil)
        XCTAssertEqual(locked.map(\.title), ["Beacon"])
        XCTAssertEqual(CarPlayCopy.lastLine(try detection(.flockCamera, confidence: 79), ago: "4m ago"),
                       "4m ago \u{00B7} possible")
        XCTAssertEqual(CarPlayCopy.lastLine(try detection(.flockCamera, confidence: 80), ago: "4m ago"), "4m ago")
    }

    /// FAILS IF the Beacon row reads a plain "connected" while the board is not listening for
    /// ALPR cameras, or drops why it will not sound.
    func testBeaconWordSaysWhetherTheBoardListens() {
        func word(_ chip: String = "CONNECTED", scanning: Bool = true, alpr: Bool = true, sound: Bool? = true,
                  locked: Bool = false) -> String {
            CarPlayCopy.beaconWord(awaitingUnlock: locked, chip: chip, scanning: scanning, alprOn: alpr, sound: sound)
        }
        XCTAssertEqual(word(), "connected \u{00B7} sound on")
        XCTAssertEqual(word(sound: false), "connected \u{00B7} sound off")
        func silent(sound: Bool) -> String {
            CarPlayCopy.beaconWord(awaitingUnlock: false, chip: "CONNECTED", scanning: true, alprOn: true,
                                   sound: sound, volume: 0)
        }
        XCTAssertEqual(silent(sound: true), "connected \u{00B7} volume 0")
        XCTAssertEqual(silent(sound: false), "connected \u{00B7} sound off")
        XCTAssertEqual(word(sound: nil), "connected")                       // mesh board, or no report yet
        XCTAssertEqual(word(scanning: false), "connected \u{00B7} radios off")
        XCTAssertEqual(word(alpr: false), "connected \u{00B7} ALPR off")
        XCTAssertEqual(word("RADIO FAULT"), "connected \u{00B7} radio fault")
        XCTAssertEqual(word("RECONNECTING"), "reconnecting")
        XCTAssertEqual(word(locked: true), CarPlayCopy.waitingForUnlock)
    }

    /// FAILS IF the car stops warning when the phone would suggest a charge.
    func testBatteryLineCarriesTheChargeAdvice() {
        XCTAssertNil(CarPlayCopy.batteryLine(nil, charging: false, advice: nil))
        XCTAssertEqual(CarPlayCopy.batteryLine(82, charging: false, advice: nil), "82%")
        XCTAssertEqual(CarPlayCopy.batteryLine(82, charging: true, advice: nil), "82% \u{00B7} charging")
        XCTAssertEqual(CarPlayCopy.batteryLine(18, charging: false, advice: .low), "18% \u{00B7} low")
        XCTAssertEqual(CarPlayCopy.batteryLine(9, charging: false, advice: .chargeSoon), "9% \u{00B7} charge soon")
        XCTAssertEqual(CarPlayCopy.batteryLine(4, charging: false, advice: .chargeNow), "4% \u{00B7} charge now")
    }

    /// FAILS IF a busy street of other devices pushes an ALPR camera off Recent, Recent's order
    /// stops being newest first, or a weak match loses its hedge.
    func testRecentKeepsRoomForALPRCameras() throws {
        func mac(_ n: Int) -> String { String(format: "aa:bb:cc:dd:ee:%02x", n) }
        let never: (Detection) -> Bool = { _ in false }
        let others = try (0..<20).map { try detection(.drone, mac: mac($0)) }
        let alpr = try detection(.flockCamera, mac: mac(99), confidence: 79)
        let rows = CarPlayCopy.recentRows(others + [alpr], refiled: never)          // newest first: the camera is oldest
        XCTAssertEqual(rows.count, CarPlayCopy.recentLimit)
        XCTAssertEqual(rows.last?.id, alpr.id)
        XCTAssertEqual(rows.dropLast().map(\.id), others.prefix(11).map(\.id))
        let cameras = try (0..<20).map { try detection(.flockCamera, mac: mac(100 + $0), confidence: 90) }
        XCTAssertEqual(CarPlayCopy.recentRows(others + cameras, refiled: never).filter { $0.type == .flockCamera }.count, 6)
        XCTAssertEqual(CarPlayCopy.recentRows(cameras, refiled: never).count, 12)
        XCTAssertEqual(CarPlayCopy.recentRows(try [detection(.tracker), detection(.flockCamera, history: true)], refiled: never).count, 0)
        XCTAssertEqual(CarPlayCopy.rowName(alpr), "Possible ALPR camera")
        XCTAssertEqual(CarPlayCopy.rowName(cameras[0]), "ALPR camera")
        XCTAssertEqual(CarPlayCopy.rowName(others[0]), "Other device")
    }

    /// FAILS IF an empty list says "no alerts yet" before the saved alerts are read back (seen in
    /// the CarPlay Simulator 2026-12-14: a cold launch showed it until the next refresh).
    func testRecentEmptyWaitsForTheSavedAlerts() {
        XCTAssertEqual(CarPlayCopy.recentEmpty(awaitingUnlock: true, loading: true), "waiting for iPhone unlock")
        XCTAssertEqual(CarPlayCopy.recentEmpty(awaitingUnlock: false, loading: true), "loading alerts")
        XCTAssertEqual(CarPlayCopy.recentEmpty(awaitingUnlock: false, loading: false), CarPlayCopy.noAlerts)
    }

    /// FAILS IF a camera card the driver just opened is closed by pins that only move the
    /// distances, if new cameras wait for it, or if Apple's minute between new pins is broken.
    func testPinsWaitForAnOpenCard() {
        let t0 = Date(timeIntervalSinceReferenceDate: 0)
        func hold(sinceLast: TimeInterval, sincePick: TimeInterval, same: Bool) -> Bool {
            CarPlayCopy.holdPins(now: t0.addingTimeInterval(1_000), lastPinsAt: t0.addingTimeInterval(1_000 - sinceLast),
                                 pickedAt: t0.addingTimeInterval(1_000 - sincePick), sameCameras: same)
        }
        XCTAssertTrue(hold(sinceLast: 59, sincePick: 999, same: false))   // Apple's minute
        XCTAssertFalse(hold(sinceLast: 61, sincePick: 999, same: true))   // distances follow the car
        XCTAssertTrue(hold(sinceLast: 61, sincePick: 30, same: true))     // card open: distances wait
        XCTAssertFalse(hold(sinceLast: 61, sincePick: 30, same: false))   // new cameras do not
        XCTAssertFalse(hold(sinceLast: 61, sincePick: 61, same: true))
        XCTAssertFalse(CarPlayCopy.holdPins(now: t0, lastPinsAt: .distantPast, pickedAt: .distantPast,
                                            sameCameras: false))           // a connection's first pins
    }

    /// FAILS IF the car's pins are not CarPlay's sizes (it resizes anything else); the two tiers, a
    /// ring with and without its pointer, or a heard ALPR camera and a mapped one draw alike; or a
    /// heard non-ALPR pin shows its type.
    @MainActor
    func testPinsAreThePhoneRingsAtCarPlaySize() throws {
        func ring(_ confirmed: Bool, _ cdeg: UInt16?, _ side: CGSize = CPPointOfInterest.pinImageSize) throws -> UIImage {
            try XCTUnwrap(CarPlayPins.ring(confirmed: confirmed, directionCdeg: cdeg, side: side, scale: 2))
        }
        let solid = try ring(true, nil), dashed = try ring(false, nil), aimed = try ring(true, 9_000)
        XCTAssertEqual(solid.size, CPPointOfInterest.pinImageSize)
        XCTAssertEqual(solid.scale, 2)
        XCTAssertEqual(try ring(true, nil, CPPointOfInterest.selectedPinImageSize).size,
                       CPPointOfInterest.selectedPinImageSize)
        XCTAssertNotEqual(solid.pngData(), dashed.pngData())
        XCTAssertNotEqual(solid.pngData(), aimed.pngData())
        let alpr = try XCTUnwrap(CarPlayPins.heard(.flockCamera, side: CPPointOfInterest.pinImageSize, scale: 2))
        let other = try XCTUnwrap(CarPlayPins.heard(.drone, side: CPPointOfInterest.pinImageSize, scale: 2))
        XCTAssertEqual(alpr.size, CPPointOfInterest.pinImageSize)
        XCTAssertNotEqual(alpr.pngData(), other.pngData())
        // Every other type draws the same pin, so the car's art names no more than its words.
        XCTAssertEqual(other.pngData(), try XCTUnwrap(CarPlayPins.heard(.axonBodyCam, side: CPPointOfInterest.pinImageSize, scale: 2)).pngData())
        XCTAssertNotEqual(alpr.pngData(), solid.pngData())
    }

    /// FAILS IF Detector's last rows say "none yet" before the saved alerts are read.
    func testLastAlertSaysWhyThereIsNoneYet() {
        XCTAssertEqual(CarPlayCopy.lastAlert("1m ago", empty: "loading alerts"), "1m ago")
        XCTAssertEqual(CarPlayCopy.lastAlert(nil, empty: "loading alerts"), "loading alerts")
        XCTAssertEqual(CarPlayCopy.lastAlert(nil, empty: "waiting for iPhone unlock"), "waiting for iPhone unlock")
        XCTAssertNil(CarPlayCopy.lastAlert(nil, empty: CarPlayCopy.noAlerts))
    }
}
