package com.huaxin.wallet.android

import android.content.Context
import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import android.util.AtomicFile
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.AEADBadTagException
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

class SecureStorageChannel(
    private val context: Context,
    messenger: BinaryMessenger,
) : MethodChannel.MethodCallHandler {
    companion object {
        private const val CHANNEL_NAME = "com.huaxin.wallet.qwold/secure_storage"
        private const val PROVIDER = "AndroidKeyStore"
        private const val TRANSFORMATION = "AES/GCM/NoPadding"
        private const val KEY_ALIAS = "com.huaxin.wallet.qwold.secrets.v1"
        private const val FORMAT_VERSION: Byte = 1
        private const val IV_LENGTH = 12
    }

    private val channel = MethodChannel(messenger, CHANNEL_NAME)
    private val storageDirectory = File(context.noBackupFilesDir, "secure_store_v1")

    init {
        storageDirectory.mkdirs()
        channel.setMethodCallHandler(this)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val key = call.argument<String>("key")
        if (key == null || !key.matches(Regex("^[A-Za-z0-9:._-]{1,160}$"))) {
            result.error("SECURE_STORAGE_INVALID_KEY", "Invalid secure storage key.", null)
            return
        }
        try {
            when (call.method) {
                "write" -> {
                    val value = call.argument<ByteArray>("value")
                    if (value == null) {
                        result.error("SECURE_STORAGE_INVALID_VALUE", "Value is missing.", null)
                    } else {
                        write(key, value)
                        result.success(null)
                    }
                }
                "read" -> result.success(read(key))
                "delete" -> {
                    entryFile(key).delete()
                    result.success(null)
                }
                "containsKey" -> result.success(entryFile(key).isFile)
                else -> result.notImplemented()
            }
        } catch (_: AEADBadTagException) {
            result.error("SECURE_STORAGE_CORRUPTED", "Encrypted data authentication failed.", null)
        } catch (error: Exception) {
            result.error("SECURE_STORAGE_FAILURE", error.message ?: "Secure storage failed.", null)
        }
    }

    fun detach() {
        channel.setMethodCallHandler(null)
    }

    private fun write(key: String, plaintext: ByteArray) {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.ENCRYPT_MODE, getOrCreateKey())
        cipher.updateAAD(aad(key))
        val ciphertext = cipher.doFinal(plaintext)
        val encoded = byteArrayOf(FORMAT_VERSION) + cipher.iv + ciphertext
        val atomic = AtomicFile(entryFile(key))
        val output = atomic.startWrite()
        try {
            output.write(encoded)
            atomic.finishWrite(output)
        } catch (error: Exception) {
            atomic.failWrite(output)
            throw error
        }
    }

    private fun read(key: String): ByteArray? {
        val file = entryFile(key)
        if (!file.isFile) return null
        val encoded = AtomicFile(file).readFully()
        require(encoded.size > 1 + IV_LENGTH && encoded[0] == FORMAT_VERSION) {
            "Unsupported encrypted storage format."
        }
        val iv = encoded.copyOfRange(1, 1 + IV_LENGTH)
        val ciphertext = encoded.copyOfRange(1 + IV_LENGTH, encoded.size)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        cipher.init(Cipher.DECRYPT_MODE, getOrCreateKey(), GCMParameterSpec(128, iv))
        cipher.updateAAD(aad(key))
        return cipher.doFinal(ciphertext)
    }

    private fun getOrCreateKey(): SecretKey {
        val keyStore = KeyStore.getInstance(PROVIDER).apply { load(null) }
        (keyStore.getKey(KEY_ALIAS, null) as? SecretKey)?.let { return it }
        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, PROVIDER)
        generator.init(
            KeyGenParameterSpec.Builder(
                KEY_ALIAS,
                KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
            )
                .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
                .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
                .setKeySize(256)
                .setRandomizedEncryptionRequired(true)
                .build(),
        )
        return generator.generateKey()
    }

    private fun aad(key: String): ByteArray =
        "${context.packageName}|secure-store-v1|$key".toByteArray(Charsets.UTF_8)

    private fun entryFile(key: String): File {
        val digest = MessageDigest.getInstance("SHA-256")
            .digest(key.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it) }
        return File(storageDirectory, "$digest.bin")
    }
}
