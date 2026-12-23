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
import java.security.SecureRandom
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec
import javax.crypto.spec.SecretKeySpec

/** Separate authentication-bound HMAC key. Never reads wallet signing secrets. */
class ReceiveAddressChannel(private val activity: FlutterFragmentActivity, messenger: BinaryMessenger) {
    companion object {
        private const val ALIAS = "com.huaxin.wallet.receive-address.wrap.v1"
        const val REQUEST_AUTH = 7815
        private val AAD = "qwold-receive-address-v1".toByteArray()
    }
    private val channel = MethodChannel(messenger, "com.huaxin.wallet.qwold/receive_address")
    private val directory = File(activity.noBackupFilesDir, "receive_address_v1").apply { mkdirs() }
    private val keyFile = File(directory, "key")
    private var authorizedUntil = 0L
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
                "mac" -> {
                    val data = requireNotNull(call.argument<ByteArray>("data"))
                    require(data.size <= 2_000_000)
                    require(android.os.SystemClock.elapsedRealtime() < authorizedUntil) { "Receive address session expired" }
                    val bytes = requireNotNull(sessionKey) { "Receive addresses locked" }
                    val mac = javax.crypto.Mac.getInstance("HmacSHA256")
                    mac.init(SecretKeySpec(bytes, "HmacSHA256"))
                    result.success(mac.doFinal(data))
                }
                else -> result.notImplemented()
            }
        } catch (error: Exception) { result.error("RECEIVE_ADDRESS_STORAGE", "Receive address could not be opened or saved.", null) }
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
    private fun seal(data: ByteArray, key: SecretKey): ByteArray {
        val cipher = cipher()
        cipher.init(Cipher.ENCRYPT_MODE, key)
        cipher.updateAAD(AAD)
        return cipher.iv + cipher.doFinal(data)
    }
    private fun open(data: ByteArray, key: SecretKey): ByteArray {
        require(data.size >= 28)
        val cipher = cipher()
        cipher.init(Cipher.DECRYPT_MODE, key, GCMParameterSpec(128, data.copyOfRange(0, 12)))
        cipher.updateAAD(AAD)
        return cipher.doFinal(data.copyOfRange(12, data.size))
    }
    private fun wrappingKey(): SecretKey {
        val store = KeyStore.getInstance("AndroidKeyStore").apply { load(null) }
        (store.getKey(ALIAS, null) as? SecretKey)?.let { return it }
        require(readFile(keyFile) == null) { "Wrapping key unavailable" }
        val builder = KeyGenParameterSpec.Builder(ALIAS, KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT)
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM).setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256).setUserAuthenticationRequired(true)
        if (Build.VERSION.SDK_INT >= 30) {
            builder.setUserAuthenticationParameters(30, KeyProperties.AUTH_BIOMETRIC_STRONG or KeyProperties.AUTH_DEVICE_CREDENTIAL)
        } else {
            @Suppress("DEPRECATION")
            builder.setUserAuthenticationValidityDurationSeconds(30)
        }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, "AndroidKeyStore")
        generator.init(builder.build())
        return generator.generateKey()
    }
    private fun authenticate(reason: String, result: MethodChannel.Result) {
        if (pending != null) { result.error("RECEIVE_ADDRESS_BUSY", "Authentication already active", null); return }
        // Provision before authentication so the auth token can authorize it.
        try { wrappingKey() } catch (_: Exception) { result.error("RECEIVE_ADDRESS_KEY", "Set up device security or restore wallet protection", null); return }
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
                else {
                    @Suppress("DEPRECATION")
                    activity.startActivityForResult(intent, REQUEST_AUTH)
                }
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
        try {
            val key = wrappingKey()
            val wrapped = readFile(keyFile)
            val bytes = if (wrapped != null) open(wrapped, key) else {
                ByteArray(32).also { SecureRandom().nextBytes(it); atomicWrite(keyFile, seal(it, key)) }
            }
            require(bytes.size == 32)
            sessionKey?.fill(0)
            sessionKey = bytes
            authorizedUntil = android.os.SystemClock.elapsedRealtime() + 60_000L
            result.success(true)
        } catch (_: Exception) { sessionKey?.fill(0); sessionKey = null; result.error("RECEIVE_ADDRESS_KEY", "Receive address key unavailable", null) }
    }
    fun endSession() {
        generation++
        authorizedUntil = 0L
        sessionKey?.fill(0)
        sessionKey = null
        cancellation?.cancel()
    }
    fun deviceLocked() { endSession(); channel.invokeMethod("deviceLocked", null) }
    fun detach() { endSession(); channel.setMethodCallHandler(null) }
}
