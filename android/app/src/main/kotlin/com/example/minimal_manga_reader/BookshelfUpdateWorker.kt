package com.example.minimal_manga_reader

import android.content.Context
import androidx.work.CoroutineWorker
import androidx.work.WorkerParameters
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.CancellationException
import kotlinx.coroutines.CompletableDeferred
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.NonCancellable
import kotlinx.coroutines.withContext
import kotlinx.coroutines.withTimeoutOrNull

/**
 * Periodic & one-shot test Android WorkManager worker for bookshelf update checks.
 *
 * Dual-mode architecture (zero Hive dual-isolate conflicts):
 * 1. If MainActivity's FlutterEngine is currently alive in RAM (e.g. app was
 *    paused/backgrounded without swiping away), delegates straight to the live
 *    engine's `runInProcessBackgroundCheck` handler so open Hive boxes stay
 *    100% consistent and UI updates immediately.
 * 2. If the app process was cold-started by WorkManager (app closed / swiped
 *    away / phone rebooted), boots a lightweight headless FlutterEngine, runs
 *    `backgroundBookshelfUpdateEntrypoint()`, persists NEW badges & status,
 *    posts a heads-up system notification, and tears down cleanly.
 */
class BookshelfUpdateWorker(
    appContext: Context,
    params: WorkerParameters
) : CoroutineWorker(appContext, params) {

    override suspend fun doWork(): Result {
        val isTest = inputData.getBoolean("is_test", false)

        // Path 1: Main FlutterEngine is alive in this process.
        val liveChannel = BackgroundUpdateHelper.activeMainChannelRef?.get()
        if (liveChannel != null) {
            val handledInProcess = runViaLiveMainEngine(liveChannel, isTest)
            if (handledInProcess) {
                return Result.success()
            }
        }

        // Path 2: App is closed/killed -> boot headless FlutterEngine cleanly.
        return runViaHeadlessEngine(isTest)
    }

    private suspend fun runViaLiveMainEngine(
        channel: MethodChannel,
        isTest: Boolean
    ): Boolean {
        val deferred = CompletableDeferred<Boolean>()
        try {
            withContext(Dispatchers.Main) {
                channel.invokeMethod(
                    "runInProcessBackgroundCheck",
                    mapOf("isTest" to isTest),
                    object : MethodChannel.Result {
                        override fun success(result: Any?) {
                            if (!deferred.isCompleted) deferred.complete(true)
                        }

                        override fun error(
                            errorCode: String,
                            errorMessage: String?,
                            errorDetails: Any?
                        ) {
                            BackgroundUpdateHelper.recordRunResult(
                                applicationContext,
                                "error",
                                "前景引擎背景檢測失敗：$errorCode ${errorMessage ?: ""}".trim()
                            )
                            if (!deferred.isCompleted) deferred.complete(false)
                        }

                        override fun notImplemented() {
                            if (!deferred.isCompleted) deferred.complete(false)
                        }
                    }
                )
            }
            val result = withTimeoutOrNull(70_000L) { deferred.await() }
            if (result == null) {
                BackgroundUpdateHelper.recordRunResult(
                    applicationContext,
                    "timeout",
                    "背景檢測超過 70 秒逾時"
                )
                return true
            }
            return result
        } catch (ce: CancellationException) {
            throw ce
        } catch (_: Throwable) {
            return false
        }
    }

    private suspend fun runViaHeadlessEngine(isTest: Boolean): Result {
        val completed = CompletableDeferred<Boolean>()
        var engine: FlutterEngine? = null
        var recordedByDart = false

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
                            val notifIsTest = call.argument<Boolean>("isTest") ?: isTest
                            val shown = BackgroundUpdateHelper.showUpdateNotification(
                                applicationContext,
                                title,
                                body,
                                count,
                                isTest = notifIsTest
                            )
                            result.success(shown)
                        }

                        "hasNotificationPermission" -> {
                            result.success(
                                BackgroundUpdateHelper.hasNotificationPermission(applicationContext)
                            )
                        }

                        "isBackgroundTestRun" -> {
                            result.success(isTest)
                        }

                        "getHeadlessHiveDirectory" -> {
                            val dir = applicationContext.getDir(
                                "flutter",
                                Context.MODE_PRIVATE
                            ).absolutePath
                            result.success(dir)
                        }

                        "recordBackgroundRunResult" -> {
                            val status = call.argument<String>("status") ?: "ok"
                            val summary = call.argument<String>("summary") ?: ""
                            BackgroundUpdateHelper.recordRunResult(
                                applicationContext,
                                status,
                                summary
                            )
                            recordedByDart = true
                            result.success(true)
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
                    "package:minimal_manga_reader/main.dart",
                    "backgroundBookshelfUpdateEntrypoint"
                )
                headlessEngine.dartExecutor.executeDartEntrypoint(entrypoint)
            }

            // Cap headless execution to 65s (Dart soft budget finishes by 40s,
            // or 18s on 10s test runs) so Android JobScheduler never kills us mid-run.
            val finished = withTimeoutOrNull(65_000L) {
                completed.await()
            }
            if (finished == null && !recordedByDart) {
                BackgroundUpdateHelper.recordRunResult(
                    applicationContext,
                    "timeout",
                    "背景檢測超過 65 秒逾時（離線引擎）"
                )
            }
        } catch (ce: CancellationException) {
            if (!recordedByDart) {
                val reason = if (android.os.Build.VERSION.SDK_INT >= android.os.Build.VERSION_CODES.S) {
                    "code=$stopReason"
                } else {
                    "cancelled"
                }
                BackgroundUpdateHelper.recordRunResult(
                    applicationContext,
                    "cancelled",
                    "系統暫停本次背景任務（$reason），將於下個週期自動續檢"
                )
            }
            // Do NOT return Result.retry() on cancellation to avoid retry loops;
            // rethrow so WorkManager handles lifecycle cleanly.
            throw ce
        } catch (t: Throwable) {
            BackgroundUpdateHelper.recordRunResult(
                applicationContext,
                "error",
                "背景檢測啟動失敗：${t.javaClass.simpleName}: ${t.message ?: ""}".trim()
            )
            return Result.success()
        } finally {
            val toDestroy = engine
            if (toDestroy != null) {
                // NonCancellable ensures engine teardown succeeds even if the
                // CoroutineWorker job was cancelled by Android JobScheduler.
                withContext(NonCancellable + Dispatchers.Main) {
                    try {
                        toDestroy.destroy()
                    } catch (_: Throwable) {}
                }
            }
        }

        return Result.success()
    }
}
