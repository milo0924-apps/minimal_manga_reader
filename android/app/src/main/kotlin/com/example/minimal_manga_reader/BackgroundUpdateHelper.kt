package com.example.minimal_manga_reader

import android.Manifest
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import androidx.core.app.NotificationCompat
import androidx.core.app.NotificationManagerCompat
import androidx.core.content.ContextCompat
import androidx.work.Constraints
import androidx.work.Data
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.ExistingWorkPolicy
import androidx.work.NetworkType
import androidx.work.OneTimeWorkRequestBuilder
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkInfo
import androidx.work.WorkManager
import io.flutter.plugin.common.MethodChannel
import java.lang.ref.WeakReference
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicBoolean

object BackgroundUpdateHelper {
    const val METHOD_CHANNEL = "minimal_manga_reader/background_updates"
    const val WORK_NAME = "mmr_bookshelf_periodic_check"
    const val TEST_WORK_NAME = "mmr_bookshelf_test_check"

    // Bumped to v2 with IMPORTANCE_HIGH so Samsung One UI & Android 8+ show
    // actual heads-up popup notifications (Android never upgrades an existing channel's importance).
    const val CHANNEL_ID = "bookshelf_updates_v2"
    private const val LEGACY_CHANNEL_ID = "bookshelf_updates"
    private const val NOTIFICATION_ID = 44001
    private const val TEST_NOTIFICATION_ID = 44002

    private const val PREFS_NAME = "mmr_bg_update_prefs"
    private const val KEY_INTERVAL_MIN = "scheduled_interval_min"
    private const val KEY_WIFI_ONLY = "scheduled_wifi_only"
    private const val KEY_LAST_RUN_AT = "last_run_at_ms"
    private const val KEY_LAST_STATUS = "last_status"
    private const val KEY_LAST_SUMMARY = "last_summary"
    private const val KEY_RUN_COUNT = "run_count"
    private const val KEY_LAST_NOTIFIED_AT = "last_notified_at_ms"

    /**
     * Tracks whether [MainActivity] is currently resumed in the foreground.
     */
    val isAppInForeground = AtomicBoolean(false)

    /**
     * Weak reference to the live [MainActivity] FlutterEngine's MethodChannel.
     * When non-null (app is alive in RAM, e.g. paused/screen-off), the worker
     * invokes the check directly inside the live isolate so Hive boxes never
     * conflict across two isolates.
     */
    @Volatile
    var activeMainChannelRef: WeakReference<MethodChannel>? = null

    private fun prefs(context: Context) =
        context.applicationContext.getSharedPreferences(PREFS_NAME, Context.MODE_PRIVATE)

    fun ensureNotificationChannel(context: Context) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val manager =
                context.getSystemService(Context.NOTIFICATION_SERVICE) as? NotificationManager
                    ?: return
            try {
                if (manager.getNotificationChannel(LEGACY_CHANNEL_ID) != null) {
                    manager.deleteNotificationChannel(LEGACY_CHANNEL_ID)
                }
            } catch (_: Throwable) {}

            val existing = manager.getNotificationChannel(CHANNEL_ID)
            if (existing == null) {
                val channel = NotificationChannel(
                    CHANNEL_ID,
                    "書架更新通知",
                    NotificationManager.IMPORTANCE_HIGH
                ).apply {
                    description = "定期於背景檢查收藏的漫畫、輕小說與動畫是否有新話數更新並彈出提醒"
                    enableVibration(true)
                    enableLights(true)
                }
                manager.createNotificationChannel(channel)
            }
        }
    }

    fun hasNotificationPermission(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.TIRAMISU) {
            return NotificationManagerCompat.from(context).areNotificationsEnabled()
        }
        return ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.POST_NOTIFICATIONS
        ) == PackageManager.PERMISSION_GRANTED &&
            NotificationManagerCompat.from(context).areNotificationsEnabled()
    }

    fun isBatteryOptimizationIgnored(context: Context): Boolean {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.M) return true
        return try {
            val pm = context.getSystemService(Context.POWER_SERVICE) as? PowerManager
            pm?.isIgnoringBatteryOptimizations(context.packageName) ?: false
        } catch (_: Throwable) {
            false
        }
    }

    fun showUpdateNotification(
        context: Context,
        title: String,
        body: String,
        count: Int,
        isTest: Boolean = false
    ): Boolean {
        if (!hasNotificationPermission(context)) return false
        ensureNotificationChannel(context)

        val launchIntent = Intent(context, MainActivity::class.java).apply {
            flags = Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP
        }
        val pendingFlags = PendingIntent.FLAG_UPDATE_CURRENT or
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                PendingIntent.FLAG_IMMUTABLE
            } else {
                0
            }
        val notifId = if (isTest) TEST_NOTIFICATION_ID else NOTIFICATION_ID
        val pendingIntent = PendingIntent.getActivity(
            context,
            notifId,
            launchIntent,
            pendingFlags
        )

        val notification = NotificationCompat.Builder(context, CHANNEL_ID)
            .setSmallIcon(R.mipmap.ic_launcher)
            .setContentTitle(title.ifBlank { "書架有新章節更新" })
            .setContentText(body)
            .setStyle(NotificationCompat.BigTextStyle().bigText(body))
            .setPriority(NotificationCompat.PRIORITY_HIGH)
            .setDefaults(NotificationCompat.DEFAULT_ALL)
            .setCategory(NotificationCompat.CATEGORY_RECOMMENDATION)
            .setVisibility(NotificationCompat.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
            .setNumber(count.coerceAtLeast(1))
            .setContentIntent(pendingIntent)
            .build()

        return try {
            NotificationManagerCompat.from(context).notify(notifId, notification)
            if (!isTest) {
                prefs(context).edit()
                    .putLong(KEY_LAST_NOTIFIED_AT, System.currentTimeMillis())
                    .apply()
            }
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun recordRunResult(
        context: Context,
        status: String,
        summary: String,
        incrementRunCount: Boolean = true
    ) {
        try {
            val p = prefs(context)
            val prevCount = p.getInt(KEY_RUN_COUNT, 0)
            p.edit()
                .putLong(KEY_LAST_RUN_AT, System.currentTimeMillis())
                .putString(KEY_LAST_STATUS, status)
                .putString(KEY_LAST_SUMMARY, summary)
                .putInt(KEY_RUN_COUNT, if (incrementRunCount) prevCount + 1 else prevCount)
                .apply()
        } catch (_: Throwable) {}
    }

    fun schedulePeriodicCheck(
        context: Context,
        intervalMinutes: Int,
        wifiOnly: Boolean,
        forceUpdate: Boolean = false
    ): Boolean {
        return try {
            val safeMinutes = intervalMinutes.coerceAtLeast(15).toLong()
            val p = prefs(context)
            val prevMin = p.getLong(KEY_INTERVAL_MIN, -1L)
            val prevWifi = p.getBoolean(KEY_WIFI_ONLY, false)
            val configChanged = prevMin != safeMinutes || prevWifi != wifiOnly

            val constraints = Constraints.Builder()
                .setRequiredNetworkType(
                    if (wifiOnly) NetworkType.UNMETERED else NetworkType.CONNECTED
                )
                .build()

            val builder = PeriodicWorkRequestBuilder<BookshelfUpdateWorker>(
                safeMinutes,
                TimeUnit.MINUTES
            ).setConstraints(constraints)

            // On fresh registration or config change, delay the first run by 15 minutes
            // instead of firing 2 seconds later while the user is still inside Settings.
            if (configChanged || forceUpdate) {
                builder.setInitialDelay(15L.coerceAtMost(safeMinutes), TimeUnit.MINUTES)
            }

            val policy = if (configChanged || forceUpdate) {
                ExistingPeriodicWorkPolicy.UPDATE
            } else {
                // KEEP preserves the existing countdown across normal app launches!
                ExistingPeriodicWorkPolicy.KEEP
            }

            WorkManager.getInstance(context).enqueueUniquePeriodicWork(
                WORK_NAME,
                policy,
                builder.build()
            )
            p.edit()
                .putLong(KEY_INTERVAL_MIN, safeMinutes)
                .putBoolean(KEY_WIFI_ONLY, wifiOnly)
                .apply()
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun cancelPeriodicCheck(context: Context): Boolean {
        return try {
            WorkManager.getInstance(context).cancelUniqueWork(WORK_NAME)
            prefs(context).edit()
                .remove(KEY_INTERVAL_MIN)
                .remove(KEY_WIFI_ONLY)
                .apply()
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun enqueueBackgroundTest(context: Context, delaySeconds: Int = 10): Boolean {
        return try {
            val safeDelay = delaySeconds.coerceIn(3, 60).toLong()
            val constraints = Constraints.Builder()
                .setRequiredNetworkType(NetworkType.CONNECTED)
                .build()
            val input = Data.Builder()
                .putBoolean("is_test", true)
                .build()
            val request = OneTimeWorkRequestBuilder<BookshelfUpdateWorker>()
                .setConstraints(constraints)
                .setInitialDelay(safeDelay, TimeUnit.SECONDS)
                .setInputData(input)
                .build()
            WorkManager.getInstance(context).enqueueUniqueWork(
                TEST_WORK_NAME,
                ExistingWorkPolicy.REPLACE,
                request
            )
            true
        } catch (_: Throwable) {
            false
        }
    }

    fun getBackgroundStatus(context: Context): Map<String, Any?> {
        val p = prefs(context)
        var workState = "NONE"
        var nextRunAtMs = 0L
        try {
            val infos = WorkManager.getInstance(context)
                .getWorkInfosForUniqueWork(WORK_NAME)
                .get(3, TimeUnit.SECONDS)
            val active = infos.firstOrNull {
                it.state == WorkInfo.State.ENQUEUED || it.state == WorkInfo.State.RUNNING
            } ?: infos.firstOrNull()
            if (active != null) {
                workState = active.state.name
                nextRunAtMs = active.nextScheduleTimeMillis
            }
        } catch (_: Throwable) {
            workState = "UNKNOWN"
        }

        return mapOf(
            "workState" to workState,
            "nextRunAtMs" to nextRunAtMs,
            "lastRunAtMs" to p.getLong(KEY_LAST_RUN_AT, 0L),
            "lastStatus" to (p.getString(KEY_LAST_STATUS, "") ?: ""),
            "lastSummary" to (p.getString(KEY_LAST_SUMMARY, "") ?: ""),
            "runCount" to p.getInt(KEY_RUN_COUNT, 0),
            "lastNotifiedAtMs" to p.getLong(KEY_LAST_NOTIFIED_AT, 0L),
            "hasNotificationPermission" to hasNotificationPermission(context),
            "isBatteryOptimizationIgnored" to isBatteryOptimizationIgnored(context)
        )
    }
}
