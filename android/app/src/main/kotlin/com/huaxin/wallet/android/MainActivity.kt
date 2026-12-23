package com.huaxin.wallet.android

import android.nfc.NfcAdapter
import android.nfc.Tag
import android.nfc.tech.IsoDep
import android.app.PendingIntent
import android.content.Intent
import android.content.IntentFilter
import android.os.Bundle
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import android.os.SystemClock
import android.provider.Settings
import android.content.BroadcastReceiver
import android.content.Context
import android.os.Build
import io.flutter.embedding.android.FlutterFragmentActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterFragmentActivity(), NfcAdapter.ReaderCallback {
    companion object {
        private const val CHANNEL_NAME = "com.huaxin.wallet.qwold/nfc"
        private const val DEFAULT_TIMEOUT_MS = 30_000L
        private const val READER_FLAGS =
            NfcAdapter.FLAG_READER_NFC_A or
                NfcAdapter.FLAG_READER_SKIP_NDEF_CHECK or
                NfcAdapter.FLAG_READER_NO_PLATFORM_SOUNDS
    }

    private var appLockChannel: MethodChannel? = null
    private var screenReceiverRegistered = false
    private val screenLockReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context?, intent: Intent?) {
            if (intent?.action == Intent.ACTION_SCREEN_OFF) {
                addressBookChannel?.endSession()
                receiveAddressChannel?.deviceLocked()
                appLockChannel?.invokeMethod("deviceLocked", null)
            }
        }
    }

    private val mainHandler = Handler(Looper.getMainLooper())
    private val lock = Any()
    private var nfcAdapter: NfcAdapter? = null
    private var foregroundDispatchEnabled = false
    private var keepForegroundDispatch = false
    private var isoDep: IsoDep? = null
    private var pendingSessionResult: MethodChannel.Result? = null
    private var sessionTimeout: Runnable? = null
    private var pushChannel: WalletPushChannel? = null
    private var receiveAddressChannel: ReceiveAddressChannel? = null
    private var addressBookChannel: AddressBookChannel? = null
    private var secureStorageChannel: SecureStorageChannel? = null
    private var sessionStartedAt: Long = 0L
    private var firstApduAt: Long = 0L

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        nfcAdapter = NfcAdapter.getDefaultAdapter(this)
        val filter = IntentFilter(Intent.ACTION_SCREEN_OFF)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(screenLockReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(screenLockReceiver, filter)
        }
        screenReceiverRegistered = true
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL_NAME)
            .setMethodCallHandler(::handleMethodCall)
        appLockChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.huaxin.wallet.qwold/app_lock",
        ).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "setProtection" -> {
                        // App lock must not restrict screenshots on any page.
                        // Keep this shared channel method for iOS background privacy.
                        result.success(null)
                    }
                    "privacyReady" -> result.success(null)
                    "openSecuritySettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= 30) {
                            Intent(Settings.ACTION_BIOMETRIC_ENROLL).putExtra(
                                Settings.EXTRA_BIOMETRIC_AUTHENTICATORS_ALLOWED,
                                0x000F, // BIOMETRIC_STRONG
                            )
                        } else Intent(Settings.ACTION_SECURITY_SETTINGS)
                        if (intent.resolveActivity(packageManager) != null) {
                            startActivity(intent)
                            result.success(null)
                        } else {
                            result.error("SETTINGS_UNAVAILABLE", "Security settings unavailable", null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        pushChannel = WalletPushChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        addressBookChannel = AddressBookChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        receiveAddressChannel = ReceiveAddressChannel(this, flutterEngine.dartExecutor.binaryMessenger)
        secureStorageChannel = SecureStorageChannel(
            applicationContext,
            flutterEngine.dartExecutor.binaryMessenger,
        )
    }

    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (receiveAddressChannel?.onActivityResult(requestCode, resultCode) == true) return
        if (addressBookChannel?.onActivityResult(requestCode, resultCode) == true) return
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        pushChannel?.onPermissionResult(requestCode)
    }

    private fun handleMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "isAvailable" -> result.success(nfcAdapter != null)
            "isEnabled" -> result.success(nfcAdapter?.isEnabled == true)
            "openNfcSettings" -> {
                startActivity(Intent(Settings.ACTION_NFC_SETTINGS))
                result.success(null)
            }
            "startSession" -> startSession(call, result)
            "transceive" -> transceive(call, result)
            "stopSession" -> {
                stopSession("NFC_CANCELLED", "NFC session was cancelled.")
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startSession(call: MethodCall, result: MethodChannel.Result) {
        android.util.Log.i("WalletNfc", "startSession requested")
        sessionStartedAt = SystemClock.elapsedRealtime()
        firstApduAt = 0L
        val adapter = nfcAdapter
        if (adapter == null) {
            result.error("NFC_UNAVAILABLE", "This device does not support NFC.", null)
            return
        }
        if (!adapter.isEnabled) {
            result.error("NFC_DISABLED", "NFC is disabled.", null)
            return
        }
        synchronized(lock) {
            if (pendingSessionResult != null || isoDep != null) {
                result.error("NFC_SESSION_ACTIVE", "An NFC session is already active.", null)
                return
            }
            pendingSessionResult = result
        }

        val timeoutMs = (call.argument<Number>("timeoutMs")?.toLong()
            ?: DEFAULT_TIMEOUT_MS).coerceIn(1_000L, 120_000L)
        sessionTimeout = Runnable {
            stopSession("NFC_TIMEOUT", "No ISO-DEP card was detected before timeout.")
        }.also { mainHandler.postDelayed(it, timeoutMs) }
        keepForegroundDispatch = false
        enableForegroundDispatch(adapter)
    }

    override fun onTagDiscovered(tag: Tag) {
        processDiscoveredTag(tag)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        val tag = intent.getParcelableExtra<Tag>(NfcAdapter.EXTRA_TAG) ?: return
        processDiscoveredTag(tag)
    }

    private fun processDiscoveredTag(tag: Tag) {
        synchronized(lock) {
            if (pendingSessionResult == null) return
        }
        val detectedAt = SystemClock.elapsedRealtime()
        android.util.Log.i(
            "WalletNfc",
            "tag discovered id=${tag.id.joinToString("") { "%02X".format(it) }} elapsedMs=${detectedAt - sessionStartedAt}",
        )
        val discovered = IsoDep.get(tag)
        if (discovered == null) {
            completePendingError("NFC_UNSUPPORTED_TAG", "The detected tag is not ISO-DEP.")
            return
        }
        try {
            discovered.connect()
            discovered.timeout = DEFAULT_TIMEOUT_MS.toInt()
            synchronized(lock) {
                isoDep?.closeQuietly()
                isoDep = discovered
            }
            notifyCardDetected()
            completePendingSuccess(
                mapOf(
                    "identifier" to tag.id.joinToString("") { "%02X".format(it) },
                    "maxTransceiveLength" to discovered.maxTransceiveLength,
                    "extendedLengthSupported" to discovered.isExtendedLengthApduSupported,
                ),
            )
        } catch (error: Exception) {
            discovered.closeQuietly()
            completePendingError("NFC_CONNECT_FAILED", error.message ?: "Unable to connect to card.")
        }
    }

    private fun notifyCardDetected() {
        val vibrator = getSystemService(VIBRATOR_SERVICE) as? Vibrator ?: return
        if (!vibrator.hasVibrator()) return
        if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createOneShot(180L, 255))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(180L)
        }
    }

    private fun transceive(call: MethodCall, result: MethodChannel.Result) {
        val command = call.arguments as? ByteArray
        if (command == null || command.isEmpty()) {
            result.error("NFC_INVALID_APDU", "APDU command is empty.", null)
            return
        }
        val activeIsoDep = synchronized(lock) { isoDep }
        val apduAt = SystemClock.elapsedRealtime()
        if (firstApduAt == 0L) firstApduAt = apduAt
        android.util.Log.d("WalletNfc", "transceive ins=${command.getOrNull(1)?.toString(16)} length=${command.size} elapsedMs=${apduAt - sessionStartedAt} sinceFirstMs=${apduAt - firstApduAt}")
        if (activeIsoDep == null || !activeIsoDep.isConnected) {
            result.error("NFC_NO_SESSION", "No connected ISO-DEP card session.", null)
            return
        }
        if (command.size > activeIsoDep.maxTransceiveLength) {
            result.error(
                "NFC_INVALID_APDU",
                "APDU exceeds the tag transceive limit.",
                mapOf(
                    "commandLength" to command.size,
                    "maxTransceiveLength" to activeIsoDep.maxTransceiveLength,
                ),
            )
            return
        }
        Thread {
            val instruction = command.getOrNull(1)?.toInt()?.and(0xff)
            val instructionHex = instruction?.let { "%02X".format(it) } ?: "unknown"
            try {
                val response = activeIsoDep.transceive(command)
                android.util.Log.d(
                    "WalletNfc",
                    "response ins=$instructionHex length=${response.size} elapsedMs=${SystemClock.elapsedRealtime() - sessionStartedAt}",
                )
                mainHandler.post { result.success(response) }
            } catch (error: Exception) {
                synchronized(lock) {
                    if (isoDep === activeIsoDep) {
                        activeIsoDep.closeQuietly()
                        isoDep = null
                    }
                }
                mainHandler.post {
                    result.error(
                        "NFC_TRANSCEIVE_FAILED",
                        error.message ?: "Card communication failed.",
                        mapOf("instruction" to instructionHex),
                    )
                }
            }
        }.start()
    }

    private fun completePendingSuccess(value: Map<String, Any>) {
        val result = synchronized(lock) {
            pendingSessionResult.also { pendingSessionResult = null }
        } ?: return
        keepForegroundDispatch = true
        clearTimeout()
        mainHandler.post { result.success(value) }
    }

    private fun completePendingError(code: String, message: String) {
        val result = synchronized(lock) {
            pendingSessionResult.also { pendingSessionResult = null }
        } ?: return
        keepForegroundDispatch = true
        clearTimeout()
        mainHandler.post { result.error(code, message, null) }
    }

    private fun stopSession(code: String, message: String) {
        clearTimeout()
        if (!keepForegroundDispatch) disableForegroundDispatch()
        val pending: MethodChannel.Result?
        synchronized(lock) {
            isoDep?.closeQuietly()
            isoDep = null
            pending = pendingSessionResult
            pendingSessionResult = null
        }
        keepForegroundDispatch = false
        pending?.error(code, message, null)
    }

    private fun enableForegroundDispatch(adapter: NfcAdapter) {
        if (foregroundDispatchEnabled) return
        val pendingIntent = PendingIntent.getActivity(
            this,
            0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_MUTABLE,
        )
        val filters = arrayOf(
            IntentFilter(NfcAdapter.ACTION_TECH_DISCOVERED),
            IntentFilter(NfcAdapter.ACTION_TAG_DISCOVERED),
            IntentFilter(NfcAdapter.ACTION_NDEF_DISCOVERED),
        )
        adapter.enableForegroundDispatch(this, pendingIntent, filters, null)
        foregroundDispatchEnabled = true
    }

    private fun disableForegroundDispatch() {
        if (!foregroundDispatchEnabled) return
        nfcAdapter?.disableForegroundDispatch(this)
        foregroundDispatchEnabled = false
    }

    override fun onResume() {
        super.onResume()
        if (keepForegroundDispatch) nfcAdapter?.let(::enableForegroundDispatch)
    }

    override fun onPause() {
        disableForegroundDispatch()
        super.onPause()
    }

    private fun clearTimeout() {
        sessionTimeout?.let(mainHandler::removeCallbacks)
        sessionTimeout = null
    }

    override fun onDestroy() {
        receiveAddressChannel?.detach()
        addressBookChannel?.detach()
        if (screenReceiverRegistered) unregisterReceiver(screenLockReceiver)
        appLockChannel?.setMethodCallHandler(null)
        stopSession("NFC_ACTIVITY_DESTROYED", "NFC activity was destroyed.")
        secureStorageChannel?.detach()
        secureStorageChannel = null
        super.onDestroy()
    }

    private fun IsoDep.closeQuietly() {
        try {
            close()
        } catch (_: Exception) {
            // The card may already be out of range.
        }
    }
}
