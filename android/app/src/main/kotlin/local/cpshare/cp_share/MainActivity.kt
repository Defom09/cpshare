package local.cpshare.cp_share

import android.Manifest
import android.app.*
import android.content.*
import android.content.pm.PackageManager
import android.graphics.drawable.Icon
import android.os.Build
import android.provider.Settings
import android.service.quicksettings.TileService
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        ShareRuntime.activity = this
        ShareRuntime.pendingInbox = ShareRuntime.pendingInbox || intent.getBooleanExtra("inbox", false)
        return ShareRuntime.engine(context)
    }

    override fun shouldDestroyEngineWithHost() = false

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        if (intent.getBooleanExtra("inbox", false)) {
            ShareRuntime.openInbox()
            intent.removeExtra("inbox")
        }
    }

    override fun onResume() {
        super.onResume()
        ShareRuntime.activity = this
        ShareRuntime.deliverPendingInbox()
        intent.removeExtra("inbox")
        ShareRuntime.updateService(this)
    }

    override fun onDestroy() {
        if (ShareRuntime.activity === this) ShareRuntime.activity = null
        super.onDestroy()
    }
}

/** Owns one engine across Activity recreation, while the paired service receives. */
object ShareRuntime {
    var activity: MainActivity? = null
    var paired = false
    var online = false
    var pendingInbox = false
    private var ready = false
    private var cachedEngine: FlutterEngine? = null
    private var channel: MethodChannel? = null

    fun engine(context: Context): FlutterEngine {
        cachedEngine?.let { return it }
        val app = context.applicationContext
        val engine = FlutterEngine(app)
        cachedEngine = engine
        createChannels(app)
        channel = MethodChannel(engine.dartExecutor.binaryMessenger, "local.cpshare/system")
        channel!!.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "initialize" -> {
                        ready = true
                        if (Build.VERSION.SDK_INT >= 33 && app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            activity?.requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 73)
                        }
                        result.success(pendingInbox)
                        pendingInbox = false
                    }
                    "saveDownload" -> {
                        if (Build.VERSION.SDK_INT < 29) {
                            result.error("legacy_storage", "Use the Save As dialog", null)
                        } else {
                            val path = call.argument<String>("path") ?: error("Missing file")
                            val name = call.argument<String>("name") ?: "file.bin"
                            val mime = call.argument<String>("mime") ?: "application/octet-stream"
                            Thread {
                                var uri: android.net.Uri? = null
                                try {
                                    val values = ContentValues().apply {
                                        put(android.provider.MediaStore.Downloads.DISPLAY_NAME, name)
                                        put(android.provider.MediaStore.Downloads.MIME_TYPE, mime)
                                        put(android.provider.MediaStore.Downloads.RELATIVE_PATH, "Download/CP Share")
                                        put(android.provider.MediaStore.Downloads.IS_PENDING, 1)
                                    }
                                    uri = app.contentResolver.insert(android.provider.MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
                                        ?: error("Could not create download")
                                    app.contentResolver.openOutputStream(uri!!)?.use { output ->
                                        java.io.File(path).inputStream().use { input -> input.copyTo(output) }
                                    } ?: error("Could not write download")
                                    values.clear()
                                    values.put(android.provider.MediaStore.Downloads.IS_PENDING, 0)
                                    app.contentResolver.update(uri!!, values, null, null)
                                    val actualName = app.contentResolver.query(uri!!,
                                        arrayOf(android.provider.MediaStore.Downloads.DISPLAY_NAME), null, null, null)?.use { cursor ->
                                        if (cursor.moveToFirst()) cursor.getString(0) else name
                                    } ?: name
                                    android.os.Handler(android.os.Looper.getMainLooper()).post {
                                        result.success("Downloads/CP Share/$actualName")
                                    }
                                } catch (error: Exception) {
                                    runCatching { uri?.let { app.contentResolver.delete(it, null, null) } }
                                    android.os.Handler(android.os.Looper.getMainLooper()).post {
                                        result.error("download_failed", error.message, null)
                                    }
                                }
                            }.start()
                        }
                    }
                    "notify" -> {
                        val id = call.argument<String>("id") ?: "transfer"
                        val title = call.argument<String>("title") ?: "New transfer"
                        val body = call.argument<String>("body") ?: ""
                        if (Build.VERSION.SDK_INT < 33 || app.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED) {
                            val notification = builder(app, "transfers")
                                .setSmallIcon(R.drawable.ic_share)
                                .setContentTitle(title).setContentText(body)
                                .setStyle(Notification.BigTextStyle().bigText(body))
                                .setContentIntent(launchIntent(app, true))
                                .setAutoCancel(true)
                                .setVisibility(Notification.VISIBILITY_PRIVATE)
                                .setPriority(Notification.PRIORITY_HIGH).build()
                            app.getSystemService(NotificationManager::class.java).notify(id, 2, notification)
                        }
                        result.success(null)
                    }
                    "connection" -> {
                        paired = call.argument<Boolean>("paired") == true
                        online = call.argument<Boolean>("online") == true
                        updateService(app)
                        if (Build.VERSION.SDK_INT >= 24) TileService.requestListeningState(app, ComponentName(app, ShareTileService::class.java))
                        result.success(null)
                    }
                    "addQuickAccess" -> {
                        val host = activity
                        if (Build.VERSION.SDK_INT >= 33 && host != null) {
                            host.getSystemService(android.app.StatusBarManager::class.java).requestAddTileService(
                                ComponentName(app, ShareTileService::class.java), "CP Share",
                                Icon.createWithResource(app, R.drawable.ic_share), host.mainExecutor
                            ) { status ->
                                result.success(when (status) {
                                    android.app.StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ADDED -> "CP Share added to Quick Settings."
                                    android.app.StatusBarManager.TILE_ADD_REQUEST_RESULT_TILE_ALREADY_ADDED -> "CP Share is already in Quick Settings."
                                    else -> "Open Quick Settings, tap Edit, then add CP Share."
                                })
                            }
                        } else result.success("Open Quick Settings, tap Edit, then add CP Share.")
                    }
                    "notificationSettings" -> {
                        val intent = if (Build.VERSION.SDK_INT >= 26) Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS).putExtra(Settings.EXTRA_APP_PACKAGE, app.packageName)
                            else Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, android.net.Uri.parse("package:${app.packageName}"))
                        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                        app.startActivity(intent)
                        result.success("Enable notifications for incoming transfers.")
                    }
                    else -> result.notImplemented()
                }
            } catch (error: Exception) {
                result.error("system", error.message, null)
            }
        }
        engine.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return engine
    }

    fun deliverPendingInbox() {
        if (ready && pendingInbox) {
            pendingInbox = false
            openInbox()
        }
    }

    fun openInbox() {
        if (ready) channel?.invokeMethod("openInbox", null) else pendingInbox = true
    }

    fun updateService(context: Context) {
        val intent = Intent(context, ShareConnectionService::class.java)
        if (paired) {
            // A new service must start while the Activity is visible; an existing
            // service keeps the same engine alive when the window is backgrounded.
            if (!ShareConnectionService.running && activity == null) return
            if (Build.VERSION.SDK_INT >= 26) context.startForegroundService(intent) else context.startService(intent)
        } else context.stopService(intent)
    }

    fun launchIntent(context: Context, inbox: Boolean = false): PendingIntent {
        val intent = Intent(context, MainActivity::class.java)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_CLEAR_TOP or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            .putExtra("inbox", inbox)
        return PendingIntent.getActivity(context, if (inbox) 1 else 0, intent, PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
    }

    @Suppress("DEPRECATION")
    fun builder(context: Context, channel: String): Notification.Builder =
        if (Build.VERSION.SDK_INT >= 26) Notification.Builder(context, channel) else Notification.Builder(context)

    fun createChannels(context: Context) {
        if (Build.VERSION.SDK_INT >= 26) {
            val manager = context.getSystemService(NotificationManager::class.java)
            manager.createNotificationChannel(NotificationChannel("transfers", "Received transfers", NotificationManager.IMPORTANCE_HIGH))
            manager.createNotificationChannel(NotificationChannel("connection", "Device connection", NotificationManager.IMPORTANCE_LOW))
        }
    }
}
