package tech.acab.app.ui

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import tech.acab.app.model.Detection
import tech.acab.app.model.DeviceType
import tech.acab.app.model.TimeBasis
import tech.acab.app.model.hasName
import tech.acab.app.model.methodLabel
import tech.acab.app.model.sourceLabel

/** R19 (review P2-5): the Log row subtitle of a NAMED row leads with DeviceType.inlineLabel
 *  ("ALPR camera", "body cam"), the lowercase-first form every row uses, never `label`, whose
 *  Title Case ("ALPR Camera", "Body Camera") sat beside "Network camera" in one list. A nameless
 *  row keeps source · method. TWIN: iOS DetectionRowSubtitleTests (DetectionRow.subtitle(for:)). */
class LogRowSubtitleTest {
    private fun row(type: DeviceType, name: String?) = Detection.fromJson(
        JSONObject().put("t", type.raw).put("meth", 1).put("c", 75)
            .put("mac", "aa:bb:cc:dd:ee:01").put("rssi", -60).putOpt("name", name)
            .put("new", true))

    /** FAILS IF the named branch goes back to `label` ("ALPR Camera · ...", "Body Camera · ..."). */
    @Test
    fun aNamedRowLeadsWithTheInlineLabel() {
        val alpr = row(DeviceType.FLOCK_CAMERA, "Flock Falcon 01")
        val body = row(DeviceType.BODY_CAM, "X6A12345")
        assertTrue(alpr.hasName)
        assertEquals("${alpr.type.inlineLabel} · ${alpr.methodLabel}", detectionRowSubtitle(alpr))
        assertEquals("${body.type.inlineLabel} · ${body.methodLabel}", detectionRowSubtitle(body))
        assertEquals("ALPR camera", alpr.type.inlineLabel)
        assertEquals("body cam", body.type.inlineLabel)
        // The Title Case export word never leads a row.
        assertFalse(detectionRowSubtitle(alpr).startsWith(alpr.type.label))
        assertFalse(detectionRowSubtitle(body).startsWith(body.type.label))
    }

    /** A nameless row has nothing but the category in its title, so the subtitle says where and
     *  how it was heard instead of repeating the category. */
    @Test
    fun aNamelessRowKeepsSourceAndMethod() {
        val d = row(DeviceType.NETWORK_CAMERA, null)
        assertFalse(d.hasName)
        assertEquals("${d.sourceLabel} · ${d.methodLabel}", detectionRowSubtitle(d))
    }

    /** FAILS IF a Log row prints a derived time as a measured one, or a time it does not have.
     *  iOS twin: TimeBasisClockTests.testLogRowTimeSaysHowGoodItIs. */
    @Test
    fun theRowTimeSaysHowGoodItIs() {
        val now = System.currentTimeMillis()
        val clock = instantText(now)
        val recon = TimeBasis.Reconstructed(now, 2)
        assertEquals("last seen $clock", logRowTime(now, offline = false, basis = null))
        assertEquals("heard live after a replay", "last seen $clock",
            logRowTime(now, offline = false, basis = TimeBasis.Reconstructed(now - 60_000L, 2)))
        assertEquals("saved by an app that kept no last-seen: this is the replayed first-seen",
            "last seen ~$clock", logRowTime(now, offline = false, basis = recon))
        assertEquals("last seen ~$clock", logRowTime(now, offline = true, basis = recon))
        // The basis is first-seen's. A clock time on an offline row is the board's whatever it says.
        for (first in listOf(null, TimeBasis.Exact, TimeBasis.Unknown, TimeBasis.Bracketed(null, now)))
            assertEquals("first seen: $first", "last seen ~$clock", logRowTime(now, offline = true, basis = first))
        assertEquals("last seen before ${bracketTimeText(now)}",
            logRowTime(1_000L, offline = true, basis = TimeBasis.Bracketed(null, now)))
        assertEquals("heard live since, so first-seen's range would be false", APPROX_TIME,
            logRowTime(1_000L, offline = false, basis = TimeBasis.Bracketed(null, now)))
        assertEquals(APPROX_TIME, logRowTime(1_000L, offline = true, basis = TimeBasis.Unknown))
        assertEquals("an ordering stamp is not a time", APPROX_TIME, logRowTime(1_000L, offline = true, basis = null))
        assertNull(logRowTime(null, offline = false, basis = null))
    }

    /** FAILS IF the word above a row (RECON, RANGE, NO TIME) is worked out from its first sighting
     *  while the line below prints the last one. LogListRow's call is not driven. */
    @Test
    fun theTimeWordIsAboutTheTimeTheRowPrints() {
        val now = System.currentTimeMillis()
        fun word(stamp: Long?, offline: Boolean, first: TimeBasis?) =
            logRowOverline(offline = false, muted = false, basis = logRowTimeBasis(stamp, offline, first))
        val range = TimeBasis.Bracketed(null, now)
        for (first in listOf(null, range, TimeBasis.Unknown, TimeBasis.Reconstructed(now - 60_000L, 2)))
            assertNull("heard live, first seen: $first", word(now, offline = false, first))
        assertEquals("RECON", word(now, offline = false, TimeBasis.Reconstructed(now, 2)))
        for (first in listOf(null, range, TimeBasis.Unknown, TimeBasis.Reconstructed(now - 60_000L, 2)))
            assertEquals("replayed with a clock, first seen: $first", "RECON", word(now, offline = true, first))
        assertEquals("RANGE", word(1_000L, offline = true, range))
        assertEquals("NO TIME", word(1_000L, offline = true, TimeBasis.Unknown))
        assertEquals("NO TIME", word(1_000L, offline = false, range))
        assertNull(word(null, offline = false, null))
    }
}
