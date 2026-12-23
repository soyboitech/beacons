package tech.acab.app.ble

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import tech.acab.app.model.Detection
import tech.acab.app.model.DeviceType
import tech.acab.app.model.matchedOn

class HistoryReplayPolicyTest {
    @Test fun cleanDrainMayCheckpointItsHighestReceivedSequence() {
        assertEquals(
            HistoryEndDisposition.COMPLETE,
            historyEndDisposition(received = 100, expected = 100, resyncAttempts = 0, resyncCap = 2),
        )
    }

    @Test fun aWireGapRetriesOnlyWithinThisConnectionsBudget() {
        assertEquals(
            HistoryEndDisposition.RETRY_NOW,
            historyEndDisposition(received = 99, expected = 100, resyncAttempts = 1, resyncCap = 2),
        )
        assertEquals(
            HistoryEndDisposition.DEFER_INCOMPLETE,
            historyEndDisposition(received = 99, expected = 100, resyncAttempts = 2, resyncCap = 2),
        )
    }

    @Test fun lostBeginNeverFinalizesAStaleGenerationEvenForAnEmptyDrain() {
        // A board wipe can change generation while the begin notify is lost. end(n=0) matching
        // received=0 is therefore NOT proof that the old tuple may be checkpointed.
        assertEquals(
            HistoryEndDisposition.RETRY_NOW,
            historyEndDisposition(
                received = 0, expected = 0, resyncAttempts = 0, resyncCap = 2,
                beginSeen = false,
            ),
        )
        assertEquals(
            HistoryEndDisposition.DEFER_INCOMPLETE,
            historyEndDisposition(
                received = 0, expected = 0, resyncAttempts = 2, resyncCap = 2,
                beginSeen = false,
            ),
        )
        assertFalse(historyEnvelopeAuthorizesCheckpoint(beginSeen = false))
    }

    @Test fun matchingEmptyDrainWithItsBeginMayFinalize() {
        assertEquals(
            HistoryEndDisposition.COMPLETE,
            historyEndDisposition(
                received = 0, expected = 0, resyncAttempts = 0, resyncCap = 2,
                beginSeen = true,
            ),
        )
        assertTrue(historyEnvelopeAuthorizesCheckpoint(beginSeen = true))
    }

    @Test fun incompleteAttemptDisclosesAllObservableShortfall() {
        assertEquals(1, replayUnreplayedCount(100, 100, 99, transportComplete = false))
        assertEquals(1, replayUnreplayedCount(100, 99, 99, transportComplete = true))
        assertEquals(2, replayUnreplayedCount(100, 99, 98, transportComplete = false))
        // A duplicate can balance or exceed the count without identifying which seq was missed.
        assertEquals(1, replayUnreplayedCount(100, 100, 101, transportComplete = false))
    }

    /** A drain files an older buffered record after the live row for the same id. The live row
     *  carries ch, which a replay never has, so it must stay. Android used to file every anchored
     *  replay over it, and its CSV lost wifi_channel where the iOS export kept it. The stamps are
     *  fileHistory's: at * 1000 for an anchored record, HIST_PSEUDO_BASE - seq * 1000 for approx.
     *  Fixtures are verbatim in iOS's twin, testOlderReplayNeverReplacesNewerLiveRow. */
    @Test fun olderReplayNeverReplacesNewerLiveRow() {
        val live = decode(
            """{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-70,""" +
            """"det":"Hikvision on wifi","ch":149,"n":2}""")
        val replay = decode(
            """{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-80,"n":1,""" +
            """"hist":true,"seq":7,"at":1790000000,"boot":3,"ms":5000}""")
        assertEquals(live.id, replay.id)
        assertNull(replay.wifiChannel)
        val replayStamp = replay.at * 1000L
        val liveSeenAt = replayStamp + 60_000L
        val kept = if (replayReplacesRow(replayStamp, liveSeenAt)) replay else live
        assertEquals(149, kept.wifiChannel)
        // The approx case the old approx-only guard covered: a pseudo stamp never wins either.
        assertFalse(replayReplacesRow(AcabBleManager.HIST_PSEUDO_BASE - 7 * 1000L, liveSeenAt))
        // A replay that is not older still files, so the rule cannot pass by refusing everything.
        assertTrue(replayReplacesRow(liveSeenAt, liveSeenAt))
        assertTrue(replayReplacesRow(replayStamp, null))
    }

    /** 2026-12-05 export: a device heard live, then replaced by a NEWER replay, lost its maker,
     *  company_id and wifi_channel, because the replay was filed bare. Fixtures are verbatim in
     *  iOS's twin, HistoryReplayPolicyTests.testNewerReplayKeepsTheLiveRowsDetail. */
    @Test fun newerReplayKeepsTheLiveRowsDetail() {
        val live = decode(
            """{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-70,""" +
            """"det":"Hikvision on wifi","ch":149,"n":2}""")
        val replay = decode(
            """{"t":10,"s":1,"meth":1,"c":65,"mac":"44:19:b6:22:0a:5c","rssi":-80,"n":9,""" +
            """"hist":true,"seq":8,"at":1790000600,"boot":3,"ms":605000}""")
        assertTrue(replayReplacesRow(replay.at * 1000L, replay.at * 1000L - 60_000L))
        val filed = replayKeepingLiveDetail(replay, live)
        assertEquals("Hikvision on wifi", filed.detail)
        assertEquals(149, filed.wifiChannel)
        // Everything else is the replay's.
        assertEquals(-80, filed.rssi)
        assertEquals(9, filed.count)
        assertTrue(filed.hist)

        val liveGlasses = decode(
            """{"t":9,"s":0,"meth":3,"c":85,"mac":"c4:0b:31:aa:10:02","rssi":-70,""" +
            """"name":"Ray-Ban Meta 0A3F","cid":427,"n":2}""")
        val replayGlasses = decode(
            """{"t":9,"s":0,"meth":3,"c":85,"mac":"c4:0b:31:aa:10:02","rssi":-75,"name":"Ray-Ba",""" +
            """"n":4,"hist":true,"seq":9,"at":1790000600,"boot":3,"ms":605000}""")
        val glasses = replayKeepingLiveDetail(replayGlasses, liveGlasses)
        assertEquals(427, glasses.companyId)
        assertEquals("Ray-Ban Meta 0A3F", glasses.name)

        // A Desert row keeps its kind, its full name and the label read from both.
        val liveDesert = decode(
            """{"t":7,"s":0,"meth":0,"c":0,"mac":"5a:00:00:00:00:07","rssi":-70,""" +
            """"name":"Galaxy Watch7","k":6,"n":2}""")
        val replayDesert = decode(
            """{"t":7,"s":0,"meth":0,"c":0,"mac":"5a:00:00:00:00:07","rssi":-75,"name":"Galaxy",""" +
            """"n":4,"hist":true,"seq":11,"at":1790000600,"boot":3,"ms":605000}""")
        assertEquals(DeviceType.NEARBY_DEVICE, liveDesert.type)
        assertNull(replayDesert.desertLabel)
        val desert = replayKeepingLiveDetail(replayDesert, liveDesert)
        assertEquals(6, desert.desertKind)
        assertEquals("Likely watch or fitness band", desert.desertLabel)

        // A different kind of sighting keeps nothing: an untagged advert's replay must not be
        // labelled with the tagged advert's body cam signature.
        val tagged = decode(
            """{"t":3,"s":0,"meth":8,"c":90,"mac":"d8:1f:65:00:00:01","rssi":-82,""" +
            """"det":"BWC DEVICE","n":2}""")
        val untaggedReplay = decode(
            """{"t":3,"s":0,"meth":1,"c":75,"mac":"d8:1f:65:00:00:01","rssi":-85,"n":3,""" +
            """"hist":true,"seq":10,"at":1790000600,"boot":3,"ms":605000}""")
        assertNull(replayKeepingLiveDetail(untaggedReplay, tagged).detail)
        // No row to keep from: the replay as it came.
        assertEquals(replay, replayKeepingLiveDetail(replay, null))
    }

    /** One Liteon radio that asks for a Flock network, then sends a probe with no name, stays a
     *  probe request. Wrong inputs: filing the frame bare turns the row into an OUI match; keeping
     *  a name some other method matched makes one up. TWIN: iOS testANamelessProbeKeepsTheNetworkAskedFor. */
    @Test fun aNamelessProbeKeepsTheNetworkAskedFor() {
        val named = decode(
            """{"t":1,"s":1,"meth":6,"c":72,"mac":"c0:35:32:00:00:01","rssi":-60,"name":"Flock-A1B2C3","det":"named","n":1}""")
        val bare = decode(
            """{"t":1,"s":1,"meth":6,"c":72,"mac":"c0:35:32:00:00:01","rssi":-90,"det":"bare","n":2}""")
        assertEquals(1, bare.matchedOn)
        val filed = keepingProbedName(bare, named)
        assertEquals(6, filed.matchedOn)
        assertEquals("Flock-A1B2C3", filed.name)
        assertEquals("named", filed.detail)
        assertEquals("everything else is the new frame's", -90, filed.rssi)
        assertEquals(bare, keepingProbedName(bare, null))
        val byName = decode(
            """{"t":1,"s":0,"meth":2,"c":80,"mac":"c0:35:32:00:00:01","rssi":-60,"name":"FS Ext Battery","n":1}""")
        assertEquals(bare, keepingProbedName(bare, byName))
    }

    /** The other half of the same rows: the relaunch relabelled their live first-seen as
     *  Reconstructed. The tag that stops it goes on a replayed row with a real stamp only. */
    @Test fun liveFirstSeenOnAReplayedRowIsTaggedExact() {
        val realStamp = 1_790_000_000_682L
        assertEquals("e", liveFirstSeenTag(offline = true, firstSeen = realStamp)?.optString("k"))
        // A live row already reloads as Exact, a pseudo stamp as Unknown: neither gets a tag.
        assertNull(liveFirstSeenTag(offline = false, firstSeen = realStamp))
        assertNull(liveFirstSeenTag(offline = true, firstSeen = AcabBleManager.HIST_PSEUDO_BASE - 7_000L))
        assertNull(liveFirstSeenTag(offline = true, firstSeen = null))
    }

    private fun decode(json: String): Detection = Detection.fromWireJson(json, JSONObject(json))
}
