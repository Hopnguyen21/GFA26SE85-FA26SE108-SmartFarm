package com.smartfarm.smartfarm_mobile

import android.content.Intent
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    companion object {
        private const val BG_CHANNEL = "com.smartfarm.smartfarm_mobile/bg_notifications"
    }

    private var bgChannel: MethodChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, BG_CHANNEL)
        bgChannel = channel
        channel.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "startMonitor" -> {
                        val baseUrl = (call.argument<String>("baseUrl") ?: "").trim()
                        val accessToken = (call.argument<String>("accessToken") ?: "").trim()
                        val refreshToken = (call.argument<String>("refreshToken") ?: "").trim()
                        val seedIds = call.argument<List<String>>("seedIds")
                        val inForeground = call.argument<Boolean>("inForeground") ?: true
                        NotificationMonitorService.setAppInForeground(inForeground)
                        if (baseUrl.isEmpty() || accessToken.isEmpty()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        val intent = Intent(this, NotificationMonitorService::class.java).apply {
                            action = NotificationMonitorService.ACTION_START
                            putExtra(NotificationMonitorService.EXTRA_BASE_URL, baseUrl)
                            putExtra(NotificationMonitorService.EXTRA_ACCESS_TOKEN, accessToken)
                            putExtra(NotificationMonitorService.EXTRA_REFRESH_TOKEN, refreshToken)
                            putExtra(NotificationMonitorService.EXTRA_IN_FOREGROUND, inForeground)
                            if (seedIds != null) {
                                putStringArrayListExtra(
                                    NotificationMonitorService.EXTRA_SEEN_IDS,
                                    ArrayList(seedIds)
                                )
                            }
                        }
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    }
                    "setAppForeground" -> {
                        val inForeground = call.argument<Boolean>("inForeground") ?: true
                        NotificationMonitorService.setAppInForeground(inForeground)
                        result.success(true)
                    }
                    "consumeNotificationLaunch" -> {
                        val launched = intent?.getBooleanExtra(NotificationMonitorService.EXTRA_FROM_NOTIFICATION, false) == true
                        intent?.removeExtra(NotificationMonitorService.EXTRA_FROM_NOTIFICATION)
                        result.success(launched)
                    }
                    "getRefreshedTokens" -> {
                        val pair = NotificationMonitorService.consumeRefreshedTokens()
                        if (pair != null) {
                            result.success(
                                mapOf(
                                    "accessToken" to pair.first,
                                    "refreshToken" to pair.second
                                )
                            )
                        } else {
                            result.success(null)
                        }
                    }
                    "markSeen" -> {
                        val ids = call.argument<List<String>>("ids")
                        if (!ids.isNullOrEmpty()) {
                            NotificationMonitorService.markSeenDirect(this, ids)
                        }
                        result.success(true)
                    }
                    "stopMonitor" -> {
                        val resetSeen = call.argument<Boolean>("resetSeen") ?: false
                        stopService(Intent(this, NotificationMonitorService::class.java))
                        NotificationMonitorService.clearStateDirect(this, clearSeen = resetSeen)
                        result.success(true)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: Exception) {
                result.error("BG_NOTIFY_ERROR", e.message, null)
            }
        }

    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        bgChannel?.setMethodCallHandler(null)
        bgChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra(NotificationMonitorService.EXTRA_FROM_NOTIFICATION, false)) {
            intent.removeExtra(NotificationMonitorService.EXTRA_FROM_NOTIFICATION)
            bgChannel?.invokeMethod("onNotificationTapped", null)
        }
    }
}
