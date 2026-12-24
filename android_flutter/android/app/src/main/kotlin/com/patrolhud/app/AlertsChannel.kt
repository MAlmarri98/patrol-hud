package com.patrolhud.app

import android.Manifest
import android.app.ActivityManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.AudioFormat
import android.media.AudioTrack
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.VibrationEffect
import android.os.Vibrator
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.PI
import kotlin.math.min
import kotlin.math.sin

/**
 * Alert notifications. While the app is open it plays its own beep and vibrates; in the background
 * the notification makes the sound.
 */
class AlertsChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val methods = MethodChannel(messenger, "patrolhud/alerts")
    private val manager =
        context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private val handler = Handler(Looper.getMainLooper())
    private var track: AudioTrack? = null

    init {
        methods.setMethodCallHandler(this)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(QUIET, "Alerts while open", NotificationManager.IMPORTANCE_HIGH)
                    .apply {
                        setSound(null, null)
                        enableVibration(false)
                    }
            )
            manager.createNotificationChannel(
                NotificationChannel(LOUD, "Alerts", NotificationManager.IMPORTANCE_HIGH)
                    .apply { enableVibration(true) }
            )
        }
    }

    fun dispose() {
        methods.setMethodCallHandler(null)
        handler.removeCallbacksAndMessages(null)
        releaseTrack()
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        when (call.method) {
            "post" -> {
                val critical = call.argument<Boolean>("critical") ?: false
                val open = isAppOpen()
                try {
                    if (id != null) {
                        post(
                            id,
                            call.argument<String>("title") ?: "",
                            call.argument<String>("body") ?: "",
                            open
                        )
                    }
                    if (open) {
                        vibrate(critical)
                        beep(critical)
                    }
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("alert_failed", e.message, null)
                }
            }
            "cancel" -> {
                if (id != null) manager.cancel(id, NOTIFICATION_ID)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun isAppOpen(): Boolean {
        val info = ActivityManager.RunningAppProcessInfo()
        ActivityManager.getMyMemoryState(info)
        return info.importance == ActivityManager.RunningAppProcessInfo.IMPORTANCE_FOREGROUND
    }

    private fun post(id: String, title: String, body: String, open: Boolean) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
            PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, if (open) QUIET else LOUD)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context)
                .setPriority(Notification.PRIORITY_HIGH)
                .setDefaults(if (open) 0 else Notification.DEFAULT_ALL)
        }
        builder
            .setSmallIcon(android.R.drawable.stat_sys_warning)
            .setContentTitle(title)
            .setContentText(body)
            .setCategory(Notification.CATEGORY_ALARM)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .setAutoCancel(true)
        openAppIntent(context)?.let { builder.setContentIntent(it) }
        manager.notify(id, NOTIFICATION_ID, builder.build())
    }

    private fun vibrate(critical: Boolean) {
        @Suppress("DEPRECATION")
        val vibrator = context.getSystemService(Context.VIBRATOR_SERVICE) as? Vibrator ?: return
        val pattern =
            if (critical) longArrayOf(0, 180, 120, 180, 120, 180) else longArrayOf(0, 180)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            vibrator.vibrate(VibrationEffect.createWaveform(pattern, -1))
        } else {
            @Suppress("DEPRECATION")
            vibrator.vibrate(pattern, -1)
        }
    }

    /** One 880 Hz tone for a warning, three 1320 Hz tones for critical. */
    private fun beep(critical: Boolean) {
        handler.removeCallbacksAndMessages(null)
        releaseTrack()
        val samples = tone(if (critical) 1320.0 else 880.0, if (critical) 3 else 1)
        val next = AudioTrack.Builder()
            .setAudioAttributes(
                AudioAttributes.Builder()
                    .setUsage(AudioAttributes.USAGE_ASSISTANCE_NAVIGATION_GUIDANCE)
                    .setContentType(AudioAttributes.CONTENT_TYPE_SONIFICATION)
                    .build()
            )
            .setAudioFormat(
                AudioFormat.Builder()
                    .setSampleRate(RATE)
                    .setEncoding(AudioFormat.ENCODING_PCM_16BIT)
                    .setChannelMask(AudioFormat.CHANNEL_OUT_MONO)
                    .build()
            )
            .setTransferMode(AudioTrack.MODE_STATIC)
            .setBufferSizeInBytes(samples.size * 2)
            .build()
        track = next
        next.write(samples, 0, samples.size)
        next.play()
        handler.postDelayed({ releaseTrack() }, samples.size * 1000L / RATE + 500L)
    }

    private fun releaseTrack() {
        track?.release()
        track = null
    }

    private fun tone(frequency: Double, count: Int): ShortArray {
        val length = (0.18 * RATE).toInt()
        val gap = (0.12 * RATE).toInt()
        val fade = 0.010 * RATE
        val out = ShortArray(count * (length + gap))
        for (n in 0 until count) {
            val start = n * (length + gap)
            for (i in 0 until length) {
                val envelope = min(1.0, min(i, length - i) / fade)
                val value = sin(2.0 * PI * frequency * i / RATE) * envelope * 0.8 * 32767.0
                out[start + i] = value.toInt().toShort()
            }
        }
        return out
    }

    companion object {
        private const val QUIET = "alerts_open"
        private const val LOUD = "alerts"
        private const val NOTIFICATION_ID = 2
        private const val RATE = 22050

        /** Opens the app where it was left. */
        fun openAppIntent(context: Context): PendingIntent? {
            val intent = context.packageManager.getLaunchIntentForPackage(context.packageName)
                ?: return null
            return PendingIntent.getActivity(
                context, 0, intent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        }
    }
}
