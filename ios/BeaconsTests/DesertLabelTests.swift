import XCTest
@testable import Beacons

/// What a Desert row is called (DesertLabel.swift) and where the label shows. The case list is the
/// same one android DesertLabelTest runs. Names are made up in the shapes the drive logs held.
final class DesertLabelTests: XCTestCase {
    func testLabels() {
        let cases: [(kind: Int?, name: String?, cid: Int?, want: String?)] = [
            (nil, "myChevrolet", nil, "Likely car"),
            (nil, "DIRECT-ab-myCadillac 1234", nil, "Likely car"),
            (nil, "My VW 0000", nil, "Likely car"),
            (nil, "GMC0000", nil, "Likely car"),
            (nil, "DIRECT-BMW 00000", nil, "Likely car"),
            (nil, "TOYOTA C-HR-2.4g_000000", nil, "Likely car"),
            (nil, "Mazda_0000000000aa_SPL", nil, "Likely car"),
            (nil, "OBDII", nil, "Likely car"),
            (nil, "Tesla Guest", nil, nil),
            (nil, "Audi Guest", nil, nil),
            (nil, "BMW Customer Wi-Fi", nil, nil),
            (nil, "Mazda_Service", nil, nil),
            (nil, "Audio", nil, nil),
            (nil, "LAPD-HOTSPOT", nil, nil),
            (nil, "Abyss Watchers", nil, nil),
            (nil, "STARLINK", nil, "Likely Starlink"),
            (nil, "BlackVue770X-000000", nil, "Likely dashcam"),
            (nil, "Sam’s iPhone", nil, "Likely phone"),
            (nil, "Galaxy Tab A7 Lite", nil, "Likely tablet"),
            (nil, "Galaxy Watch6 (0000)", nil, "Likely watch or fitness band"),
            (nil, "JBL Charge 5", nil, "Likely speaker or headphones"),
            (nil, "Charge 6", nil, "Likely watch or fitness band"),
            (nil, nil, 76, "Likely Apple device"),
            (3, nil, 76, "Apple device"),
            (1, nil, 76, "Likely Tesla"),
            (5, nil, 76, "Bluetooth beacon"),
            (99, nil, 76, "Likely Apple device"),
            (9, "HomeNet", nil, "Wi-Fi network"),
            (9, "myGMC", nil, "Likely car"),
            (10, "myGMC", nil, "Looking for Wi-Fi"),
            (6, "", nil, "Likely Android device"),
            (nil, "HomeNet", nil, nil),
            (nil, nil, nil, nil),
        ]
        for c in cases {
            XCTAssertEqual(DesertLabel.label(kind: c.kind, name: c.name, companyId: c.cid), c.want,
                           "kind \(c.kind as Any), name \(c.name as Any), cid \(c.cid as Any)")
        }
    }

    private func row(_ extra: [String: Any], type: DeviceType = .nearbyDevice) throws -> Detection {
        let json: [String: Any] = ["t": type.rawValue, "s": 1, "meth": 1, "c": 0,
                                   "mac": "aa:bb:cc:dd:ee:77", "rssi": -60, "n": 1]
        return try Detection.decodeWireJSON(
            JSONSerialization.data(withJSONObject: json.merging(extra) { $1 }))
    }

    /// The label leads, the broadcast name moves to the subtitle, and the export value (displayName)
    /// does not move. FAILS IF a label reaches displayName, which is what CSV and GPX write.
    func testALabelledRowLeadsWithTheLabel() throws {
        let car = try row(["name": "myGMC"])
        XCTAssertEqual(car.titleName, "Likely car")
        XCTAssertEqual(car.displayName, "myGMC")
        XCTAssertEqual(DetectionRow.subtitle(for: car), "myGMC \u{00B7} \(car.method.label)")
        let named = try row(["name": "HomeNet"])
        XCTAssertEqual(named.titleName, "HomeNet")
        XCTAssertEqual(DetectionRow.subtitle(for: named), "ambient device \u{00B7} \(named.method.label)")
        let bare = try row([:])
        XCTAssertEqual(bare.titleName, "Unidentified device")
        XCTAssertEqual(bare.displayName, "Nearby Device")
        XCTAssertNil(try row(["name": "myGMC", "k": 1], type: .tracker).desertLabel)
    }

    func testTheUsersOwnNameOutranksTheLabel() throws {
        defer { DeviceNames.shared.rebuild(watched: [], ignored: []) }
        let car = try row(["name": "myGMC"])
        DeviceNames.shared.rebuild(
            watched: [WatchedDevice(mac: car.mac, label: "camp truck")],
            ignored: [])
        XCTAssertEqual(car.titleName, "camp truck")
        XCTAssertEqual(DetectionRow.subtitle(for: car), "Likely car \u{00B7} \(car.method.label)")
    }

    /// A mute or a watch files the row under its own displayName. That is not the user's name.
    func testMutingOrWatchingKeepsTheLabel() throws {
        defer { DeviceNames.shared.rebuild(watched: [], ignored: []) }
        for (fields, label) in [(["k": 1], "Likely Tesla"), (["name": "myGMC"], "Likely car")] as [([String: Any], String)] {
            let d = try row(fields)
            DeviceNames.shared.rebuild(watched: [WatchedDevice(mac: d.mac, label: d.displayName)], ignored: [])
            XCTAssertEqual(d.titleName, label)
        }
    }

    /// The code survives the on-disk checkpoint, and setting it later (live ingest carries a known
    /// one over a frame without it) moves the label with it.
    func testTheCodeRoundTripsAndDrivesTheLabel() throws {
        let tesla = try row(["k": 1, "cid": 0x4C])
        let back = try JSONDecoder().decode(Detection.self, from: JSONEncoder().encode(tesla))
        XCTAssertEqual(back.desertKind, 1)
        XCTAssertEqual(back.titleName, "Likely Tesla")
        var later = try row(["cid": 0x4C])
        XCTAssertEqual(later.titleName, "Likely Apple device")
        later.desertKind = 1
        XCTAssertEqual(later.titleName, "Likely Tesla")
    }

    func testSearchFindsTheWordsOnScreen() throws {
        let index = DetectionLogSearchIndex()
        XCTAssertTrue(DetectionLogQuery("tesla").matches(try row(["k": 1]), index: index))
        // Same id, new label: the cached haystack must not answer for the old one.
        XCTAssertFalse(DetectionLogQuery("tesla").matches(try row(["k": 3]), index: index))
        XCTAssertTrue(DetectionLogQuery("unidentified").matches(try row([:]), index: index))
    }
}
