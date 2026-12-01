package io.github.ccch1mneyyy.dsh_app.runtime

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
import android.os.PowerManager
import io.github.ccch1mneyyy.dsh_app.BuildConfig
import io.github.ccch1mneyyy.dsh_app.MainActivity
import io.github.ccch1mneyyy.dsh_app.R
import io.github.ccch1mneyyy.dsh_app.i18n.AppStrings

/**
 * Keeps `codebuddy --serve` alive while the app is in the background — the job
 * [DshService] does for `dsh web`, for the same reason: a server that dies with the
 * launcher is not an engine.
 *
 * It owns exactly three things: the foreground notification, the partial wake lock, and
 * the recovery hint ([CodeBuddyWanted]) that lets the system bring this service back
 * after the process was killed. The engine stays in [CodeBuddyController]; this class
 * starts a process only when it has been recreated, and then only through the controller.
 */
class CodeBuddyService : Service() {

    private var wakeLock: PowerManager.WakeLock? = null

    override fun onBind(intent: Intent?): IBinder? = null

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        when (intent?.action) {
            ACTION_STOP -> {
                // From the notification: the person asked this engine to stop.
                CodeBuddyWanted.clear(this)
                CodeBuddyController.get(this).stop { }
                finish(startId)
                return START_NOT_STICKY
            }
            ACTION_DISMISS -> {
                // The engine ended (stopped from the page, or it exited): drop the carrier.
                finish(startId)
                return START_NOT_STICKY
            }
            ACTION_START, null -> {
                // No intent: the system recreated this service after the process died.
                val recreated = intent == null
                if (recreated && !CodeBuddyWanted.read(this)) {
                    // Nothing was running: there is nothing to bring back.
                    finish(startId)
                    return START_NOT_STICKY
                }
                ensureChannel(this)
                // The controller is about to start the process (or, when recreated, is
                // asked to just below), so the first line says 正在启动.
                foreground(buildNotification(this, "starting"))
                running = true
                acquireWakeLock()
                if (recreated) {
                    // The port the run had; `start` still has to see the server answer
                    // before anything calls this engine running.
                    CodeBuddyController.get(this).start(CodeBuddyWanted.port(this), { _, _ -> })
                }
            }
        }
        return if (running) START_STICKY else START_NOT_STICKY
    }

    override fun onDestroy() {
        running = false
        releaseWakeLock()
        super.onDestroy()
    }

    private fun finish(startId: Int) {
        running = false
        releaseWakeLock()
        stopForegroundCompat()
        stopSelf(startId)
    }

    private fun foreground(notification: Notification) {
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) {
            startForeground(NOTIFICATION_ID, notification)
            return
        }
        val type = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            ServiceInfo.FOREGROUND_SERVICE_TYPE_SPECIAL_USE
        } else ServiceInfo.FOREGROUND_SERVICE_TYPE_NONE
        startForeground(NOTIFICATION_ID, notification, type)
    }

    private fun acquireWakeLock() {
        if (wakeLock?.isHeld == true) return
        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
        wakeLock = pm.newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "dsh-app:codebuddy").apply {
            setReferenceCounted(false)
            acquire()
        }
    }

    private fun releaseWakeLock() {
        wakeLock?.let { if (it.isHeld) it.release() }
        wakeLock = null
    }

    private fun stopForegroundCompat() {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) stopForeground(STOP_FOREGROUND_REMOVE)
        else @Suppress("DEPRECATION") stopForeground(true)
    }

    companion object {
        // Derived, never written out: two packages of this app coexist.  [coexok]
        val ACTION_START = BuildConfig.APPLICATION_ID + ".CODEBUDDY_START"
        val ACTION_STOP = BuildConfig.APPLICATION_ID + ".CODEBUDDY_STOP"
        private val ACTION_DISMISS = BuildConfig.APPLICATION_ID + ".CODEBUDDY_DISMISS"
        private const val CHANNEL_ID = "codebuddy-runtime"
        private const val NOTIFICATION_ID = 4599

        @Volatile private var running = false

        /** The service is in the foreground, so the app process is not reclaimable. */
        val isRunning: Boolean get() = running

        /** Calls the service up when it is not already carrying this engine. */
        fun ensureRunning(context: Context) {
            if (running) return
            val intent = Intent(context, CodeBuddyService::class.java).setAction(ACTION_START)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) context.startForegroundService(intent)
            else context.startService(intent)
        }

        /** The engine gave up its run: the carrier goes with it. */
        fun dismiss(context: Context) {
            if (!running) return
            context.startService(Intent(context, CodeBuddyService::class.java).setAction(ACTION_DISMISS))
        }

        /** Redraws the line while the run changes phase (starting → running → stopping). */
        fun update(context: Context, phase: String?) {
            if (!running) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.notify(NOTIFICATION_ID, buildNotification(context, phase))
        }

        private fun ensureChannel(context: Context) {
            if (Build.VERSION.SDK_INT < Build.VERSION_CODES.O) return
            val nm = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
            nm.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    AppStrings.get(context, R.string.codebuddy_service_channel),
                    NotificationManager.IMPORTANCE_LOW,
                ).apply {
                    description = AppStrings.get(context, R.string.codebuddy_service_channel_description)
                    setShowBadge(false)
                },
            )
        }

        private fun buildNotification(context: Context, phase: String? = null): Notification {
            val text = when (phase) {
                "starting" -> AppStrings.get(context, R.string.codebuddy_service_starting)
                "stopping" -> AppStrings.get(context, R.string.service_stopping)
                else -> AppStrings.get(context, R.string.codebuddy_service_running)
            }
            val open = PendingIntent.getActivity(
                context, 0, Intent(context, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val stop = PendingIntent.getService(
                context, 1, Intent(context, CodeBuddyService::class.java).setAction(ACTION_STOP),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                Notification.Builder(context, CHANNEL_ID)
            } else {
                @Suppress("DEPRECATION") Notification.Builder(context)
            }
            return builder
                .setSmallIcon(R.drawable.ic_stat_dsh)
                .setContentTitle(AppStrings.APP_NAME)
                .setContentText(text)
                .setOngoing(true)
                .setContentIntent(open)
                .addAction(Notification.Action.Builder(null, AppStrings.get(context, R.string.service_stop), stop).build())
                .build()
        }
    }
}

/**
 * The port the last run was asked for — the only thing recovery needs, and a hint rather
 * than an authorization: `start` still has to see `/api/v1/info` answer before anything
 * calls the engine running. Zero means "nothing was running".
 */
internal object CodeBuddyWanted {
    private const val PREFS = "codebuddy"
    private const val KEY = "wantedPort"

    fun read(context: Context): Boolean = port(context) > 0

    fun port(context: Context): Int = runCatching {
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).getInt(KEY, 0)
    }.getOrDefault(0)

    fun remember(context: Context, port: Int) {
        runCatching { context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().putInt(KEY, port).apply() }
    }

    fun clear(context: Context) {
        runCatching { context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().remove(KEY).apply() }
    }
}
