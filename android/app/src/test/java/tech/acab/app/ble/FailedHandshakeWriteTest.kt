package tech.acab.app.ble

import android.bluetooth.BluetoothGatt
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Test

/** Android ends a pending write with an error BEFORE it reports that the radio lost the link. The
 *  two handlers that see the error must leave the auto-reconnect inputs of onConnectionStateChange
 *  alone, so the status that follows still decides (autoReconnectsAfterDrop). The manager is
 *  allocated without its constructor, like SampleTourRadioTest's. */
class FailedHandshakeWriteTest {
    private val unsafe = Class.forName("sun.misc.Unsafe")
    private val theUnsafe = unsafe.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null)
    private fun allocate(type: Class<*>): Any? =
        unsafe.getMethod("allocateInstance", Class::class.java).invoke(theUnsafe, type)

    private val manager = allocate(AcabBleManager::class.java) as AcabBleManager
    private val gatt = allocate(BluetoothGatt::class.java) as BluetoothGatt
    private val state = MutableStateFlow(ConnState.CONNECTING)
    private val hint = MutableStateFlow<ConnectHint?>(null)

    private fun field(name: String) =
        AcabBleManager::class.java.getDeclaredField(name).apply { isAccessible = true }

    private fun run(handler: String, vararg args: Any) = AcabBleManager::class.java.declaredMethods
        .single { it.name == handler }.apply { isAccessible = true }.invoke(manager, *args)

    private fun assertStatusStillDecides(expectedHint: ConnectHint) {
        assertEquals("the hint says why, if the link stays down", expectedHint, hint.value)
        assertEquals(false, field("userInitiatedDisconnect").get(manager))
        assertEquals(true, field("secureReadyArmed").get(manager))
        assertEquals(ConnState.CONNECTING, state.value)
    }

    init {
        field("_state").set(manager, state)
        field("_connectHint").set(manager, hint)
        field("_targetKind").set(manager, MutableStateFlow<BoardKind?>(null))
        field("gattQueue").set(manager, java.util.ArrayDeque<Any>())
        field("secureReadyArmed").set(manager, true)
    }

    @Test
    fun `a failed handshake write leaves the reconnect to the disconnect status`() {
        run("failBufferHandshake", gatt, BufferHandshakeWrite.KEY)
        assertStatusStillDecides(secureSetupConnectHint(SecureSetupFailure.BUFFER_HANDSHAKE_FAILED))
    }

    @Test
    fun `a failed detections subscription leaves the reconnect to the disconnect status`() {
        run("onSubscribeFailed", gatt, AcabProfile.DETECTIONS, "status=133 after retry", false)
        assertStatusStillDecides(detectionsSubscribeFailedHint(missing = false, kind = null))
    }
}
