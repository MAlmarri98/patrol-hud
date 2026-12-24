package com.patrolhud.app

import android.content.Context
import android.hardware.Sensor
import android.hardware.SensorEvent
import android.hardware.SensorEventListener
import android.hardware.SensorManager
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel

/** Gravity without braking and cornering, in m/s2. Dart side: motion_source.dart. */
class GravityChannel(context: Context, messenger: BinaryMessenger) :
    EventChannel.StreamHandler, SensorEventListener {

    private val events = EventChannel(messenger, "patrolhud/gravity/events")
    private val sensors = context.getSystemService(Context.SENSOR_SERVICE) as SensorManager
    private var sink: EventChannel.EventSink? = null

    init {
        events.setStreamHandler(this)
    }

    fun dispose() {
        sensors.unregisterListener(this)
        sink = null
        events.setStreamHandler(null)
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sensors.unregisterListener(this)
        val sensor = sensors.getDefaultSensor(Sensor.TYPE_GRAVITY)
        if (sensor == null || !sensors.registerListener(this, sensor, PERIOD_MICROS)) {
            events?.error("no_gravity", "This phone has no gravity sensor", null)
            return
        }
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sensors.unregisterListener(this)
        sink = null
    }

    override fun onAccuracyChanged(sensor: Sensor?, accuracy: Int) {}

    override fun onSensorChanged(event: SensorEvent) {
        val v = event.values
        sink?.success(doubleArrayOf(v[0].toDouble(), v[1].toDouble(), v[2].toDouble()))
    }

    private companion object {
        const val PERIOD_MICROS = 33_000
    }
}
