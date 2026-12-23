package tech.acab.app.ble

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AssociationDeclinedTest {
    @Test
    fun dontAllowIsTheUsersNo() {
        for (sdk in 33..36) assertTrue("API $sdk", associationDeclined(resultCode = 1, sdk = sdk))
        for (sdk in 31..32) assertTrue("API $sdk", associationDeclined(resultCode = 0, sdk = sdk))
    }

    /** FAILS IF a dialog nobody answered (0: Back, 2: nothing found in time, 3 and 4: Android's own
     *  errors) is stored as a "no", which would never ask that user again. */
    @Test
    fun aDialogClosedWithoutAnAnswerIsNot() {
        for (sdk in 33..36) for (code in listOf(0, 2, 3, 4)) {
            assertFalse("API $sdk code $code", associationDeclined(code, sdk))
        }
    }
}
