package com.huaxin.wallet.android

import android.app.Activity
import android.app.KeyguardManager
import android.hardware.biometrics.BiometricManager
import android.hardware.biometrics.BiometricPrompt
import android.os.Build
import android.os.CancellationSignal
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Mac
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Separate installation-only vault; no wallet signing keys are touched. */
class AddressBookChannel(private val activity: FlutterFragmentActivity, messenger: BinaryMessenger) {
    companion object {
        private const val MAC_ALIAS = "com.huaxin.wallet.address-book.hmac.v2"
        private const val ALIAS = "com.huaxin.wallet.address-book.wrap.v1"
        const val REQUEST_AUTH = 7814
        private val AAD = "qwold-address-book-v1".toByteArray()
    }
    private val channel = MethodChannel(messenger, "com.huaxin.wallet.qwold/address_book")
    private val directory = File(activity.noBackupFilesDir, "address_book_v1").apply { mkdirs() }
    private val dataFile = File(directory, "entries")
    private val keyFile = File(directory, "key")
    private var migrationAuthorized = false
    private var sessionKey: ByteArray? = null
    private var pending: MethodChannel.Result? = null
    private var cancellation: CancellationSignal? = null
    private var generation = 0
    private var authGeneration = 0

    init { channel.setMethodCallHandler(::handle) }

    private fun handle(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "authenticate" -> authenticate(call.argument<String>("reason") ?: "Authenticate", result)
                "endSession" -> { endSession(); result.success(null) }
                "clear" -> {
                    // Erase only this vault, never wallet secrets or app policy.
                    atomicWrite(dataFile, encodeAuthenticated("{\"version\":1,\"entries\":[]}".toByteArray()))
                    AtomicFile(keyFile).delete()
                    require(!keyFile.exists() && !File(keyFile.path + ".bak").exists())
                    val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
                    store.deleteEntry(ALIAS)
                    endSession()
                    result.success(null)
                }
                "read" -> result.success(readVerified())
                "write" -> {
                    val data = requireNotNull(call.argument<ByteArray>("data"))
                    readVerified() // Never bless or overwrite an invalid existing document.
                    atomicWrite(dataFile, encodeAuthenticated(data))
                    result.success(null)
                }
                "migrateLegacy" -> {
                    require(migrationAuthorized) { "Authentication required" }
                    migrationAuthorized = false
                    val old = requireNotNull(readFile(dataFile))
                    require(old.first().toInt() == 0 && macKey(false) == null)
                    atomicWrite(dataFile, encodeAuthenticated(decode(old)))
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) { result.error(if (error is UnsignedLegacy) "ADDRESS_BOOK_LEGACY" else "ADDRESS_BOOK_STORAGE", "Address book could not be verified or saved.", null) }
    }

    private fun readFile(file: File): ByteArray? {
        val atomic = AtomicFile(file)
        if (!file.exists() && !File(file.path + ".bak").exists()) return null
        val bytes = atomic.readFully()
        require(bytes.isNotEmpty()) { "Empty vault file" }
        return bytes
    }
    private fun atomicWrite(file: File, bytes: ByteArray) {
        val atomic = AtomicFile(file)
        val output = atomic.startWrite()
        try { output.write(bytes); atomic.finishWrite(output) }
        catch (error: Exception) { atomic.failWrite(output); throw error }
    }
    private fun cipher() = Cipher.getInstance("AES/GCM/NoPadding")
    private fun open(data: ByteArray, key: SecretKey): ByteArray {
        require(data.size >= 28)
        val cipher = cipher()
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data.copyOfRange(0, 12)))
        cipher.updateAAD(AAD)
        return cipher.doFinal(data.copyOfRange(12, data.size))
    }
    private fun dataKey() = SecretKeySpec(requireNotNull(sessionKey) { "Address book locked" }, "AES")
    // Format: version byte (2), 32-byte HMAC, exact UTF-8 JSON bytes.
    // Authenticate the format and a domain separator as well as every data byte.
    private fun macKey(create: Boolean): SecretKey? {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(MAC_ALIAS, null) as? SecretKey)?.let { return it }
        if (!create) return null
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_HMAC_SHA256, "AndroidKeyStore")
        generator.init(KeyGenParameterSpec.Builder(MAC_ALIAS, KeyProperties.PURPOSE_SIGN or KeyProperties.PURPOSE_VERIFY)
            .setKeySize(256).build())
        return generator.generateKey()
    }
    private fun tag(data: ByteArray, key: SecretKey): ByteArray {
        val mac = Mac.getInstance("HmacSHA256")
        mac.init(key)
        mac.update(AAD)
        mac.update(byteArrayOf(2))
        return mac.doFinal(data)
    }
    private fun encodeAuthenticated(data: ByteArray): ByteArray =
        byteArrayOf(2) + tag(data, requireNotNull(macKey(true))) + data
    private class UnsignedLegacy : Exception()
    private fun readVerified(): ByteArray? {
        val encoded = readFile(dataFile) ?: run {
            require(macKey(false) == null) { "Address book missing" }
            return null
        }
        if (encoded.first().toInt() == 2) {
            require(encoded.size >= 33)
            val data = encoded.copyOfRange(33, encoded.size)
            require(MessageDigest.isEqual(encoded.copyOfRange(1, 33), tag(data, requireNotNull(macKey(false)))))
            return data
        }
        // Once a v2 key exists, never accept a downgraded unsigned/legacy file.
        require(macKey(false) == null) { "Address book format downgrade" }
        if (encoded.first().toInt() == 0) throw UnsignedLegacy()
        val data = decode(encoded) // Old GCM tag must verify before migration.
        atomicWrite(dataFile, encodeAuthenticated(data))
        return data
    }
    private fun decode(data: ByteArray): ByteArray = when (data.first().toInt()) {
        0 -> data.copyOfRange(1, data.size)
        1 -> open(data.copyOfRange(1, data.size), dataKey())
        else -> throw IllegalStateException("Invalid address book format")
    }
    private fun wrappingKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        throw IllegalStateException("Legacy wrapping key unavailable")
    }
    private fun authenticate(reason: String, result: MethodChannel.Result) {
        if (pending != null) { result.error("ADDRESS_BOOK_BUSY", "Authentication already active", null); return }
        // A damaged address book must never prevent unlocking the wallet itself.
        // Legacy keys are accessed only when an encrypted v1 file needs migration.
        pending = result
        authGeneration = generation
        try {
            if (Build.VERSION.SDK_INT >= 30) {
                val signal = CancellationSignal().also { cancellation = it }
                BiometricPrompt.Builder(activity).setTitle(reason)
                    .setAllowedAuthenticators(BiometricManager.Authenticators.BIOMETRIC_STRONG or BiometricManager.Authenticators.DEVICE_CREDENTIAL)
                    .build().authenticate(signal, activity.mainExecutor, object : BiometricPrompt.AuthenticationCallback() {
                        override fun onAuthenticationSucceeded(value: BiometricPrompt.AuthenticationResult) { finishAuthentication(true) }
                        override fun onAuthenticationError(code: Int, message: CharSequence) { finishAuthentication(false) }
                    })
            } else {
                // Older Android versions cannot combine strong biometrics and device
                // credentials consistently for auth-bound keys. Use system credentials.
                val manager = activity.getSystemService(KeyguardManager::class.java)
                @Suppress("DEPRECATION")
                val intent = manager.createConfirmDeviceCredentialIntent(reason, "")
                if (intent == null) finishAuthentication(false)
                else activity.startActivityForResult(intent, REQUEST_AUTH)
            }
        } catch (_: Exception) { finishAuthentication(false) }
    }
    fun onActivityResult(requestCode: Int, resultCode: Int): Boolean {
        if (requestCode != REQUEST_AUTH) return false
        finishAuthentication(resultCode == Activity.RESULT_OK)
        return true
    }
    private fun finishAuthentication(success: Boolean) {
        val result = pending ?: return
        pending = null
        cancellation = null
        if (!success || authGeneration != generation) { result.success(false); return }
        migrationAuthorized = true
        try {
            if (readFile(dataFile)?.first()?.toInt() != 1) { result.success(true); return }
            val key = wrappingKey()
            val bytes = open(requireNotNull(readFile(keyFile)), key)
            require(bytes.size == 32)
            sessionKey?.fill(0)
            sessionKey = bytes
            result.success(true)
        } catch (_: Exception) { sessionKey?.fill(0); sessionKey = null; result.success(true) }
    }
    fun endSession() {
        generation++
        migrationAuthorized = false
        sessionKey?.fill(0)
        sessionKey = null
        cancellation?.cancel()
    }
    fun detach() { endSession(); channel.setMethodCallHandler(null) }
}
