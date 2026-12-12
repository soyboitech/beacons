package tech.acab.app.ui

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

/** Why the camera layer is drawing nothing (alprHintText). The case that shipped wrong: downtown
 *  Atlanta holds more than the 500 cameras one view draws at a zoom well inside the floor, so the
 *  map drew none and said nothing. TWIN: iOS ALPRDatasetTests.testAlprHintText. */
class AlprHintTextTest {
    private fun hint(noData: Boolean = false, notPublished: Boolean = false,
                     zoomedOut: Boolean = false, overCap: Boolean = false) =
        alprHintText(noData, notPublished, zoomedOut, overCap)

    @Test
    fun everyReasonForAnEmptyLayerIsNamed() {
        assertNull(hint())
        assertEquals("zoom in to see mapped cameras", hint(zoomedOut = true))
        assertEquals("zoom in to see mapped cameras", hint(overCap = true))
        // Zooming in cannot help while there is no data.
        assertEquals("couldn't load camera data · check your connection", hint(noData = true, zoomedOut = true))
        assertEquals("camera data not published yet · try again later", hint(noData = true, notPublished = true))
    }
}
