package com.patrolhud.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var classic: ClassicBluetoothChannel? = null
    private var screen: ScreenChannel? = null
    private var compass: CompassChannel? = null
    private var gravity: GravityChannel? = null
    private var alerts: AlertsChannel? = null
    private var background: BackgroundChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        classic = ClassicBluetoothChannel(applicationContext, messenger)
        screen = ScreenChannel(this, messenger)
        compass = CompassChannel(this, messenger)
        gravity = GravityChannel(applicationContext, messenger)
        alerts = AlertsChannel(applicationContext, messenger)
        background = BackgroundChannel(applicationContext, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        classic?.dispose()
        classic = null
        screen?.dispose()
        screen = null
        compass?.dispose()
        compass = null
        gravity?.dispose()
        gravity = null
        alerts?.dispose()
        alerts = null
        background?.dispose()
        background = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
