package tech.acab.app.ble

import android.content.SharedPreferences
import kotlinx.coroutines.flow.MutableStateFlow
import org.junit.After
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Before
import org.junit.Test
import java.io.InputStream
import java.io.OutputStream
import java.lang.reflect.InvocationTargetException
import java.lang.reflect.Proxy
import java.security.Key
import java.security.KeyStoreSpi
import java.security.NoSuchAlgorithmException
import java.security.Provider
import java.security.Security
import java.security.cert.Certificate
import java.util.Date
import javax.crypto.AEADBadTagException
import javax.crypto.spec.SecretKeySpec

/** Runs the manager's own gcmSeal and gcmOpen against a fake AndroidKeyStore. The manager is
 *  allocated without its constructor, like SampleTourRadioTest's. The fake has no KeyGenerator, so an
 *  attempt to create a key shows as a NoSuchAlgorithmException. */
class KeystoreSealTest {
    private val unsafe = Class.forName("sun.misc.Unsafe")
    private val manager = unsafe.getMethod("allocateInstance", Class::class.java).invoke(
        unsafe.getDeclaredField("theUnsafe").apply { isAccessible = true }.get(null),
        AcabBleManager::class.java,
    ) as AcabBleManager

    private val key = SecretKeySpec(ByteArray(16) { 1 }, "AES")
    private var bufKey: String? = "00:00"
    private var ignored: String? = null
    private var lookups = 0
    private var lookup: () -> Key? = { key }

    private val provider = object : Provider("AndroidKeyStore", 1.0, "fake") {
        init {
            putService(object : Service(this, "KeyStore", "AndroidKeyStore", "fake", null, null) {
                override fun newInstance(constructorParameter: Any?): Any = FakeKeyStore()
            })
        }
    }

    @Before fun installFake() {
        Security.addProvider(provider)
        val prefs = Proxy.newProxyInstance(javaClass.classLoader, arrayOf(SharedPreferences::class.java)) {
                _, _, args -> when (args[0]) { "bufKey" -> bufKey; "ignored" -> ignored; else -> null }
        }
        set("prefs", prefs)
    }

    private fun set(field: String, value: Any) =
        AcabBleManager::class.java.getDeclaredField(field).apply { isAccessible = true }.set(manager, value)

    @After fun removeFake() = Security.removeProvider(provider.name)

    private fun call(name: String, arg: Any): Any = try {
        AcabBleManager::class.java.getDeclaredMethod(name, arg.javaClass)
            .apply { isAccessible = true }.invoke(manager, arg)
    } catch (e: InvocationTargetException) { throw e.targetException }

    private fun seal(plain: ByteArray) = call("gcmSeal", plain) as String
    private fun open(sealed: String) = call("gcmOpen", sealed) as ByteArray

    @Test fun `a missing key is never replaced while sealed data is on the phone`() {
        lookup = { null }
        val missing = "the Keystore key is missing"
        assertEquals(missing, runCatching { seal(byteArrayOf(1)) }.exceptionOrNull()?.message)
        assertEquals(missing, runCatching { open("00:00") }.exceptionOrNull()?.message)

        bufKey = null
        val firstInstall = runCatching { seal(byteArrayOf(1)) }.exceptionOrNull()
        assertTrue("a first install creates its key", firstInstall is NoSuchAlgorithmException)
    }

    @Test fun `an open survives one failed lookup but does not repeat a wrong key`() {
        val sealed = seal(byteArrayOf(1, 2, 3))

        lookups = 0
        lookup = { if (lookups == 1) error("keystore restarting") else key }
        assertArrayEquals(byteArrayOf(1, 2, 3), open(sealed))

        lookups = 0
        lookup = { SecretKeySpec(ByteArray(16) { 2 }, "AES") }
        assertTrue(runCatching { open(sealed) }.exceptionOrNull() is AEADBadTagException)
        assertEquals(1, lookups)
    }

    @Test fun `mutes survive a keystore that is down for longer than one open retries`() {
        ignored = seal("""[{"mac":"AA:BB:CC:00:11:22","label":"muted"}]""".encodeToByteArray())
        val shown = MutableStateFlow(emptyList<IgnoredDevice>())
        val gate = ManagedListLoadGate()
        set("_ignored", shown)
        set("_watched", MutableStateFlow(emptyList<WatchedDevice>()))
        set("managedListEdits", ManagedListEditSerializer())
        set("managedListLoadGate", gate)

        lookups = 0
        lookup = { if (lookups <= 3) error("keystore restarting") else key }
        AcabBleManager::class.java.getDeclaredMethod("restoreManagedLists", Long::class.java)
            .apply { isAccessible = true }.invoke(manager, gate.beginLoad())
        assertEquals(listOf("aa:bb:cc:00:11:22"), shown.value.map { it.mac })
    }

    private inner class FakeKeyStore : KeyStoreSpi() {
        override fun engineLoad(stream: InputStream?, password: CharArray?) = Unit
        override fun engineGetKey(alias: String?, password: CharArray?): Key? { lookups++; return lookup() }
        override fun engineContainsAlias(alias: String?) = false
        override fun engineIsKeyEntry(alias: String?) = false
        override fun engineIsCertificateEntry(alias: String?) = false
        override fun engineSize() = 0
        override fun engineAliases(): java.util.Enumeration<String>? = null
        override fun engineGetCertificateChain(alias: String?): Array<Certificate>? = null
        override fun engineGetCertificate(alias: String?): Certificate? = null
        override fun engineGetCertificateAlias(cert: Certificate?): String? = null
        override fun engineGetCreationDate(alias: String?): Date? = null
        override fun engineSetKeyEntry(a: String?, k: Key?, p: CharArray?, c: Array<Certificate>?) = Unit
        override fun engineSetKeyEntry(a: String?, k: ByteArray?, c: Array<Certificate>?) = Unit
        override fun engineSetCertificateEntry(alias: String?, cert: Certificate?) = Unit
        override fun engineDeleteEntry(alias: String?) = Unit
        override fun engineStore(stream: OutputStream?, password: CharArray?) = Unit
    }
}
