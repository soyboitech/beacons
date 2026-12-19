package tech.acab.app.ble

import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.Assert.assertEquals
import org.junit.Test

/** Runs the manager's own radio handlers during the sample tour. The manager needs a Context, so it
 *  is allocated without its constructor and holds only the two flows below: a handler that goes
 *  past the tour guard reaches an unset field and throws. */
class SampleTourRadioTest {
    private val unsafe = Class.forName("sun.misc.Unsafe")
    private val manager = unsafe.getMethod("allocateInstance", Class::class.java).invoke(
        unsafe.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null),
        AcabBleManager::class.java,
    ) as AcabBleManager

    private fun set(field: String, value: Any) = AcabBleManager::class.java.getDeclaredField(field)
        .apply { isAccessible = true }.set(manager, value)

    private fun run(handler: String) = AcabBleManager::class.java.getDeclaredMethod(handler)
        .apply { isAccessible = true }.invoke(manager)

    @Test
    fun `a Bluetooth change during the tour neither ends it nor opens the scan screen`() {
        val state = MutableStateFlow(ConnState.READY)
        set("_state", state)
        set("_demoMode", MutableStateFlow(true))

        run("onRadioOff")
        assertEquals(ConnState.READY, state.value)
        run("onRadioOn")
        assertEquals(ConnState.READY, state.value)
    }
}
