package app.funput.funput.ocp
import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.Base64
import java.security.KeyStore
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

internal class OcpTrust(context: Context) {
    private val prefs = context.getSharedPreferences("ocp_lan_trust", Context.MODE_PRIVATE)
    private val alias = "ocp.lan.v3"
    data class Peer(val ip: String, val secret: ByteArray)
    private fun key(create: Boolean): SecretKey {
        val ks = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (ks.getKey(alias, null) as? SecretKey)?.let { return it }
        require(create)
        return KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore").apply {
            init(KeyGenParameterSpec.Builder(alias, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE).setKeySize(256).build())
        }.generateKey()
    }
    fun save(ip: String, secret: ByteArray) {
        OcpWire.privateIp(ip); require(secret.size == 32)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.ENCRYPT_MODE, key(true)); c.updateAAD(ip.toByteArray(Charsets.UTF_8))
        check(prefs.edit().putString("ip", ip).putString("box",
            Base64.encodeToString(c.iv + c.doFinal(secret), Base64.NO_WRAP)).commit())
    }
    fun load(): Peer? {
        val ip = prefs.getString("ip", null) ?: return null
        val box = Base64.decode(prefs.getString("box", null) ?: return null, Base64.DEFAULT)
        require(box.size == 60); OcpWire.privateIp(ip)
        val c = Cipher.getInstance("AES/GCM/NoPadding")
        c.init(Cipher.DECRYPT_MODE, key(false), GCMParameterSpec(128, box.copyOfRange(0,12)))
        c.updateAAD(ip.toByteArray(Charsets.UTF_8))
        return Peer(ip,c.doFinal(box,12,box.size-12).also { require(it.size == 32) })
    }
    fun forget() {
        check(prefs.edit().clear().commit())
        KeyStore.getInstance("AndroidKeyStore").apply { load(null); deleteEntry(alias) }
    }
}
