package com.patrolhud.app

import android.annotation.SuppressLint
import android.bluetooth.BluetoothAdapter
import android.bluetooth.BluetoothDevice
import android.bluetooth.BluetoothManager
import android.bluetooth.BluetoothSocket
import android.content.Context
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.IOException
import java.util.UUID
import java.util.concurrent.Executors
import java.util.concurrent.RejectedExecutionException
import kotlin.concurrent.thread

/**
 * One Bluetooth Classic serial connection. Dart side: classic_transport.dart, which asks for the
 * permission first.
 */
@SuppressLint("MissingPermission")
class ClassicBluetoothChannel(private val context: Context, messenger: BinaryMessenger) :
    MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val methods = MethodChannel(messenger, "patrolhud/classic")
    private val events = EventChannel(messenger, "patrolhud/classic/events")
    private val main = Handler(Looper.getMainLooper())
    private val writer = Executors.newSingleThreadExecutor()
    private var sink: EventChannel.EventSink? = null

    /** The current connection. Used on the main thread only. */
    private var link: Link? = null

    /** One connection attempt and its socket. */
    private class Link(val session: Int) {
        private var socket: BluetoothSocket? = null
        private var closed = false

        val isClosed: Boolean
            @Synchronized get() = closed

        /** Keeps the socket so close() can end a blocked connect or read. */
        @Synchronized
        fun use(next: BluetoothSocket): Boolean {
            if (closed) return false
            socket = next
            return true
        }

        @Synchronized
        fun current(): BluetoothSocket? = if (closed) null else socket

        fun close() {
            val old = synchronized(this) {
                closed = true
                socket.also { socket = null }
            }
            closeQuietly(old)
        }
    }

    init {
        methods.setMethodCallHandler(this)
        events.setStreamHandler(this)
    }

    fun dispose() {
        methods.setMethodCallHandler(null)
        events.setStreamHandler(null)
        sink = null
        link?.close()
        link = null
        writer.shutdown()
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
    }

    override fun onCancel(arguments: Any?) {
        sink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        try {
            when (call.method) {
                "sdk" -> result.success(Build.VERSION.SDK_INT)
                "paired" -> result.success(paired())
                "open" -> open(call, result)
                "send" -> send(call, result)
                "close" -> {
                    link?.close()
                    link = null
                    result.success(null)
                }
                else -> result.notImplemented()
            }
        } catch (error: SecurityException) {
            result.error("unauthorized", "Bluetooth is not allowed", null)
        }
    }

    private fun adapter(): BluetoothAdapter? =
        (context.getSystemService(Context.BLUETOOTH_SERVICE) as? BluetoothManager)?.adapter

    private fun paired(): List<Map<String, String>> =
        adapter()?.bondedDevices.orEmpty()
            .filter { it.type != BluetoothDevice.DEVICE_TYPE_LE }
            .map { mapOf("id" to it.address, "name" to (it.name ?: "")) }

    private fun open(call: MethodCall, result: MethodChannel.Result) {
        val id = call.argument<String>("id")
        val session = call.argument<Int>("session")
        val adapter = adapter()
        if (id == null || session == null || !BluetoothAdapter.checkBluetoothAddress(id)) {
            result.error("badAddress", "Unknown adapter", null)
            return
        }
        if (adapter == null) {
            result.error("unsupported", "No Bluetooth on this phone", null)
            return
        }
        link?.close()
        val next = Link(session)
        link = next
        val device = adapter.getRemoteDevice(id)
        thread(name = "patrolhud-classic") { run(next, device, result) }
    }

    /** Connects, reports the result, then reads until the connection ends. */
    private fun run(link: Link, device: BluetoothDevice, result: MethodChannel.Result) {
        val socket = try {
            connect(link, device)
        } catch (error: Exception) {
            link.close()
            val message = if (error is SecurityException) {
                "Bluetooth is not allowed"
            } else {
                error.message ?: "Could not connect"
            }
            main.post { result.error("openFailed", message, null) }
            return
        }
        // Posted before the first bytes, so Dart always sees "open" first.
        main.post { result.success(null) }

        var reason: String? = null
        try {
            val input = socket.inputStream
            val buffer = ByteArray(1024)
            while (true) {
                val count = input.read(buffer)
                if (count < 0) break
                if (count == 0) continue
                val bytes = buffer.copyOf(count)
                post(mapOf("type" to "data", "session" to link.session, "bytes" to bytes))
            }
        } catch (error: IOException) {
            if (!link.isClosed) reason = error.message ?: "Connection lost"
        }
        link.close()
        post(mapOf("type" to "closed", "session" to link.session, "reason" to reason))
    }

    /** Some cheap adapters accept only the plain (insecure) kind, so that is tried second. */
    private fun connect(link: Link, device: BluetoothDevice): BluetoothSocket {
        val secure = device.createRfcommSocketToServiceRecord(SERIAL_PORT)
        try {
            return connect(link, secure)
        } catch (error: IOException) {
            closeQuietly(secure)
            if (link.isClosed) throw error
        }
        val plain = device.createInsecureRfcommSocketToServiceRecord(SERIAL_PORT)
        try {
            return connect(link, plain)
        } catch (error: IOException) {
            closeQuietly(plain)
            throw error
        }
    }

    private fun connect(link: Link, socket: BluetoothSocket): BluetoothSocket {
        if (!link.use(socket)) throw IOException("Closed")
        socket.connect()
        return socket
    }

    private fun post(event: Map<String, Any?>) {
        main.post { sink?.success(event) }
    }

    private fun send(call: MethodCall, result: MethodChannel.Result) {
        val bytes = call.argument<ByteArray>("bytes")
        val current = link
        if (bytes == null || current == null) {
            result.error("notConnected", "Not connected", null)
            return
        }
        try {
            writer.execute {
                try {
                    val socket = current.current() ?: throw IOException("Not connected")
                    socket.outputStream.write(bytes)
                    socket.outputStream.flush()
                    main.post { result.success(null) }
                } catch (error: IOException) {
                    main.post {
                        result.error("writeFailed", error.message ?: "Write failed", null)
                    }
                }
            }
        } catch (error: RejectedExecutionException) {
            result.error("notConnected", "Not connected", null)
        }
    }

    private companion object {
        val SERIAL_PORT: UUID = UUID.fromString("00001101-0000-1000-8000-00805F9B34FB")

        fun closeQuietly(socket: BluetoothSocket?) {
            try {
                socket?.close()
            } catch (ignored: IOException) {
                // Already gone.
            }
        }
    }
}
