package tech.acab.app.model

import org.json.JSONObject
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test
import tech.acab.app.ble.detectionToJson
import tech.acab.app.ui.LogSearchIndex
import tech.acab.app.ui.PreparedLogQuery
import tech.acab.app.ui.detectionRowSubtitle

/** What a Desert row is called (DesertLabel.kt) and where the label shows. The case list is the same
 *  one iOS DesertLabelTests runs. Names are made up in the shapes the drive logs held. */
class DesertLabelTest {
    private class Case(val kind: Int?, val name: String?, val cid: Int?, val want: String?)

    @After fun clearNames() = DeviceNames.rebuild(emptyList(), emptyList())

    @Test
    fun labels() {
        val cases = listOf(
            Case(null, "myChevrolet", null, "Likely car"),
            Case(null, "DIRECT-ab-myCadillac 1234", null, "Likely car"),
            Case(null, "My VW 0000", null, "Likely car"),
            Case(null, "GMC0000", null, "Likely car"),
            Case(null, "DIRECT-BMW 00000", null, "Likely car"),
            Case(null, "TOYOTA C-HR-2.4g_000000", null, "Likely car"),
            Case(null, "Mazda_0000000000aa_SPL", null, "Likely car"),
            Case(null, "OBDII", null, "Likely car"),
            Case(null, "Tesla Guest", null, null),
            Case(null, "Audi Guest", null, null),
            Case(null, "BMW Customer Wi-Fi", null, null),
            Case(null, "Mazda_Service", null, null),
            Case(null, "Audio", null, null),
            Case(null, "LAPD-HOTSPOT", null, null),
            Case(null, "Abyss Watchers", null, null),
            Case(null, "STARLINK", null, "Likely Starlink"),
            Case(null, "BlackVue770X-000000", null, "Likely dashcam"),
            Case(null, "Sam’s iPhone", null, "Likely phone"),
            Case(null, "Galaxy Tab A7 Lite", null, "Likely tablet"),
            Case(null, "Galaxy Watch6 (0000)", null, "Likely watch or fitness band"),
            Case(null, "JBL Charge 5", null, "Likely speaker or headphones"),
            Case(null, "Charge 6", null, "Likely watch or fitness band"),
            Case(null, null, 76, "Likely Apple device"),
            Case(3, null, 76, "Apple device"),
            Case(1, null, 76, "Likely Tesla"),
            Case(5, null, 76, "Bluetooth beacon"),
            Case(99, null, 76, "Likely Apple device"),
            Case(9, "HomeNet", null, "Wi-Fi network"),
            Case(9, "myGMC", null, "Likely car"),
            Case(10, "myGMC", null, "Looking for Wi-Fi"),
            Case(6, "", null, "Likely Android device"),
            Case(null, "HomeNet", null, null),
            Case(null, null, null, null),
        )
        for (c in cases) assertEquals("kind ${c.kind}, name ${c.name}, cid ${c.cid}",
            c.want, DesertLabel.label(c.kind, c.name, c.cid))
    }

    private fun row(vararg extra: Pair<String, Any>, type: DeviceType = DeviceType.NEARBY_DEVICE) =
        Detection.fromJson(JSONObject().put("t", type.raw).put("s", 1).put("meth", 1).put("c", 0)
            .put("mac", "aa:bb:cc:dd:ee:77").put("rssi", -60).put("n", 1)
            .apply { extra.forEach { (k, v) -> put(k, v) } })

    /** The label leads, the broadcast name moves to the subtitle, and the export value (displayName)
     *  does not move. FAILS IF a label reaches displayName, which is what CSV and GPX write. */
    @Test
    fun aLabelledRowLeadsWithTheLabel() {
        val car = row("name" to "myGMC")
        assertEquals("Likely car", car.titleName)
        assertEquals("myGMC", car.displayName)
        assertEquals("myGMC · ${car.methodLabel}", detectionRowSubtitle(car))
        val named = row("name" to "HomeNet")
        assertEquals("HomeNet", named.titleName)
        assertEquals("ambient device · ${named.methodLabel}", detectionRowSubtitle(named))
        val bare = row()
        assertEquals("Unidentified device", bare.titleName)
        assertEquals("Nearby Device", bare.displayName)
        assertNull(row("name" to "myGMC", "k" to 1, type = DeviceType.TRACKER).desertLabel)
    }

    @Test
    fun theUsersOwnNameOutranksTheLabel() {
        val car = row("name" to "myGMC")
        DeviceNames.rebuild(listOf(car.mac to "camp truck"), emptyList())
        assertEquals("camp truck", car.titleName)
        assertEquals("Likely car · ${car.methodLabel}", detectionRowSubtitle(car))
    }

    /** A mute or a watch files the row under its own displayName. That is not the user's name. */
    @Test
    fun mutingOrWatchingKeepsTheLabel() {
        for ((d, label) in listOf(row("k" to 1) to "Likely Tesla", row("name" to "myGMC") to "Likely car")) {
            DeviceNames.rebuild(listOf(d.mac to d.displayName), emptyList())
            assertEquals(label, d.titleName)
        }
    }

    /** The code survives the on-disk checkpoint, and setting it later (live ingest carries a known
     *  one over a frame without it) moves the label with it. */
    @Test
    fun theCodeRoundTripsAndDrivesTheLabel() {
        val back = Detection.fromJson(detectionToJson(row("k" to 1, "cid" to 0x4C)))
        assertEquals(1, back.desertKind)
        assertEquals("Likely Tesla", back.titleName)
        val later = row("cid" to 0x4C)
        assertEquals("Likely Apple device", later.titleName)
        assertEquals("Likely Tesla", later.copy(desertKind = 1).titleName)
    }

    @Test
    fun searchFindsTheWordsOnScreen() {
        val index = LogSearchIndex()
        assertTrue(PreparedLogQuery("tesla").matches(row("k" to 1), index))
        // Same id, new label: the cached haystack must not answer for the old one.
        assertFalse(PreparedLogQuery("tesla").matches(row("k" to 3), index))
        assertTrue(PreparedLogQuery("unidentified").matches(row(), index))
    }
}
