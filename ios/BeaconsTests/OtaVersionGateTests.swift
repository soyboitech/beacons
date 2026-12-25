import XCTest
@testable import Beacons

/// Pins the ASCII-only firmware-version gate. `Character.isNumber` alone accepts every Unicode
/// number (fullwidth digits, Arabic-Indic, Devanagari, Roman numerals, fractions), and the
/// running-version string comes off the board's Status frame, which the threat model treats as
/// attacker-influenced. A spoofed "numeric" version that satisfies the >= compare reaches the
/// confirm write, which disarms bootloader rollback. Mirrors Android's OtaSafetyPolicyTest.
final class OtaVersionGateTests: XCTestCase {

    private func status(version: String) throws -> DeviceStatus {
        let json = #"{"fw":"beacon board \#(version)"}"#
        return try JSONDecoder().decode(DeviceStatus.self, from: Data(json.utf8))
    }

    func testPlainDottedNumericVersionsPass() {
        XCTAssertTrue(BLEManager.isNumericVersion("2"))
        XCTAssertTrue(BLEManager.isNumericVersion("1.7"))
        XCTAssertTrue(BLEManager.isNumericVersion("2.0.0"))
        XCTAssertTrue(BLEManager.isNumericVersion("2.0.4-rc1"))
        XCTAssertTrue(BLEManager.isNumericVersion("2.0.4-rc.1-test"))
        XCTAssertTrue(BLEManager.isNumericVersion("1023.0.0"))
        XCTAssertTrue(BLEManager.isNumericVersion("000000000000000000000000000001"))
    }

    func testNonAsciiDigitsNeverPass() {
        XCTAssertFalse(BLEManager.isNumericVersion("\u{FF12}.\u{FF10}.\u{FF14}"))   // fullwidth 2.0.4
        XCTAssertFalse(BLEManager.isNumericVersion("\u{0662}.\u{0660}.\u{0664}"))   // Arabic-Indic
        XCTAssertFalse(BLEManager.isNumericVersion("\u{0968}.\u{0966}.\u{096A}"))   // Devanagari
        XCTAssertFalse(BLEManager.isNumericVersion("2.\u{FF10}.4"))                 // one smuggled field
        XCTAssertFalse(BLEManager.isNumericVersion("\u{2162}.0.0"))                 // Roman numeral III (No/Nl)
        XCTAssertFalse(BLEManager.isNumericVersion("\u{00BD}"))                     // vulgar fraction 1/2
    }

    func testMalformedShapesNeverPass() {
        XCTAssertFalse(BLEManager.isNumericVersion(""))
        XCTAssertFalse(BLEManager.isNumericVersion("ESP32"))
        XCTAssertFalse(BLEManager.isNumericVersion("2..4"))
        XCTAssertFalse(BLEManager.isNumericVersion("-rc1"))
        XCTAssertFalse(BLEManager.isNumericVersion("1024.0.0"))
        XCTAssertFalse(BLEManager.isNumericVersion("2.0.4.1"))
        XCTAssertFalse(BLEManager.isNumericVersion("0.0.0"))
        XCTAssertFalse(BLEManager.isNumericVersion("2.0.4-"))
        XCTAssertFalse(BLEManager.isNumericVersion("2.0.4-_rc"))
        XCTAssertFalse(BLEManager.isNumericVersion("2.0.4-rc+meta"))
        XCTAssertFalse(BLEManager.isNumericVersion("2.0.4-" + String(repeating: "r", count: 26)))
        // Leading dash: Swift's split omits empty subsequences by default, so "-1" used to yield
        // core "1" and PASS while Android's substringBefore("-") rejected it. Cross-platform
        // parity is the contract; these pin the omittingEmptySubsequences: false fix.
        XCTAssertFalse(BLEManager.isNumericVersion("-1"))
        XCTAssertFalse(BLEManager.isNumericVersion("-2.0.4"))
        XCTAssertFalse(BLEManager.isNumericVersion("--1"))
    }

    func testComparisonUsesThePackedNumericCore() {
        XCTAssertTrue(BLEManager.isFirmwareVersionAtLeast("2", "2.0.0"))
        XCTAssertTrue(BLEManager.isFirmwareVersionAtLeast("2.0.6", "2.0.6-rc1"))
        XCTAssertTrue(BLEManager.isFirmwareVersionAtLeast(
            "000000000000000000000000000001", "1"))
        XCTAssertFalse(BLEManager.isFirmwareVersionAtLeast("2.0.5", "2.0.6"))
        XCTAssertFalse(BLEManager.isFirmwareVersionAtLeast("2.0.1024", "2.0.6"))
    }

    func testOfferGateUsesPackedCoreAndFailsClosed() throws {
        XCTAssertFalse(try status(version: "2.0.6").updateAvailable(latest: "2.0.6-rc1"))
        XCTAssertFalse(try status(version: "2.0.6-rc1").updateAvailable(latest: "2.0.6"))
        XCTAssertTrue(try status(version: "2.0.5").updateAvailable(latest: "2.0.6-rc1"))
        XCTAssertFalse(try status(version: "2.0.5").updateAvailable(latest: "2.0.1024"))
        XCTAssertFalse(try status(version: "ESP32").updateAvailable(latest: "2.0.6"))
    }

    /// A board back on an older version is worded by what the app saw before the link dropped:
    /// the board's "done" (it accepted the image and restarted) or no "done" at all. Both
    /// sentences are written out, so swapping the two cases, or wording them alike, fails.
    /// TWIN: OtaSafetyPolicyTest "a board back on old firmware is worded by whether it accepted
    /// the image" (Android), the same two sentences.
    func testBoardBackOnOldFirmwareIsWordedByWhetherItAcceptedTheImage() {
        XCTAssertEqual(
            BLEManager.otaCameBackOnOldFirmwareReason(boardAccepted: true),
            "The board accepted the update and restarted, then came back on its previous firmware, so it stayed safe. The update didn't take; try again.")
        XCTAssertEqual(
            BLEManager.otaCameBackOnOldFirmwareReason(boardAccepted: false),
            "The connection dropped before the board confirmed the update, and it came back on its previous firmware, so it stayed safe. The update didn't take; try again.")
    }

    /// TWIN: OtaSafetyPolicyTest "the find sound needs firmware 2_3_0 and a buzzer..." (Android).
    func testFindSoundAndLinkSignal() throws {
        func board(_ json: String) throws -> DeviceStatus {
            try JSONDecoder().decode(DeviceStatus.self, from: Data(json.utf8))
        }
        XCTAssertTrue(try board(#"{"fw":"beacon board 2.3.0","psnd":false}"#).playsFindSound)
        XCTAssertFalse(try board(#"{"fw":"beacon board 2.2.5","psnd":true}"#).playsFindSound)
        XCTAssertFalse(try board(#"{"fw":"mesh-detect-ACAB 2.3.0"}"#).playsFindSound, "no buzzer")
        let signal = LinkSignal()
        signal.add(-60); signal.add(127); signal.add(-55)
        XCTAssertEqual(signal.trend, [-60, -55])
        (-62 ... -2).forEach(signal.add)
        XCTAssertEqual(signal.trend, Array(-61 ... -2))
    }

    /// alerts.cpp buzzerTone mutes the shutdown motif and the rev-B hold-to-start ack from 2.2.1;
    /// older firmware plays them muted, so the Alerts caption and Desert note must keep warning
    /// there. Both sides of the boundary are asserted, so moving the threshold either way fails.
    /// TWIN: OtaSafetyPolicyTest "the Alerts copy promises muted power cues only from firmware
    /// 2_2_1" (Android).
    func testMuteCoversPowerCuesFromFirmware221() throws {
        XCTAssertFalse(try status(version: "2.2.0").muteCoversPowerCues)
        XCTAssertTrue(try status(version: "2.2.1").muteCoversPowerCues)
        XCTAssertTrue(try status(version: "2.3.0").muteCoversPowerCues)
        XCTAssertFalse(try status(version: "2.1.9").muteCoversPowerCues)
        // From 2.2.3 the board sends "psnd" and the power cues play through the mute.
        let psnd = try JSONDecoder().decode(DeviceStatus.self,
                                            from: Data(#"{"fw":"beacon board 2.2.3","psnd":true}"#.utf8))
        XCTAssertFalse(psnd.muteCoversPowerCues)
        // A version that does not parse keeps the louder, older wording.
        XCTAssertFalse(try status(version: "2.2.1x").muteCoversPowerCues)
        XCTAssertFalse(try status(version: "ESP32").muteCoversPowerCues)
    }

    /// The offline fallback compares each board against its OWN published line: the beacon boards
    /// and the OUI-Spy at DeviceStatus.latestVersion, the two Mesh-Detect builds at
    /// colonelLatestVersion. The versions are written out, not read from the literals, so a wrong
    /// literal fails as well as a fallback entry that reads the other one; they are what
    /// https://soyboi.tech/firmware/firmware-latest.json listed on 2026-12-18. A release that
    /// bumps a literal bumps its rows here.
    /// TWIN: OtaSafetyPolicyTest "the offline fallback names each board at its own published
    /// firmware" (Android), the same table.
    func testOfflineFallbackNamesEachBoardAtItsOwnPublishedFirmware() {
        XCTAssertEqual(FirmwareManifest.fallback.builds.mapValues(\.version), [
            "beacon board": "2.3.0",
            "beacon board rev-B": "2.3.0",
            "ACAB-ouispy": "2.3.0",
            "mesh-detect-ACAB": "2.2.3",
            "mesh-detect-ACAB-ch1": "2.2.3",
        ])
        XCTAssertEqual(DeviceStatus.latestVersion, "2.3.0")
        XCTAssertEqual(DeviceStatus.colonelLatestVersion, "2.2.3")
    }

    /// The third row is the rule: a label with no manifest entry (listed: nil) has no published
    /// build to be behind, so it is not outdated whatever the app's own literals say. On
    /// 2026-11-26 that covers "beacon c5", "beacon c5 devkitc" and a Mesh-Detect built for
    /// another channel, none of which the published manifest or FirmwareManifest.fallback lists.
    /// TWIN: OtaSafetyPolicyTest "a board is outdated only against a build the manifest lists for
    /// its label" (Android), the same rows.
    func testBoardIsOutdatedOnlyAgainstABuildTheManifestListsForItsLabel() throws {
        XCTAssertTrue(try status(version: "2.2.3").firmwareOutdated(listed: "2.2.4", revisionCompatible: true))
        XCTAssertFalse(try status(version: "2.2.4").firmwareOutdated(listed: "2.2.4", revisionCompatible: true))
        XCTAssertFalse(try status(version: "2.2.3").firmwareOutdated(listed: nil, revisionCompatible: true))
        XCTAssertFalse(try status(version: "2.2.3").firmwareOutdated(listed: "2.2.4", revisionCompatible: false))
        XCTAssertFalse(try status(version: "ESP32").firmwareOutdated(listed: "2.2.4", revisionCompatible: true))
    }

    // MARK: what's new

    /// web/changelog.json as written on 2026-12-14, the file the release tooling copies in.
    private static let changelog = #"""
    {
      "changes": [
        {
          "version": "2.3.0",
          "notes": [
            {
              "text": "low battery sounds: a soft chime at 10% and again at 5%, then a longer one as it turns itself off at 0%. charge it, then hold the side button to turn it back on.",
              "builds": [
                "beacon board rev-B"
              ]
            },
            {
              "text": "a steadier battery percentage. it drops evenly as the battery runs down, and 100% now means fully charged.",
              "builds": [
                "beacon board rev-B"
              ]
            },
            {
              "text": "fewer dropped connections with iPhones."
            },
            {
              "text": "find a misplaced beacon: the newest app can make it play a loud sound, even when it's muted.",
              "builds": [
                "beacon board",
                "beacon board rev-B",
                "ACAB-ouispy",
                "beacon c5",
                "beacon c5 devkitc"
              ]
            },
            {
              "text": "Desert mode now shows what a device likely is, such as AirPods, a Windows PC or a Tesla."
            }
          ]
        },
        {
          "version": "2.2.5",
          "notes": [
            {
              "text": "muting a drone or body cam that sends its serial number keeps working after it changes address."
            }
          ]
        },
        {
          "version": "2.2.4",
          "notes": [
            {
              "text": "the finder updates faster, so it's easier to walk up to a device."
            },
            {
              "text": "body cams that share one address now show up separately."
            }
          ]
        },
        {
          "version": "2.2.3",
          "notes": [
            {
              "text": "power on and power off sounds have their own setting, so you still hear them when alerts are muted.",
              "builds": [
                "beacon board rev-B"
              ]
            },
            {
              "text": "the startup sound has its own setting, so you still hear it when alerts are muted.",
              "builds": [
                "beacon board",
                "ACAB-ouispy",
                "beacon c5",
                "beacon c5 devkitc"
              ]
            }
          ]
        }
      ]
    }
    """#

    /// A manifest as published: `listed` per fw label, and `changes` as raw JSON text (nil leaves
    /// the key out, which is every manifest published before the list existed).
    private func manifest(_ listed: [String: String], changes: String?) throws -> FirmwareManifest {
        let builds = listed.map {
            #""\#($0)":{"version":"\#($1)","ota":true,"app":{"url":"https://soyboi.tech/x","sha256":"ab","size":1,"sig":"cd"}}"#
        }.joined(separator: ",")
        let key = changes.map { #","changes":\#($0)"# } ?? ""
        return try JSONDecoder().decode(FirmwareManifest.self,
                                        from: Data(#"{"schema":1,"builds":{\#(builds)}\#(key)}"#.utf8))
    }

    /// The array inside web/changelog.json, as the tooling copies it.
    private func changelogArray() throws -> String {
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(Self.changelog.utf8)) as? [String: Any])
        return String(decoding: try JSONSerialization.data(withJSONObject: XCTUnwrap(root["changes"])), as: UTF8.self)
    }

    /// The rule the two apps and the flasher pages share, over the real list.
    func testWhatsNewFollowsTheListedBuildAndTheInstalledVersion() throws {
        let m = try manifest(["beacon board": "2.3.0", "beacon board rev-B": "2.3.0", "ACAB-ouispy": "2.2.3",
                              "mesh-detect-ACAB": "2.3.0"],
                             changes: changelogArray())
        XCTAssertEqual(m.changes.map(\.version), ["2.3.0", "2.2.5", "2.2.4", "2.2.3"])
        XCTAssertEqual(m.changes.map(\.notes.count), [5, 1, 2, 2])
        func shown(_ label: String, _ installed: String?, rev: String? = nil) -> [String: Int] {
            Dictionary(uniqueKeysWithValues: m.releaseNotes(forFwLabel: label, installed: installed, boardRev: rev)
                .map { ($0.version, $0.notes.count) })
        }
        // Behind: every release the update brings, newest first, with only this board's notes.
        XCTAssertEqual(shown("beacon board", "2.2.5"), ["2.3.0": 3])
        XCTAssertEqual(shown("beacon board rev-B", "2.2.5", rev: "B"), ["2.3.0": 5])
        XCTAssertEqual(m.releaseNotes(forFwLabel: "beacon board", installed: "2.2.3", boardRev: "A").map(\.version),
                       ["2.3.0", "2.2.5", "2.2.4"])
        // A release with no note for this board is left out: a Mesh-Detect has no power sounds.
        XCTAssertEqual(shown("mesh-detect-ACAB", "2.2.2"), ["2.3.0": 2, "2.2.5": 1, "2.2.4": 2])
        // Up to date: the installed release alone.
        XCTAssertEqual(shown("beacon board", "2.3.0"), ["2.3.0": 3])
        // A suffix is the same firmware, as it is to the update offer.
        XCTAssertEqual(shown("beacon board", "2.3.0-rc1"), ["2.3.0": 3])
        // Held back at 2.2.3: newer releases are not in that build, so they are never named.
        XCTAssertEqual(shown("ACAB-ouispy", "2.2.2"), ["2.2.3": 1])
        XCTAssertEqual(shown("ACAB-ouispy", "2.2.3"), ["2.2.3": 1])
        // Nothing to say: no version, one that does not parse, newer than listed, not listed, or
        // a listing for the other revision.
        XCTAssertEqual(shown("beacon board", nil), [:])
        XCTAssertEqual(shown("beacon board", "ESP32"), [:])
        XCTAssertEqual(shown("ACAB-ouispy", "2.2.4"), [:])
        XCTAssertEqual(shown("beacon c5", "2.2.5"), [:])
        XCTAssertEqual(shown("beacon board", "2.2.5", rev: "B"), [:])
        // Versions are numbers, not text: 2.2.10 is newer than 2.2.9.
        let digits = try manifest(["beacon board": "2.2.11"], changes: #"""
            [{"version":"2.2.11","notes":[{"text":"a"}]}, {"version":"2.2.10","notes":[{"text":"b"}]},
             {"version":"2.2.9","notes":[{"text":"c"}]}]
            """#)
        XCTAssertEqual(digits.releaseNotes(forFwLabel: "beacon board", installed: "2.2.9", boardRev: nil).map(\.version),
                       ["2.2.11", "2.2.10"])
    }

    /// The notes never cost the manifest: whatever `changes` holds, the builds still decode and
    /// the entries that can be read are kept.
    func testAMissingOrMalformedChangesListNeverFailsTheManifest() throws {
        for changes in [nil, "null", "{}", "\"soon\"", "7", "[]", "[1,null,\"x\",{}]"] {
            let m = try manifest(["beacon board": "2.3.0"], changes: changes)
            XCTAssertEqual(m.build(forFwLabel: "beacon board")?.version, "2.3.0", changes ?? "absent")
            XCTAssertEqual(m.changes, [], changes ?? "absent")
        }
        let m = try manifest(["beacon board": "2.3.0"], changes: #"""
            [7, {"version":2,"notes":[{"text":"number version"}]}, {"version":"2.3.0","notes":"none"},
             {"version":"newest","notes":[{"text":"not a version"}]}, {"version":"2.3.0"},
             {"version":"2.3.0","extra":1,"notes":[null, 3, {}, {"text":5}, {"text":" \n"},
               {"text":"for nobody","builds":[]}, {"text":"builds is not a list","builds":"beacon board"},
               {"text":"builds is null","builds":null},
               {"text":" kept "}, {"text":"also kept","builds":[null,3,"beacon board"]}]}]
            """#)
        XCTAssertEqual(m.releaseNotes(forFwLabel: "beacon board", installed: "2.2.5", boardRev: nil)
            .map { $0.notes.map(\.text) }, [["kept", "also kept"]])
        // The strict half stays strict: a manifest with no builds is still refused.
        XCTAssertThrowsError(try JSONDecoder().decode(FirmwareManifest.self,
                                                      from: Data(#"{"schema":1,"changes":[]}"#.utf8)))
        XCTAssertEqual(FirmwareManifest.fallback.changes, [])
    }

    func testWhatsNewIsCapped() throws {
        let note = #"{"text":"\#(String(repeating: "a", count: 400))"}"#
        let notes = Array(repeating: #"{"text":"other board","builds":["x"]}"#, count: 12)
            + Array(repeating: note, count: 20)
        let releases = (1...15).reversed().map {
            #"{"version":"2.0.\#($0)","notes":[\#(notes.joined(separator: ","))]}"#
        }
        let shown = try manifest(["beacon board": "2.0.15"], changes: "[\(releases.joined(separator: ","))]")
            .releaseNotes(forFwLabel: "beacon board", installed: "2.0.0-a", boardRev: nil)
        XCTAssertEqual(shown.map(\.version), (6...15).reversed().map { "2.0.\($0)" })
        XCTAssertTrue(shown.allSatisfy { $0.notes.count == 12 && $0.notes.allSatisfy { $0.text.count == 300 } })
    }

    /// FAILS if an iPhone may lock itself while an update runs, if the end of an update releases the
    /// finder's hold too, or if the phone stays awake once both are released.
    func testTheDeviceStaysAwakeWhileAnUpdateRuns() throws {
        try XCTSkipIf(ProcessInfo.processInfo.isMacCatalystApp, "a Mac holds a process activity instead")
        let ble = BLEManager(defaults: isolatedDefaults())
        ble.combinedState = .verifying
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled)
        ScreenHold.finder.set(true)
        ble.combinedState = .failed(reason: "")
        XCTAssertTrue(UIApplication.shared.isIdleTimerDisabled, "the finder is still open")
        ScreenHold.finder.set(false)
        XCTAssertFalse(UIApplication.shared.isIdleTimerDisabled)
    }
}
