package com.huaxin.wallet.android

import android.Manifest
import android.app.Activity
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.core.app.NotificationCompat
import com.google.android.gms.common.GoogleApiAvailability
import com.google.firebase.FirebaseApp
import com.google.firebase.FirebaseOptions
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import com.huawei.agconnect.AGConnectInstance
import com.huawei.agconnect.AGConnectOptionsBuilder
import com.huawei.hms.aaid.HmsInstanceId
import com.huawei.hms.push.HmsMessageService
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class WalletPushApplication : android.app.Application() {
    override fun onCreate() {
        super.onCreate()
        try {
            val google = GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(this) == 0
            val file = if (google) "google-services.json" else "agconnect-services.json"
            if (!assets.list("").orEmpty().contains(file)) return
            if (google) {
                val config = JSONObject(assets.open(file).bufferedReader().use { it.readText() })
                val clients = config.getJSONArray("client")
                val client = (0 until clients.length()).map { clients.getJSONObject(it) }.first {
                    it.getJSONObject("client_info").getJSONObject("android_client_info").getString("package_name") == packageName
                }
                val project = config.getJSONObject("project_info")
                FirebaseApp.initializeApp(this, FirebaseOptions.Builder()
                    .setApplicationId(client.getJSONObject("client_info").getString("mobilesdk_app_id"))
                    .setApiKey(client.getJSONArray("api_key").getJSONObject(0).getString("current_key"))
                    .setProjectId(project.getString("project_id"))
                    .setGcmSenderId(project.getString("project_number")).build())
            } else assets.open(file).use { stream ->
                AGConnectInstance.initialize(this, AGConnectOptionsBuilder().setInputStream(stream))
            }
        } catch (error: Exception) {
            android.util.Log.e("WalletPush", "Push client configuration could not be initialized")
        }
    }
}

internal object WalletPushState {
    const val CHANNEL = "com.huaxin.wallet.qwold/push"
    const val NOTIFICATIONS = "wallet_deposits"
    var channel: MethodChannel? = null
    fun token(context: Context, provider: String, token: String) {
        if (token.isBlank()) return
        val preferences = context.getSharedPreferences("wallet_push", Context.MODE_PRIVATE)
        val changed = preferences.getString("provider", null) != provider || preferences.getString("token", null) != token
        preferences.edit()
            .putString("provider", provider).putString("token", token).apply()
        if (changed) Handler(Looper.getMainLooper()).post { channel?.invokeMethod("tokenChanged", null) }
    }
    fun notification(context: Context, title: String?, body: String?, key: String) {
        val manager = context.getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) manager.createNotificationChannel(
            NotificationChannel(NOTIFICATIONS, "Funds received", NotificationManager.IMPORTANCE_DEFAULT))
        if (!manager.areNotificationsEnabled()) return
        val intent = Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP)
        val pending = PendingIntent.getActivity(context, key.hashCode(), intent,
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        manager.notify(key.hashCode(), NotificationCompat.Builder(context, NOTIFICATIONS)
            .setSmallIcon(R.drawable.ic_wallet_notification).setContentTitle(title ?: "Funds received")
            .setContentText(body ?: "").setContentIntent(pending).setAutoCancel(true).build())
    }
}

internal class WalletPushChannel(private val activity: Activity, messenger: BinaryMessenger) {
    private var pendingPermission: MethodChannel.Result? = null
    init {
        WalletPushState.channel = MethodChannel(messenger, WalletPushState.CHANNEL).also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "register" -> {
                        val google = GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity) == 0
                        val file = if (google) "google-services.json" else "agconnect-services.json"
                        val preferences = activity.getSharedPreferences("wallet_push", Context.MODE_PRIVATE)
                        if (!activity.assets.list("").orEmpty().contains(file)) {
                            result.success(mapOf("status" to "unconfigured"))
                        } else if (Build.VERSION.SDK_INT >= 33 && activity.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS)
                            != PackageManager.PERMISSION_GRANTED) {
                            if (preferences.getBoolean("permission_asked", false)) {
                                result.success(mapOf("status" to "denied"))
                            } else if (pendingPermission != null) result.error("PUSH_BUSY", "Notification permission request pending", null)
                            else {
                                pendingPermission = result
                                preferences.edit().putBoolean("permission_asked", true).apply()
                                activity.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4901)
                            }
                        } else register(result)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        if (Build.VERSION.SDK_INT >= 26) activity.getSystemService(NotificationManager::class.java)
            .createNotificationChannel(NotificationChannel(WalletPushState.NOTIFICATIONS,
                "Funds received", NotificationManager.IMPORTANCE_DEFAULT))
    }
    fun onPermissionResult(code: Int) {
        if (code != 4901) return
        val result = pendingPermission ?: return
        pendingPermission = null
        register(result)
    }
    private fun register(result: MethodChannel.Result) {
        if (!activity.getSystemService(NotificationManager::class.java).areNotificationsEnabled()) {
            result.success(mapOf("status" to "denied")); return
        }
        val google = GoogleApiAvailability.getInstance().isGooglePlayServicesAvailable(activity) == 0
        val file = if (google) "google-services.json" else "agconnect-services.json"
        if (!activity.assets.list("").orEmpty().contains(file)) {
            result.success(mapOf("status" to "unconfigured")); return
        }
        try {
            if (google) {
                val config = JSONObject(activity.assets.open(file).bufferedReader().use { it.readText() })
                val clients = config.getJSONArray("client")
                val client = (0 until clients.length()).map { clients.getJSONObject(it) }.first {
                    it.getJSONObject("client_info").getJSONObject("android_client_info")
                        .getString("package_name") == activity.packageName
                }
                if (FirebaseApp.getApps(activity).isEmpty()) {
                    val project = config.getJSONObject("project_info")
                    FirebaseApp.initializeApp(activity, FirebaseOptions.Builder()
                        .setApplicationId(client.getJSONObject("client_info").getString("mobilesdk_app_id"))
                        .setApiKey(client.getJSONArray("api_key").getJSONObject(0).getString("current_key"))
                        .setProjectId(project.getString("project_id"))
                        .setGcmSenderId(project.getString("project_number")).build())
                }
                FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
                    if (task.isSuccessful) {
                        WalletPushState.token(activity, "FCM", task.result)
                        result.success(mapOf("provider" to "FCM", "token" to task.result))
                    } else result.error("PUSH_TOKEN", "FCM registration failed", null)
                }
            } else {
                activity.assets.open(file).use { stream ->
                    AGConnectInstance.initialize(activity, AGConnectOptionsBuilder().setInputStream(stream))
                }
                val config = JSONObject(activity.assets.open(file).bufferedReader().use { it.readText() })
                val appId = config.getJSONObject("client").getString("app_id")
                Thread {
                    try {
                        val token = HmsInstanceId.getInstance(activity).getToken(appId, "HCM")
                        activity.runOnUiThread {
                            val stored = activity.getSharedPreferences("wallet_push", Context.MODE_PRIVATE)
                            val readyToken = token?.takeIf { it.isNotBlank() }
                                ?: stored.getString("token", null)?.takeIf { stored.getString("provider", null) == "HUAWEI" }
                            if (readyToken.isNullOrBlank()) result.success(mapOf("status" to "pending"))
                            else {
                                WalletPushState.token(activity, "HUAWEI", readyToken)
                                result.success(mapOf("provider" to "HUAWEI", "token" to readyToken))
                            }
                        }
                    } catch (error: Exception) {
                        activity.runOnUiThread { result.error("PUSH_TOKEN", "Huawei registration failed", null) }
                    }
                }.start()
            }
        } catch (error: Exception) { result.error("PUSH_CONFIG", "Invalid push client configuration", null) }
    }
}

class WalletFcmService : FirebaseMessagingService() {
    override fun onNewToken(token: String) = WalletPushState.token(this, "FCM", token)
    override fun onMessageReceived(message: RemoteMessage) {
        val notification = message.notification
        WalletPushState.notification(this, notification?.title, notification?.body,
            message.data["txid"] ?: message.messageId ?: "sol_deposit")
    }
}

class WalletHuaweiService : HmsMessageService() {
    override fun onNewToken(token: String?) { if (token != null) WalletPushState.token(this, "HUAWEI", token) }
    override fun onMessageReceived(message: com.huawei.hms.push.RemoteMessage?) {
        val notification = message?.notification ?: return
        WalletPushState.notification(this, notification.title, notification.body, message.messageId ?: "sol_deposit")
    }
}
