package com.example.minimal_manga_reader

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Periodic Android WorkManager worker that boots a lightweight headless
 * FlutterEngine to execute `backgroundBookshelfUpdateEntrypoint()` in Dart,
 * reusing all existing MangaSource adapters & Hive storage even when the app
 * is completely closed.
 */
class BookshelfUpdateWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        // If MainActivity is already open in the foreground, let the foreground
        // scheduler handle periodic refreshes to avoid concurrent Hive box access.
        if (BackgroundUpdateHelper.isAppInForeground.get()) {
            return Result.success()
        }

        val completed = CompletableDeferred<Boolean>()
        var engine: FlutterEngine? = null

        try {
            withContext(Dispatchers.Main) {
                val loader = FlutterInjector.instance().flutterLoader()
                loader.startInitialization(applicationContext)
                loader.ensureInitializationComplete(applicationContext, null)

                val bundlePath = loader.findAppBundlePath()
                val headlessEngine = FlutterEngine(applicationContext)
                engine = headlessEngine

                MethodChannel(
                    headlessEngine.dartExecutor.binaryMessenger,
                    BackgroundUpdateHelper.METHOD_CHANNEL
                ).setMethodCallHandler { call, result ->
                    when (call.method) {
                        "showUpdateNotification" -> {
                            val title = call.argument<String>("title") ?: "書架有新章節更新"
                            val body = call.argument<String>("body") ?: ""
                            val count = call.argument<Int>("count") ?: 1
                            val shown = BackgroundUpdateHelper.showUpdateNotification(
                                applicationContext,
                                title,
                                body,
                                count
                            )
                            result.success(shown)
                        }

                        "hasNotificationPermission" -> {
                            result.success(
                                BackgroundUpdateHelper.hasNotificationPermission(applicationContext)
                            )
                        }

                        "completeBackgroundCheck" -> {
                            result.success(true)
                            if (!completed.isCompleted) {
                                completed.complete(true)
                            }
                        }

                        else -> result.notImplemented()
                    }
                }

                val entrypoint = DartExecutor.DartEntrypoint(
                    bundlePath,
                    "backgroundBookshelfUpdateEntrypoint"
                )
                headlessEngine.dartExecutor.executeDartEntrypoint(entrypoint)
            }

            // Cap background execution to 2 minutes so WorkManager always stays battery-friendly.
            withTimeoutOrNull(120_000L) {
                completed.await()
            }
        } catch (_: Exception) {
            return Result.retry()
        } finally {
            val toDestroy = engine
            if (toDestroy != null) {
                withContext(Dispatchers.Main) {
                    try {
                        toDestroy.destroy()
                    } catch (_: Exception) {}
                }
            }
        }

        return Result.success()
    }
}
