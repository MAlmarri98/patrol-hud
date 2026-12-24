package com.patrolhud.app

import android.app.Activity
import android.content.Context
import android.content.pm.ActivityInfo
import android.hardware.display.DisplayManager
import android.os.Handler
import android.os.Looper
import android.view.Display
import android.view.Surface
import android.view.WindowManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/**
 * Keeps the screen on, sets and reports the screen direction, and puts the app in the background.
 * Dart side: screen_channel.dart.
 */
class ScreenChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, DisplayManager.DisplayListener {

    private val methods = MethodChannel(messenger, "patrolhud/screen")
    private val events = EventChannel(messenger, "patrolhud/screen/events")
    private val displays =
        activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private var sink: EventChannel.EventSink? = null
    private var lastSent: String? = null

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
        // A half turn gives no configuration change, so the display itself is watched.
        displays.registerDisplayListener(this, Handler(Looper.getMainLooper()))
    }

    fun dispose() {
        displays.unregisterDisplayListener(this)
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "setAwake" -> {
                val flag = WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON
                if (call.argument<Boolean>("on") == true) {
                    activity.window.addFlags(flag)
                } else {
                    activity.window.clearFlags(flag)
                }
                result.success(null)
            }
            "setAllowed" -> {
                val names = call.argument<List<String>>("names") ?: emptyList()
                activity.requestedOrientation = requested(names.toSet())
                result.success(null)
            }
            "moveToBack" -> result.success(activity.moveTaskToBack(true))
            "actual" -> result.success(actual())
            else -> result.notImplemented()
        }
    }

    private fun requested(names: Set<String>): Int {
        val portrait = "portrait" in names
        val left = "landscapeLeft" in names
        val right = "landscapeRight" in names
        return when {
            portrait && (left || right) -> ActivityInfo.SCREEN_ORIENTATION_USER
            left && right -> ActivityInfo.SCREEN_ORIENTATION_SENSOR_LANDSCAPE
            right -> ActivityInfo.SCREEN_ORIENTATION_LANDSCAPE
            left -> ActivityInfo.SCREEN_ORIENTATION_REVERSE_LANDSCAPE
            else -> ActivityInfo.SCREEN_ORIENTATION_PORTRAIT
        }
    }

    /** The names are the iPhone ones: "right" means the top of the phone points left. */
    private fun actual(): String {
        val rotation = displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation
        return when (rotation) {
            Surface.ROTATION_90 -> "landscapeRight"
            Surface.ROTATION_270 -> "landscapeLeft"
            else -> "portrait"
        }
    }

    private fun send() {
        val name = actual()
        if (sink == null || name == lastSent) return
        lastSent = name
        sink?.success(name)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        lastSent = null
        send()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onDisplayAdded(displayId: Int) {}

    override fun onDisplayRemoved(displayId: Int) {}

    override fun onDisplayChanged(displayId: Int) {
        if (displayId == Display.DEFAULT_DISPLAY) send()
    }
}
