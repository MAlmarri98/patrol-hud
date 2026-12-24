package com.patrolhud.app

import android.content.Context
import android.content.Intent
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel

/** Starts and stops the service that keeps the connection alive in the background. */
class BackgroundChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler {

    private val methods = MethodChannel(messenger, "patrolhud/background")
    private val service = Intent(context, ConnectionService::class.java)

    init {
        methods.setMethodCallHandler(this)
    }

    fun dispose() {
        methods.setMethodCallHandler(null)
        // Without the app there is no connection to keep.
        context.stopService(service)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> {
                try {
                    // Not startForegroundService: that one ends the app when Android refuses the
                    // service. A connection is started from the open app, where this is allowed.
                    context.startService(service)
                    result.success(null)
                } catch (e: RuntimeException) {
                    result.error("background_failed", e.message, null)
                }
            }
            "stop" -> {
                context.stopService(service)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }
}
