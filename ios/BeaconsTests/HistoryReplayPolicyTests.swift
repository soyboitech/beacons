import XCTest
@testable import Beacons

final class HistoryReplayPolicyTests: XCTestCase {
    func testCleanDrainMayCheckpointHighestReceivedSequence() {
        XCTAssertEqual(
            historyEndDisposition(received: 100, expected: 100, resyncAttempts: 0, resyncCap: 2),
            .complete)
    }

    func testWireGapRetriesOnlyWithinThisConnectionsBudget() {
        XCTAssertEqual(
            historyEndDisposition(received: 99, expected: 100, resyncAttempts: 1, resyncCap: 2),
            .retryNow)
        XCTAssertEqual(
            historyEndDisposition(received: 99, expected: 100, resyncAttempts: 2, resyncCap: 2),
            .deferIncomplete)
    }

    func testLostBeginNeverFinalizesAStaleGenerationEvenForAnEmptyDrain() {
        // A board wipe can change generation while the begin notify is lost. end(n: 0) matching
        // received=0 is therefore NOT proof that the old tuple may be checkpointed.
        XCTAssertEqual(historyEndDisposition(
            received: 0, expected: 0, resyncAttempts: 0, resyncCap: 2,
            beginSeen: false), .retryNow)
        XCTAssertEqual(historyEndDisposition(
            received: 0, expected: 0, resyncAttempts: 2, resyncCap: 2,
            beginSeen: false), .deferIncomplete)
        XCTAssertFalse(historyEnvelopeAuthorizesCheckpoint(beginSeen: false))
    }

    func testMatchingEmptyDrainWithItsBeginMayFinalize() {
        XCTAssertEqual(historyEndDisposition(
            received: 0, expected: 0, resyncAttempts: 0, resyncCap: 2,
            beginSeen: true), .complete)
        XCTAssertTrue(historyEnvelopeAuthorizesCheckpoint(beginSeen: true))
    }

    func testIncompleteAttemptDisclosesAllObservableShortfall() {
        XCTAssertEqual(replayUnreplayedCount(
            promised: 100, sent: 100, received: 99, transportComplete: false), 1)
        XCTAssertEqual(replayUnreplayedCount(
            promised: 100, sent: 99, received: 99, transportComplete: true), 1)
        XCTAssertEqual(replayUnreplayedCount(
            promised: 100, sent: 99, received: 98, transportComplete: false), 2)
        XCTAssertEqual(replayUnreplayedCount(
            promised: 100, sent: 100, received: 101, transportComplete: false), 1)
    }

    func testReplayGenerationUsesExactNonzeroUInt32Lexeme() {
        XCTAssertEqual(Detection.exactWireUInt32(
            forKey: "gen", in: Data(#"{"hist":"begin","gen":42}"#.utf8)), 42)
        for raw in [
            #"{"hist":"begin","gen":1.0000000000000000001}"#,
            #"{"hist":"begin","gen":4294967296}"#,
            #"{"hist":"begin","gen":42,"gen":43}"#,
            #"{"hist":"begin","gen":42,"g\u0065n":43}"#,
        ] {
            XCTAssertNil(Detection.exactWireUInt32(forKey: "gen", in: Data(raw.utf8)), raw)
        }
    }

    /// A drain files an older buffered record after the live row for the same id. The live row
    /// carries ch, which a replay never has, so it must stay. Android used to file every anchored
    /// replay over it, and its CSV lost wifi_channel where this export kept it. The replay stamp is
    /// ingestHistory's capturedAt. Fixtures are verbatim in Android's twin,
    /// HistoryReplayPolicyTest.olderReplayNeverReplacesNewerLiveRow.
    func testOlderReplayNeverReplacesNewerLiveRow() throws {
        let live = try Detection.decodeWireJSON(Data(
            (#"{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-70,"# +
             #""det":"Hikvision on wifi","ch":149,"n":2}"#).utf8))
        let replay = try Detection.decodeWireJSON(Data(
            (#"{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-80,"n":1,"# +
             #""hist":true,"seq":7,"at":1790000000,"boot":3,"ms":5000}"#).utf8))
        XCTAssertEqual(live.id, replay.id)
        XCTAssertNil(replay.wifiChannel)
        let replayStamp = try XCTUnwrap(replay.capturedAt)
        let liveSeenAt = replayStamp.addingTimeInterval(60)
        let kept = replayReplacesRow(stamp: replayStamp, rowLastSeen: liveSeenAt) ? replay : live
        XCTAssertEqual(kept.wifiChannel, 149)
        // A replay that is not older still files, so the rule cannot pass by refusing everything.
        XCTAssertTrue(replayReplacesRow(stamp: liveSeenAt, rowLastSeen: liveSeenAt))
        XCTAssertTrue(replayReplacesRow(stamp: replayStamp, rowLastSeen: nil))
    }

    /// 2026-12-05 export: a device heard live, then replaced by a NEWER replay, lost its maker,
    /// company_id and wifi_channel, because the replay was filed bare. Fixtures are verbatim in
    /// Android's twin, HistoryReplayPolicyTest.newerReplayKeepsTheLiveRowsDetail.
    func testNewerReplayKeepsTheLiveRowsDetail() throws {
        func decode(_ json: String) throws -> Detection { try Detection.decodeWireJSON(Data(json.utf8)) }
        let live = try decode(
            #"{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-70,"# +
            #""det":"Hikvision on wifi","ch":149,"n":2}"#)
        let replay = try decode(
            #"{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-80,"n":9,"# +
            #""hist":true,"seq":8,"at":1790000600,"boot":3,"ms":605000}"#)
        let replayStamp = try XCTUnwrap(replay.capturedAt)
        XCTAssertTrue(replayReplacesRow(stamp: replayStamp, rowLastSeen: replayStamp.addingTimeInterval(-60)))
        let filed = replayKeepingLiveDetail(replay, over: live)
        XCTAssertEqual(filed.detail, "Hikvision on wifi")
        XCTAssertEqual(filed.wifiChannel, 149)
        // Everything else is the replay's.
        XCTAssertEqual(filed.rssi, -80)
        XCTAssertEqual(filed.count, 9)
        XCTAssertTrue(filed.isHistory)

        let liveGlasses = try decode(
            #"{"t":9,"s":0,"meth":3,"c":85,"mac":"c4:0b:31:aa:10:02","rssi":-70,"# +
            #""name":"Ray-Ban Meta 0A3F","cid":427,"n":2}"#)
        let replayGlasses = try decode(
            #"{"t":9,"s":0,"meth":3,"c":85,"mac":"c4:0b:31:aa:10:02","rssi":-75,"name":"Ray-Ba","# +
            #""n":4,"hist":true,"seq":9,"at":1790000600,"boot":3,"ms":605000}"#)
        let glasses = replayKeepingLiveDetail(replayGlasses, over: liveGlasses)
        XCTAssertEqual(glasses.companyId, 427)
        XCTAssertEqual(glasses.name, "Ray-Ban Meta 0A3F")

        // A Desert row keeps its kind, its full name and the label read from both.
        let liveDesert = try decode(
            #"{"t":7,"s":0,"meth":0,"c":0,"mac":"5a:00:00:00:00:07","rssi":-70,"# +
            #""name":"Galaxy Watch7","k":6,"n":2}"#)
        let replayDesert = try decode(
            #"{"t":7,"s":0,"meth":0,"c":0,"mac":"5a:00:00:00:00:07","rssi":-75,"name":"Galaxy","# +
            #""n":4,"hist":true,"seq":11,"at":1790000600,"boot":3,"ms":605000}"#)
        XCTAssertEqual(liveDesert.type, .nearbyDevice)
        XCTAssertNil(replayDesert.desertLabel)
        let desert = replayKeepingLiveDetail(replayDesert, over: liveDesert)
        XCTAssertEqual(desert.desertKind, 6)
        XCTAssertEqual(desert.desertLabel, "Likely watch or fitness band")

        // A different kind of sighting keeps nothing: an untagged advert's replay must not be
        // labelled with the tagged advert's body cam signature.
        let tagged = try decode(
            #"{"t":3,"s":0,"meth":8,"c":90,"mac":"d8:1f:65:00:00:01","rssi":-82,"# +
            #""det":"BWC DEVICE","n":2}"#)
        let untaggedReplay = try decode(
            #"{"t":3,"s":0,"meth":1,"c":75,"mac":"d8:1f:65:00:00:01","rssi":-85,"n":3,"# +
            #""hist":true,"seq":10,"at":1790000600,"boot":3,"ms":605000}"#)
        XCTAssertNil(replayKeepingLiveDetail(untaggedReplay, over: tagged).detail)
        // No row to keep from: the replay as it came.
        XCTAssertEqual(replayKeepingLiveDetail(replay, over: nil), replay)
    }

    /// One Liteon radio that asks for a Flock network, then sends a probe with no name, stays a
    /// probe request. Wrong inputs: filing the frame bare turns the row into an OUI match; keeping
    /// a name some other method matched makes one up. TWIN: Android aNamelessProbeKeepsTheNetworkAskedFor.
    func testANamelessProbeKeepsTheNetworkAskedFor() throws {
        func decode(_ json: String) throws -> Detection { try Detection.decodeWireJSON(Data(json.utf8)) }
        let named = try decode(
            #"{"t":1,"s":1,"meth":6,"c":72,"mac":"c0:35:32:00:00:01","rssi":-60,"name":"Flock-A1B2C3","det":"named","n":1}"#)
        let bare = try decode(
            #"{"t":1,"s":1,"meth":6,"c":72,"mac":"c0:35:32:00:00:01","rssi":-90,"det":"bare","n":2}"#)
        XCTAssertEqual(bare.matchedOn, .oui)
        let filed = keepingProbedName(bare, over: named)
        XCTAssertEqual(filed.matchedOn, .probe)
        XCTAssertEqual(filed.name, "Flock-A1B2C3")
        XCTAssertEqual(filed.detail, "named")
        XCTAssertEqual(filed.rssi, -90, "everything else is the new frame's")
        XCTAssertEqual(keepingProbedName(bare, over: nil), bare)
        let byName = try decode(
            #"{"t":1,"s":0,"meth":2,"c":80,"mac":"c0:35:32:00:00:01","rssi":-60,"name":"FS Ext Battery","n":1}"#)
        XCTAssertEqual(keepingProbedName(bare, over: byName), bare)
    }
}
