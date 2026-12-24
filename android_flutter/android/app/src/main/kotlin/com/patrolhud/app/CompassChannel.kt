package com.patrolhud.app

import android.app.Activity
import android.content.Context
import android.hardware.GeomagneticField
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import android.hardware.display.DisplayManager
import android.view.Display
import android.view.Surface
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import kotlin.math.atan2

/** Heading of the phone. The sensor runs only while the app listens. */
class CompassChannel(private val activity: Activity, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler, SensorEventListener {

    private val methods = MethodChannel(messenger, "patrolhud/compass")
    private val events = EventChannel(messenger, "patrolhud/compass/events")
    private val sensors = activity.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private val displays = activity.getSystemService(Context.DISPLAY_SERVICE) as DisplayManager
    private val matrix = FloatArray(9)
    private var sink: EventChannel.EventSink? = null
    private var status = SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM

    /** True north minus magnetic north; null until the place is known. */
    private var declination: Float? = null

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    fun dispose() {
        sensors.unregisterListener(this)
        sink = null
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        if (call.method != "setLocation") {
            result.notImplemented()
            return
        }
        val lat = call.argument<Double>("lat")
        val lon = call.argument<Double>("lon")
        val altitude = call.argument<Double>("altitude") ?: 0.0
        if (lat != null && lon != null) {
            declination = GeomagneticField(
                lat.toFloat(), lon.toFloat(), altitude.toFloat(), System.currentTimeMillis()
            ).declination
        }
        result.success(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sensors.unregisterListener(this)
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_ROTATION_VECTOR)
        if (sensor == null) {
            events?.error("no_compass", "This phone has no compass", null)
            return
        }
        sink = events
        sensors.registerListener(this, sensor, SensorManager.SENSOR_DELAY_UI)
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {
        status = accuracy
    }

    override fun onSensorChanged(event: SensorEvent) {
        val out = sink ?: return
        // Some phones refuse more than four values.
        val vector = if (event.values.size > 4) event.values.copyOf(4) else event.values
        SensorManager.getRotationMatrixFromVector(matrix, vector)

        // Forward: the top of the screen plus the direction the back looks at. This works for a
        // phone that lies flat, stands upright, or anything between.
        var x = 0f
        var y = 0f
        when (displays.getDisplay(Display.DEFAULT_DISPLAY)?.rotation) {
            Surface.ROTATION_90 -> x = 1f
            Surface.ROTATION_180 -> y = -1f
            Surface.ROTATION_270 -> x = -1f
            else -> y = 1f
        }
        val z = -1f
        val east = matrix[0] * x + matrix[1] * y + matrix[2] * z
        val north = matrix[3] * x + matrix[4] * y + matrix[5] * z
        val magnetic = wrap(Math.toDegrees(atan2(east.toDouble(), north.toDouble())))
        val place = declination
        out.success(
            mapOf(
                "magnetic" to magnetic,
                "trueHeading" to if (place == null) -1.0 else wrap(magnetic + place),
                "accuracy" to accuracyDegrees(event)
            )
        )
    }

    private fun accuracyDegrees(event: SensorEvent): Double {
        if (event.values.size > 4 && event.values[4] >= 0f) {
            return Math.toDegrees(event.values[4].toDouble())
        }
        return when (status) {
            SensorManager.SENSOR_STATUS_ACCURACY_HIGH -> 10.0
            SensorManager.SENSOR_STATUS_ACCURACY_MEDIUM -> 20.0
            SensorManager.SENSOR_STATUS_ACCURACY_LOW -> 40.0
            else -> 45.0
        }
    }

    private fun wrap(degrees: Double): Double = ((degrees % 360.0) + 360.0) % 360.0
}
