package tech.acab.app.ble

import android.bluetooth.BluetoothGatt
import android.bluetooth.BluetoothGattCallback
import android.bluetooth.BluetoothProfile
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Assert.assertSame
import org.junit.Test

/** Runs the manager's own link handlers. The manager is allocated without its constructor, like
 *  SampleTourRadioTest's. */
class GattLinkTest {
    private val unsafe = Class.forName("sun.misc.Unsafe")
    private val theUnsafe = unsafe.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null)
    private fun allocate(type: Class<*>): Any? =
        unsafe.getMethod("allocateInstance", Class::class.java).invoke(theUnsafe, type)

    private val manager = allocate(AcabBleManager::class.java) as AcabBleManager
    private val gatt = allocate(BluetoothGatt::class.java) as BluetoothGatt
    private val state = MutableStateFlow(ConnState.CONNECTING)
    private val hint = MutableStateFlow<ConnectHint?>(null)
    private val queue = java.util.ArrayDeque<Any>()

    private fun field(name: String) =
        AcabBleManager::class.java.getDeclaredField(name).apply { isAccessible = true }

    private fun run(handler: String, vararg args: Any) = AcabBleManager::class.java.declaredMethods
        .single { it.name == handler }.apply { isAccessible = true }.invoke(manager, *args)

    /** One of the manager's compiled inner classes. A wrong name or constructor throws. */
    private fun inner(name: String, vararg args: Any?): Any =
        Class.forName("tech.acab.app.ble.AcabBleManager\$$name").declaredConstructors.single()
            .apply { isAccessible = true }.newInstance(manager, *args)

    /** Android ends a pending write with an error BEFORE it reports that the radio lost the link. The
     *  two handlers that see the error must leave the auto-reconnect inputs of onConnectionStateChange
     *  alone, so the status that follows still decides (autoReconnectsAfterDrop). */
    private fun assertStatusStillDecides(expectedHint: ConnectHint) {
        assertEquals("the hint says why, if the link stays down", expectedHint, hint.value)
        assertEquals(false, field("userInitiatedDisconnect").get(manager))
        assertEquals(true, field("secureReadyArmed").get(manager))
        assertEquals(ConnState.CONNECTING, state.value)
    }

    init {
        field("gatt").set(manager, gatt)
        field("_state").set(manager, state)
        field("_connectHint").set(manager, hint)
        field("_targetKind").set(manager, MutableStateFlow<BoardKind?>(null))
        field("gattQueue").set(manager, queue)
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

    @Test
    fun `a new link does not wait for a write the last one left in flight`() {
        field("alertModeLock").set(manager, Any())
        field("gattBusy").set(manager, true)
        queue.add(Any())
        val callback = inner("gattCb\$1") as BluetoothGattCallback
        // Stops at bondAttemptGeneration, which is unset: a teardown after it would free the queue too.
        runCatching { callback.onConnectionStateChange(gatt, 0, BluetoothProfile.STATE_CONNECTED) }
        assertEquals("the callback got as far as pairing", ConnState.BONDING, state.value)
        assertEquals(false, field("gattBusy").get(manager))
        assertEquals(0, queue.size)
    }

    @Test
    fun `the reconnect after an update does not close a link that is up`() {
        // One pass of reconnectAfterOta's loop: the block it runs on the main thread, which a JVM
        // test does not have. secureReadyArmed says that the link is in its handshake.
        field("_deviceName").set(manager, MutableStateFlow<String?>("beacon"))
        val pass = inner("reconnectAfterOta\$1\$1", kotlin.jvm.internal.Ref.BooleanRef(), null, null)
        pass.javaClass.getMethod("invokeSuspend", Any::class.java)
            .apply { isAccessible = true }.invoke(pass, Unit)
        assertSame(gatt, field("gatt").get(manager))
    }
}
