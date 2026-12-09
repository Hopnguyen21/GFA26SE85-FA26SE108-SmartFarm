package com.smartfarm.smartfarm_mobile

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Context
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.Build
import android.os.IBinder
import android.util.Log
import androidx.core.app.NotificationCompat
import org.json.JSONArray
import org.json.JSONObject
import java.io.BufferedReader
import java.io.InputStreamReader
import java.io.OutputStreamWriter
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit

class NotificationMonitorService : Service() {

    companion object {
        private const val TAG = "SmartFarmBgNotify"
        const val ACTION_START = "com.smartfarm.smartfarm_mobile.ACTION_START_MONITOR"
        const val ACTION_STOP = "com.smartfarm.smartfarm_mobile.ACTION_STOP_MONITOR"
        const val ACTION_MARK_SEEN = "com.smartfarm.smartfarm_mobile.ACTION_MARK_SEEN"
        const val ACTION_RESET_SEEN = "com.smartfarm.smartfarm_mobile.ACTION_RESET_SEEN"
        const val ACTION_SET_FOREGROUND = "com.smartfarm.smartfarm_mobile.ACTION_SET_FOREGROUND"

        const val EXTRA_BASE_URL = "baseUrl"
        const val EXTRA_ACCESS_TOKEN = "accessToken"
        const val EXTRA_REFRESH_TOKEN = "refreshToken"
        const val EXTRA_SEEN_IDS = "seenIds"
        const val EXTRA_IN_FOREGROUND = "inForeground"
        const val EXTRA_FROM_NOTIFICATION = "fromSmartFarmNotification"

        private const val MONITOR_CHANNEL_ID = "smartfarm_bg_monitor"
        private const val ALERT_CHANNEL_ID = "smartfarm_alerts"
        private const val FOREGROUND_NOTIFICATION_ID = 10001
        private const val PREFS_NAME = "smartfarm_bg_monitor_state"
        private const val KEY_SEEN_IDS = "seen_ids"
        private const val KEY_SEEDED = "seeded"
        private const val POLL_INTERVAL_SECONDS = 15L
        private const val MAX_SEEN_IDS = 200

        private val UUID_REGEX = Regex(
            "[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}"
        )

        @Volatile
        private var appInForeground: Boolean = true

        private val tokenSyncLock = Any()
        private var refreshedAccessToken: String? = null
        private var refreshedRefreshToken: String? = null

        fun setAppInForeground(inForeground: Boolean) {
            appInForeground = inForeground
        }

        fun consumeRefreshedTokens(): Pair<String, String>? {
            synchronized(tokenSyncLock) {
                val access = refreshedAccessToken
                val refresh = refreshedRefreshToken
                refreshedAccessToken = null
                refreshedRefreshToken = null
                return if (!access.isNullOrEmpty() && !refresh.isNullOrEmpty()) {
                    Pair(access, refresh)
                } else {
                    null
                }
            }
        }

        fun clearRefreshedTokens() {
            synchronized(tokenSyncLock) {
                refreshedAccessToken = null
                refreshedRefreshToken = null
            }
        }
    }

    private var scheduler: ScheduledExecutorService? = null

    @Volatile
    private var baseUrl: String? = null

    @Volatile
    private var accessToken: String? = null

    @Volatile
    private var refreshToken: String? = null

    private val seenIdsLock = Any()
    private val seenIds = LinkedHashSet<String>()
    private var seeded = false

    override fun onCreate() {
        super.onCreate()
        createChannels()
        loadSeenState()
    }

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                stopMonitoring(clearSeen = false)
                return START_NOT_STICKY
            }
            ACTION_RESET_SEEN -> {
                stopMonitoring(clearSeen = true)
                return START_NOT_STICKY
            }
            ACTION_SET_FOREGROUND -> {
                val inFg = intent.getBooleanExtra(EXTRA_IN_FOREGROUND, true)
                appInForeground = inFg
                return if (scheduler != null) START_STICKY else START_NOT_STICKY
            }
            ACTION_MARK_SEEN -> {
                val ids = intent.getStringArrayListExtra(EXTRA_SEEN_IDS)
                if (!ids.isNullOrEmpty()) {
                    synchronized(seenIdsLock) {
                        seenIds.addAll(ids)
                        seeded = true
                        trimSeenLocked()
                        saveSeenStateLocked()
                    }
                }
                return if (scheduler != null) START_STICKY else START_NOT_STICKY
            }
            ACTION_START, null -> {
                val incomingBase = intent?.getStringExtra(EXTRA_BASE_URL)?.trim()
                val incomingAccess = intent?.getStringExtra(EXTRA_ACCESS_TOKEN)?.trim()
                val incomingRefresh = intent?.getStringExtra(EXTRA_REFRESH_TOKEN)?.trim()
                val incomingSeedIds = intent?.getStringArrayListExtra(EXTRA_SEEN_IDS)
                if (intent != null && intent.hasExtra(EXTRA_IN_FOREGROUND)) {
                    appInForeground = intent.getBooleanExtra(EXTRA_IN_FOREGROUND, true)
                }

                if (!incomingBase.isNullOrEmpty()) {
                    baseUrl = incomingBase.trimEnd('/')
                }
                if (!incomingAccess.isNullOrEmpty()) {
                    accessToken = incomingAccess
                }
                if (!incomingRefresh.isNullOrEmpty()) {
                    refreshToken = incomingRefresh
                }
                if (!incomingSeedIds.isNullOrEmpty()) {
                    synchronized(seenIdsLock) {
                        seenIds.addAll(incomingSeedIds)
                        seeded = true
                        trimSeenLocked()
                        saveSeenStateLocked()
                    }
                }

                if (baseUrl.isNullOrEmpty() || accessToken.isNullOrEmpty()) {
                    stopMonitoring(clearSeen = false)
                    return START_NOT_STICKY
                }

                startForegroundSafe()
                ensurePollingStarted()
                return START_STICKY
            }
            else -> return START_STICKY
        }
    }

    override fun onTaskRemoved(rootIntent: Intent?) {
        // Khi người dùng vuốt tắt app ở màn hình đa nhiệm, chuyển sang chế độ nền
        // để dịch vụ tiếp tục poll thông báo thay cho Flutter.
        appInForeground = false
        super.onTaskRemoved(rootIntent)
    }

    override fun onTimeout(startId: Int, fgsType: Int) {
        // Android 15+ giới hạn dịch vụ dataSync tối đa 6 giờ/24h: dừng sạch để tránh RemoteServiceException.
        Log.i(TAG, "Foreground service timeout reached; stopping cleanly.")
        stopMonitoring(clearSeen = false)
    }

    override fun onDestroy() {
        stopScheduler()
        super.onDestroy()
    }

    private fun startForegroundSafe() {
        val notification = buildForegroundNotification()
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
                startForeground(
                    FOREGROUND_NOTIFICATION_ID,
                    notification,
                    ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
                )
            } else {
                startForeground(FOREGROUND_NOTIFICATION_ID, notification)
            }
        } catch (e: Exception) {
            Log.w(TAG, "Unable to start foreground service: ${e.message}")
        }
    }

    private fun ensurePollingStarted() {
        if (scheduler != null && !scheduler!!.isShutdown) return
        scheduler = Executors.newSingleThreadScheduledExecutor().also { exec ->
            exec.scheduleWithFixedDelay(
                { pollNotificationsSafe() },
                5L,
                POLL_INTERVAL_SECONDS,
                TimeUnit.SECONDS
            )
        }
    }

    private fun stopScheduler() {
        scheduler?.shutdownNow()
        scheduler = null
    }

    private fun stopMonitoring(clearSeen: Boolean) {
        stopScheduler()
        baseUrl = null
        accessToken = null
        refreshToken = null
        clearRefreshedTokens()
        if (clearSeen) {
            synchronized(seenIdsLock) {
                seenIds.clear()
                seeded = false
                getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
                    .edit()
                    .clear()
                    .apply()
            }
        }
        try {
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                stopForeground(STOP_FOREGROUND_REMOVE)
            } else {
                @Suppress("DEPRECATION")
                stopForeground(true)
            }
        } catch (_: Exception) {
        }
        stopSelf()
    }

    private fun pollNotificationsSafe() {
        // Khi ứng dụng đang mở Foreground, FarmProvider đã hỏi API mỗi 5 giây và đồng bộ ID đã xem.
        // Bỏ qua lượt poll nền để không tốn pin và tuyệt đối tránh xung đột xoay Refresh Token.
        if (appInForeground) return

        val urlBase = baseUrl ?: return
        val token = accessToken ?: return
        if (urlBase.isEmpty() || token.isEmpty()) return

        try {
            var response = httpGet("$urlBase/api/v1/notifications?page=1&pageSize=20&isRead=false", token)
            if (response.code == 401) {
                val refreshed = tryRefreshAccessToken(urlBase)
                if (!refreshed) {
                    return
                }
                val newToken = accessToken ?: return
                response = httpGet("$urlBase/api/v1/notifications?page=1&pageSize=20&isRead=false", newToken)
            }
            if (response.code !in 200..299 || response.body.isBlank()) return

            val items = parseNotificationItems(response.body)
            val freshAlerts = ArrayList<Triple<String, String, String>>()
            synchronized(seenIdsLock) {
                if (!seeded) {
                    for (item in items) {
                        seenIds.add(item.id)
                    }
                    seeded = true
                    trimSeenLocked()
                    saveSeenStateLocked()
                    return
                }
                for (item in items) {
                    if (seenIds.add(item.id) && !item.isRead) {
                        freshAlerts.add(Triple(item.id, item.title, item.message))
                    }
                }
                if (freshAlerts.isNotEmpty()) {
                    trimSeenLocked()
                    saveSeenStateLocked()
                }
            }

            // Hiển thị tối đa 3 thông báo mới mỗi lượt để không làm ngập thanh trạng thái.
            for ((id, title, body) in freshAlerts.take(3)) {
                showAlertNotification(id, title, body)
            }
        } catch (e: Exception) {
            Log.d(TAG, "Background poll skipped: ${e.message}")
        }
    }

    private fun tryRefreshAccessToken(urlBase: String): Boolean {
        val rt = refreshToken ?: return false
        if (rt.isEmpty()) return false
        var conn: HttpURLConnection? = null
        return try {
            val url = URL("$urlBase/api/v1/auth/refresh")
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "POST"
                connectTimeout = 8000
                readTimeout = 8000
                doOutput = true
                setRequestProperty("Content-Type", "application/json")
                setRequestProperty("Accept", "application/json")
            }
            val payload = JSONObject().put("refreshToken", rt).toString()
            OutputStreamWriter(conn.outputStream, Charsets.UTF_8).use { writer ->
                writer.write(payload)
            }
            val code = conn.responseCode
            if (code in 200..299) {
                val body = readStream(conn.inputStream)
                val obj = JSONObject(body)
                val newAccess = obj.optString("accessToken", "").trim()
                val newRefresh = obj.optString("refreshToken", "").trim().ifEmpty { rt }
                if (newAccess.isNotEmpty()) {
                    accessToken = newAccess
                    refreshToken = newRefresh
                    synchronized(tokenSyncLock) {
                        refreshedAccessToken = newAccess
                        refreshedRefreshToken = newRefresh
                    }
                    true
                } else {
                    false
                }
            } else {
                if (code == 400 || code == 401 || code == 403) {
                    // Refresh token đã bị thu hồi hoặc hết hạn: dừng dịch vụ nền an toàn.
                    stopMonitoring(clearSeen = false)
                }
                false
            }
        } catch (_: Exception) {
            false
        } finally {
            conn?.disconnect()
        }
    }

    private data class HttpResult(val code: Int, val body: String)

    private fun httpGet(urlString: String, token: String): HttpResult {
        var conn: HttpURLConnection? = null
        return try {
            val url = URL(urlString)
            conn = (url.openConnection() as HttpURLConnection).apply {
                requestMethod = "GET"
                connectTimeout = 8000
                readTimeout = 10000
                setRequestProperty("Accept", "application/json")
                setRequestProperty("Authorization", "Bearer $token")
            }
            val code = conn.responseCode
            val stream = if (code in 200..299) conn.inputStream else conn.errorStream
            val body = if (stream != null) readStream(stream) else ""
            HttpResult(code, body)
        } finally {
            conn?.disconnect()
        }
    }

    private fun readStream(stream: java.io.InputStream): String {
        return BufferedReader(InputStreamReader(stream, Charsets.UTF_8)).use { reader ->
            reader.readText()
        }
    }

    private fun sanitizeText(raw: String): String {
        return raw.replace(UUID_REGEX, "")
            .replace(Regex("\\s{2,}"), " ")
            .replace(Regex("\\(\\s*\\)"), "")
            .trim()
    }

    private data class ParsedNotice(
        val id: String,
        val title: String,
        val message: String,
        val isRead: Boolean
    )

    private fun parseNotificationItems(rawJson: String): List<ParsedNotice> {
        val result = ArrayList<ParsedNotice>()
        val trimmed = rawJson.trim()
        val array: JSONArray = when {
            trimmed.startsWith("[") -> JSONArray(trimmed)
            trimmed.startsWith("{") -> {
                val obj = JSONObject(trimmed)
                obj.optJSONArray("items")
                    ?: obj.optJSONArray("data")
                    ?: obj.optJSONArray("results")
                    ?: JSONArray()
            }
            else -> JSONArray()
        }
        for (i in 0 until array.length()) {
            val item = array.optJSONObject(i) ?: continue
            val id = item.optString("notificationId", "").ifBlank {
                item.optString("id", "")
            }.trim()
            if (id.isEmpty()) continue
            val title = sanitizeText(item.optString("title", "")).ifEmpty { "Thông báo SmartFarm" }
            val message = sanitizeText(
                item.optString("message", "").ifBlank { item.optString("body", "") }
            )
            val isRead = item.optBoolean("isRead", false)
            result.add(ParsedNotice(id, title, message, isRead))
        }
        return result
    }

    private fun createChannels() {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

        val monitorChannel = NotificationChannel(
            MONITOR_CHANNEL_ID,
            "Theo dõi cảnh báo nền",
            NotificationManager.IMPORTANCE_LOW
        ).apply {
            description = "Giữ kết nối theo dõi cảnh báo SmartFarm khi tắt màn hình hoặc thoát ứng dụng."
            setShowBadge(false)
            enableLights(false)
            enableVibration(false)
            setSound(null, null)
        }
        manager.createNotificationChannel(monitorChannel)

        val alertChannel = NotificationChannel(
            ALERT_CHANNEL_ID,
            "Cảnh báo & Thiết bị SmartFarm",
            NotificationManager.IMPORTANCE_HIGH
        ).apply {
            description = "Thông báo cảnh báo cảm biến, kích hoạt thiết bị tự động và công việc nông trại."
            enableVibration(true)
            setShowBadge(true)
        }
        manager.createNotificationChannel(alertChannel)
    }

    private fun buildForegroundNotification(): Notification {
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val pendingIntent = PendingIntent.getActivity(this, 0, openIntent, pendingFlags)

        return NotificationCompat.Builder(this, MONITOR_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle("SmartFarm đang theo dõi cảnh báo")
            .setContentText("Tự động thông báo khi có cảnh báo hoặc sự kiện mới")
            .setOngoing(true)
            .setSilent(true)
            .setPriority(NotificationCompat.PRIORITY_LOW)
            .setCategory(NotificationCompat.CATEGORY_SERVICE)
            .setContentIntent(pendingIntent)
            .build()
    }

    private fun showAlertNotification(noticeId: String, title: String, body: String) {
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val openIntent = Intent(this, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP
            putExtra(EXTRA_FROM_NOTIFICATION, true)
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) PendingIntent.FLAG_IMMUTABLE else 0)
        val notifId = noticeId.hashCode() and 0x7fffffff
        val pendingIntent = PendingIntent.getActivity(this, notifId, openIntent, pendingFlags)

        val notification = NotificationCompat.Builder(this, ALERT_CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title)
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setAutoCancel(true)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setPriority(NotificationCompat.PRIORITY_MAX)
            .setCategory(NotificationCompat.CATEGORY_ALARM)
            .setContentIntent(pendingIntent)
            .build()

        manager.notify(notifId, notification)
    }

    private fun loadSeenState() {
        val prefs = getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
        val stored = prefs.getStringSet(KEY_SEEN_IDS, emptySet()) ?: emptySet()
        synchronized(seenIdsLock) {
            seenIds.clear()
            seenIds.addAll(stored)
            seeded = prefs.getBoolean(KEY_SEEDED, false)
        }
    }

    private fun trimSeenLocked() {
        while (seenIds.size > MAX_SEEN_IDS) {
            val first = seenIds.iterator().next()
            seenIds.remove(first)
        }
    }

    private fun saveSeenStateLocked() {
        getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)
            .edit()
            .putStringSet(KEY_SEEN_IDS, HashSet(seenIds))
            .putBoolean(KEY_SEEDED, seeded)
            .apply()
    }
}
