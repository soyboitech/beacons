package tech.acab.app.net

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

/** Which release notes a board is shown ([FirmwareManifestData.whatsNew]), and that a bad
 *  "changes" list never costs the app the manifest around it. TWIN: the "what's new" tests in iOS
 *  OtaVersionGateTests.swift. */
class FirmwareChangesTest {

    /** The shape of web/changelog.json on 2026-12-14. A copy, so editing the notes never breaks
     *  this test; release_tools.py validates the real file. */
    private val published = """[
        {"version":"2.3.0","notes":[
            {"text":"low battery sounds","builds":["beacon board rev-B"]},
            {"text":"battery percentage","builds":["beacon board rev-B"]},
            {"text":"iPhone connections"},
            {"text":"find","builds":["beacon board","beacon board rev-B","ACAB-ouispy","beacon c5","beacon c5 devkitc"]},
            {"text":"Desert mode"}]},
        {"version":"2.2.5","notes":[{"text":"mute"}]},
        {"version":"2.2.4","notes":[{"text":"finder"},{"text":"body cams"}]},
        {"version":"2.2.3","notes":[
            {"text":"power sounds","builds":["beacon board rev-B"]},
            {"text":"startup sound","builds":["beacon board","ACAB-ouispy","beacon c5","beacon c5 devkitc"]}]}
    ]"""

    /** A manifest listing every [builds] label at its version, with [changes] as raw JSON (null
     *  leaves the key out, as the manifests published before the notes do). */
    private fun manifest(changes: String?, vararg builds: Pair<String, String>): FirmwareManifestData {
        val entries = builds.joinToString { (label, version) -> """"$label":{"version":"$version","ota":true}""" }
        val tail = changes?.let { ""","changes":$it""" }.orEmpty()
        return FirmwareManifest.parse("""{"schema":1,"updated":"","builds":{$entries}$tail}""")
    }

    /** version to number of notes, in the order shown. */
    private fun shown(changes: String?, label: String, listed: String, installed: String?, compatible: Boolean = true) =
        manifest(changes, label to listed).whatsNew(label, installed, compatible)
            .map { it.version to it.notes.size }

    @Test
    fun `a board behind sees every release it would gain, newest first`() {
        assertEquals(listOf("2.3.0" to 3), shown(published, "beacon board", "2.3.0", "2.2.5"))
        assertEquals(listOf("2.3.0" to 3, "2.2.5" to 1, "2.2.4" to 2),
            shown(published, "beacon board", "2.3.0", "2.2.3"))
    }

    @Test
    fun `a held-back build never sees notes past its listed version`() {
        assertEquals(listOf("2.2.3" to 1), shown(published, "ACAB-ouispy", "2.2.3", "2.2.2"))
        assertEquals(listOf("2.2.3" to 1), shown(published, "ACAB-ouispy", "2.2.3", "2.2.3"))
    }

    @Test
    fun `notes are filtered to the board's own label, and an emptied release is dropped`() {
        assertEquals(listOf("2.3.0" to 5), shown(published, "beacon board rev-B", "2.3.0", "2.2.5"))
        assertEquals(listOf("2.3.0" to 2, "2.2.5" to 1, "2.2.4" to 2),
            shown(published, "mesh-detect-ACAB", "2.3.0", "2.2.2"))
        assertTrue(shown(published, "mesh-detect-ACAB", "2.2.3", "2.2.2").isEmpty())
    }

    @Test
    fun `an up to date board sees only its own release`() {
        assertEquals(listOf("2.3.0" to 3), shown(published, "beacon board", "2.3.0", "2.3.0"))
        assertEquals(listOf("2.2.5" to 1), shown(published, "beacon board", "2.2.5", "2.2.5"))
        // A suffix is the same firmware, as it is to the update offer.
        assertEquals(listOf("2.3.0" to 3), shown(published, "beacon board", "2.3.0", "2.3.0-rc1"))
    }

    @Test
    fun `nothing is shown for a board the notes cannot be matched to`() {
        assertTrue("no status yet", shown(published, "beacon board", "2.3.0", null).isEmpty())
        assertTrue("unreadable version", shown(published, "beacon board", "2.3.0", "ESP32").isEmpty())
        assertTrue("newer than listed", shown(published, "beacon board", "2.2.5", "2.3.0").isEmpty())
        assertTrue("model mismatch", shown(published, "beacon board", "2.3.0", "2.2.5", compatible = false).isEmpty())
        val other = manifest(published, "beacon board" to "2.3.0")
        assertTrue("unlisted", other.whatsNew("beacon c5", "2.2.5", true).isEmpty())
        assertTrue("no label", other.whatsNew(null, "2.2.5", true).isEmpty())
    }

    @Test
    fun `versions compare as numbers, not as text`() {
        val changes = """[{"version":"2.10.0","notes":[{"text":"a"}]},{"version":"2.9.0","notes":[{"text":"b"}]}]"""
        assertEquals(listOf("2.10.0" to 1), shown(changes, "beacon board", "2.10.0", "2.9.0"))
        assertEquals(listOf("2.9.0" to 1), shown(changes, "beacon board", "2.9.0", "2.8.0"))
    }

    @Test
    fun `a missing or mistyped list leaves the manifest working with no notes`() {
        for (changes in listOf(null, "null", "7", "true", "\"2.3.0\"", "{}", "[]", "[null,1,\"x\",[]]")) {
            val parsed = manifest(changes, "beacon board" to "2.3.0")
            assertEquals("$changes", "2.3.0", parsed.build("beacon board")?.version)
            assertTrue("$changes", parsed.whatsNew("beacon board", "2.2.5", true).isEmpty())
        }
        assertTrue(FirmwareManifest.FALLBACK.changes.isEmpty())
    }

    @Test
    fun `bad entries are skipped and good ones kept`() {
        val changes = """[
            {"notes":[{"text":"no version"}]},
            {"version":2.3,"notes":[{"text":"number version"}]},
            {"version":"soon","notes":[{"text":"unreadable version"}]},
            {"version":"2.2.9"},
            {"version":"2.2.8","notes":"text"},
            {"version":"2.3.0","notes":[null,"x",{},{"text":null},{"text":5},{"text":"  "},
                {"text":"bad builds","builds":"beacon board"},{"text":"null builds","builds":null},
                {"text":"other board","builds":["beacon c5"]},{"text":"no board","builds":[]},
                {"text":" good ","builds":[null,3,"beacon board"]},{"text":"<b>plain</b>"}]}
        ]"""
        val shown = manifest(changes, "beacon board" to "2.3.0").whatsNew("beacon board", "2.2.5", true)
        assertEquals(listOf("2.3.0"), shown.map { it.version })
        assertEquals(listOf("good", "<b>plain</b>"), shown.single().notes.map { it.text })
    }

    @Test
    fun `what is shown is capped after the label filter`() {
        val notes = (1..15).joinToString { """{"text":"other","builds":["beacon c5"]}""" } + "," +
            (1..15).joinToString { """{"text":"${"x".repeat(400)}"}""" }
        val changes = (30 downTo 1).joinToString(prefix = "[", postfix = "]") { """{"version":"2.3.$it","notes":[$notes]}""" }
        val shown = manifest(changes, "beacon board" to "2.3.30").whatsNew("beacon board", "2.2.5", true)
        assertEquals((30 downTo 21).map { "2.3.$it" }, shown.map { it.version })
        assertTrue(shown.all { it.notes.size == 12 && it.notes.all { note -> note.text.length == 300 } })
    }
}
