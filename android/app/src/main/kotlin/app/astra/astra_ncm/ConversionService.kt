package app.astra.astra_ncm

import android.app.*
import android.content.Intent
import android.content.pm.ServiceInfo
import android.os.*
import io.flutter.plugin.common.MethodChannel

/** Keeps the cached Flutter engine's queue alive while the activity is hidden. */
class ConversionService : Service() {
    companion object {
        var channel: MethodChannel? = null
        const val CHANNEL = "astra_processing"
        const val ID = 1201
        const val STOP = "app.astra.STOP"
        const val PAUSE = "app.astra.PAUSE"
        const val RESUME = "app.astra.RESUME"
    }
    private var wakeLock: PowerManager.WakeLock? = null
    override fun onBind(intent: Intent?) = null
    override fun onCreate() {
        super.onCreate()
        if (Build.VERSION.SDK_INT >= 26) {
            getSystemService(NotificationManager::class.java).createNotificationChannel(
                NotificationChannel(CHANNEL, "音乐处理进度", NotificationManager.IMPORTANCE_LOW))
        }
        wakeLock = (getSystemService(POWER_SERVICE) as PowerManager).newWakeLock(
            PowerManager.PARTIAL_WAKE_LOCK, "AstraNCM:conversion").apply {
                setReferenceCounted(false); acquire(6 * 60 * 60 * 1000L)
            }
    }
    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        if (intent?.action == STOP) {
            channel?.invokeMethod("stopFromNotification", null)
            return START_NOT_STICKY
        }
        if (intent?.action == PAUSE) {
            channel?.invokeMethod("pauseFromNotification", null)
            return START_NOT_STICKY
        }
        val pause = PendingIntent.getService(this, 3,
            Intent(this, ConversionService::class.java).setAction(PAUSE),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val open = PendingIntent.getActivity(this, 1,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val stop = PendingIntent.getService(this, 2,
            Intent(this, ConversionService::class.java).setAction(STOP),
            PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, CHANNEL) else Notification.Builder(this)
        val notification = builder.setSmallIcon(android.R.drawable.stat_sys_upload)
            .setContentTitle("AstraNCM · 音乐处理")
            .setContentText(intent?.getStringExtra("text") ?: "正在准备，可切换应用或锁屏")
            .setContentIntent(open).setOngoing(true).setOnlyAlertOnce(true)
            .setProgress(100, intent?.getIntExtra("progress", 0) ?: 0, false)
            .addAction(Notification.Action.Builder(null, "暂停", pause).build())
            .addAction(Notification.Action.Builder(null, "停止", stop).build()).build()
        if (Build.VERSION.SDK_INT >= 29) {
            val type = if (Build.VERSION.SDK_INT >= 35) ServiceInfo.FOREGROUND_SERVICE_TYPE_MEDIA_PROCESSING else ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC
            startForeground(ID, notification, type)
        } else startForeground(ID, notification)
        return START_NOT_STICKY
    }
    override fun onTimeout(startId: Int, fgsType: Int) {
        channel?.invokeMethod("backgroundTimeout", null)
        stopSelf()
    }
    override fun onDestroy() {
        if (wakeLock?.isHeld == true) wakeLock?.release()
        stopForeground(STOP_FOREGROUND_DETACH)
        super.onDestroy()
    }
}
