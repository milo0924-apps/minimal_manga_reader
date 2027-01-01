package com.example.minimal_manga_reader

import android.Manifest
import android.content.Intent
import android.content.pm.ActivityInfo
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import androidx.core.app.ActivityCompat
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.lang.ref.WeakReference

class MainActivity : FlutterActivity() {
    private val channelName = "minimal_manga_reader/external_url"
    private val notifPermissionRequestCode = 44010
    private var pendingNotifPermissionResult: MethodChannel.Result? = null
    private var bgMethodChannel: MethodChannel? = null

    override fun onResume() {
        super.onResume()
        BackgroundUpdateHelper.isAppInForeground.set(true)
    }

    override fun onPause() {
        BackgroundUpdateHelper.isAppInForeground.set(false)
        super.onPause()
    }

    override fun onDestroy() {
        if (BackgroundUpdateHelper.activeMainChannelRef?.get() === bgMethodChannel) {
            BackgroundUpdateHelper.activeMainChannelRef = null
        }
        bgMethodChannel = null
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == notifPermissionRequestCode) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotifPermissionResult?.success(granted)
            pendingNotifPermissionResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        BackgroundUpdateHelper.ensureNotificationChannel(this)
        val channel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BackgroundUpdateHelper.METHOD_CHANNEL
        )
        bgMethodChannel = channel
        BackgroundUpdateHelper.activeMainChannelRef = WeakReference(channel)
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "hasNotificationPermission" -> {
                    result.success(BackgroundUpdateHelper.hasNotificationPermission(this))
                }

                "requestNotificationPermission" -> {
                    if (BackgroundUpdateHelper.hasNotificationPermission(this)) {
                        result.success(true)
                    } else if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        pendingNotifPermissionResult?.success(false)
                        pendingNotifPermissionResult = result
                        ActivityCompat.requestPermissions(
                            this,
                            arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                            notifPermissionRequestCode
                        )
                    } else {
                        result.success(true)
                    }
                }

                "schedulePeriodicCheck" -> {
                    val intervalMinutes = call.argument<Int>("intervalMinutes") ?: 360
                    val wifiOnly = call.argument<Boolean>("wifiOnly") ?: false
                    val forceUpdate = call.argument<Boolean>("forceUpdate") ?: false
                    result.success(
                        BackgroundUpdateHelper.schedulePeriodicCheck(
                            this,
                            intervalMinutes,
                            wifiOnly,
                            forceUpdate = forceUpdate
                        )
                    )
                }

                "cancelPeriodicCheck" -> {
                    result.success(BackgroundUpdateHelper.cancelPeriodicCheck(this))
                }

                "enqueueBackgroundTest" -> {
                    val delaySeconds = call.argument<Int>("delaySeconds") ?: 10
                    result.success(
                        BackgroundUpdateHelper.enqueueBackgroundTest(this, delaySeconds)
                    )
                }

                "getBackgroundStatus" -> {
                    result.success(BackgroundUpdateHelper.getBackgroundStatus(this))
                }

                "recordBackgroundRunResult" -> {
                    val status = call.argument<String>("status") ?: "ok"
                    val summary = call.argument<String>("summary") ?: ""
                    BackgroundUpdateHelper.recordRunResult(this, status, summary)
                    result.success(true)
                }

                "showUpdateNotification" -> {
                    val title = call.argument<String>("title") ?: "書架有新章節更新"
                    val body = call.argument<String>("body") ?: ""
                    val count = call.argument<Int>("count") ?: 1
                    val isTest = call.argument<Boolean>("isTest") ?: false
                    result.success(
                        BackgroundUpdateHelper.showUpdateNotification(
                            this,
                            title,
                            body,
                            count,
                            isTest = isTest
                        )
                    )
                }

                else -> result.notImplemented()
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "openUrl" -> {
                        val url = call.argument<String>("url")
                        if (url.isNullOrBlank()) {
                            result.success(false)
                            return@setMethodCallHandler
                        }
                        try {
                            val intent = Intent(Intent.ACTION_VIEW, Uri.parse(url))
                            intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                            startActivity(intent)
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    "installApk" -> {
                        val path = call.argument<String>("path")
                        if (path.isNullOrBlank()) {
                            result.success("failed")
                            return@setMethodCallHandler
                        }
                        val apkFile = File(path)
                        if (!apkFile.exists() || apkFile.length() < 1024) {
                            result.success("failed")
                            return@setMethodCallHandler
                        }
                        try {
                            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                !packageManager.canRequestPackageInstalls()
                            ) {
                                val settingsIntent = Intent(
                                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                                    Uri.parse("package:$packageName")
                                ).apply {
                                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                                }
                                startActivity(settingsIntent)
                                result.success("needs_permission")
                                return@setMethodCallHandler
                            }

                            val apkUri = FileProvider.getUriForFile(
                                this,
                                "$packageName.fileprovider",
                                apkFile
                            )
                            val installIntent = Intent(Intent.ACTION_VIEW).apply {
                                setDataAndType(apkUri, "application/vnd.android.package-archive")
                                addFlags(
                                    Intent.FLAG_GRANT_READ_URI_PERMISSION or
                                        Intent.FLAG_ACTIVITY_NEW_TASK
                                )
                            }
                            startActivity(installIntent)
                            result.success("launched")
                        } catch (e: Exception) {
                            result.success("failed")
                        }
                    }

                    "setOrientation" -> {
                        val mode = call.argument<String>("mode") ?: "unspecified"
                        try {
                            requestedOrientation = when (mode) {
                                "landscape" -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
                                "sensor_landscape" -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
                                "portrait" -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
                                else -> ActivityInfo.SCREEN_ORIENTATION_UNSPECIFIED
                            }
                            result.success(true)
                        } catch (e: Exception) {
                            result.success(false)
                        }
                    }

                    else -> result.notImplemented()
                }
            }
    }
}
