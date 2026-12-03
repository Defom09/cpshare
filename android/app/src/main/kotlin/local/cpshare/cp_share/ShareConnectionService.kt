package local.cpshare.cp_share

import android.app.Service
import android.content.Intent
import android.os.IBinder

class ShareConnectionService : Service() {
    companion object { var running = false }

    override fun onCreate() {
        super.onCreate()
        running = true
        ShareRuntime.createChannels(this)
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val notification = ShareRuntime.builder(this, "connection")
            .setSmallIcon(R.drawable.ic_share)
            .setContentTitle("CP Share")
            .setContentText(if (ShareRuntime.online) "Connected · Ready to receive" else "Reconnecting to your PC…")
            .setContentIntent(ShareRuntime.launchIntent(this))
            .setOngoing(true).setOnlyAlertOnce(true).build()
        startForeground(1, notification)
        return START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        super.onDestroy()
    }
    override fun onBind(intent: Intent?): IBinder? = null
}
