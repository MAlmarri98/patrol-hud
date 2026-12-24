package com.patrolhud.app

import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine

class MainActivity : FlutterActivity() {
    private var classic: ClassicBluetoothChannel? = null
    private var screen: ScreenChannel? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        classic = ClassicBluetoothChannel(applicationContext, messenger)
        screen = ScreenChannel(this, messenger)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        classic?.dispose()
        classic = null
        screen?.dispose()
        screen = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
