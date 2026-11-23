package com.sunvine.scanner

import android.content.Context
import android.content.ContentValues
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.provider.MediaStore
import android.view.InputDevice
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        MethodChannel(
            messenger,
            "sunvine/master-workbook",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "populate" -> {
                        val snapshot = requireNotNull(call.arguments as? Map<*, *>)
                        val template = assets.open("master_stock_template.xlsx").use { MasterWorkbook.copy(it) }
                        result.success(MasterWorkbook.populate(
                            template,
                            snapshot["inward"] as List<*>,
                            snapshot["outward"] as List<*>,
                            snapshot["warehouse_name"] as? String
                        ))
                    }
                    "save" -> {
                        val bytes = requireNotNull(call.arguments as? ByteArray)
                        result.success(if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) saveWorkbook(bytes) else null)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: IllegalArgumentException) {
                result.error("WORKBOOK_EXPORT", e.message ?: "The stock export could not be completed.", null)
            } catch (_: Exception) {
                result.error("WORKBOOK_EXPORT", "The workbook could not be generated or saved.", null)
            }
        }
        MethodChannel(
            messenger,
            "sunvine/installation-key",
            io.flutter.plugin.common.StandardMethodCodec.INSTANCE,
            messenger.makeBackgroundTaskQueue()
        ).setMethodCallHandler { call, result ->
            try {
                val key = InstallationKey()
                when (call.method) {
                    "enroll" -> result.success(key.enroll(requireNotNull(call.arguments as? ByteArray)))
                    "sign" -> result.success(key.sign(requireNotNull(call.arguments as? ByteArray)))
                    else -> result.notImplemented()
                }
            } catch (_: Exception) {
                result.error("INSTALLATION_KEY", "Could not prepare this Android installation for verification.", null)
            }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "sunvine/keyboard")
            .setMethodCallHandler { call, result ->
                if (call.method != "hasScannerKeyboard") {
                    result.notImplemented()
                } else {
                    val scannerConnected = InputDevice.getDeviceIds().any { id ->
                        val device = InputDevice.getDevice(id)
                        device != null && !device.isVirtual &&
                            device.supportsSource(InputDevice.SOURCE_KEYBOARD) &&
                            (device.name.trim().lowercase().removeSuffix(" keyboard") ==
                                "barcode scanner hid" ||
                                device.name.contains("Calculas", ignoreCase = true))
                    }
                    result.success(scannerConnected)
                }
            }
        val connectivity = getSystemService(Context.CONNECTIVITY_SERVICE) as ConnectivityManager
        EventChannel(flutterEngine.dartExecutor.binaryMessenger, "sunvine/network")
            .setStreamHandler(object : EventChannel.StreamHandler {
                private var callback: ConnectivityManager.NetworkCallback? = null
                private var sink: EventChannel.EventSink? = null
                private var lastStatus: Boolean? = null

                override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
                    sink = events
                    val listener = object : ConnectivityManager.NetworkCallback() {
                        override fun onAvailable(network: Network) = scheduleStatus()
                        override fun onLost(network: Network) = scheduleStatus()
                        override fun onCapabilitiesChanged(
                            network: Network,
                            capabilities: NetworkCapabilities
                        ) = scheduleStatus()

                        private fun scheduleStatus() {
                            runOnUiThread {
                                if (callback === this) publishStatus()
                            }
                        }
                    }
                    try {
                        connectivity.registerDefaultNetworkCallback(listener)
                        callback = listener
                        publishStatus()
                    } catch (_: RuntimeException) {
                        sink?.error("NETWORK_MONITOR", "Could not observe the default network.", null)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    callback?.let(connectivity::unregisterNetworkCallback)
                    callback = null
                    sink = null
                    lastStatus = null
                }

                private fun publishStatus() {
                    val capabilities = connectivity.activeNetwork?.let(connectivity::getNetworkCapabilities)
                    val online = capabilities?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
                    if (online == lastStatus) return
                    lastStatus = online
                    sink?.success(online)
                }
            })
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            // Flutter takes over with the same centered mark on its first frame.
            splashScreen.setOnExitAnimationListener { it.remove() }
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun saveWorkbook(bytes: ByteArray): String {
        val filename = "Sunvine_Master_Stock_${System.currentTimeMillis()}.xlsx"
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, filename)
            put(MediaStore.Downloads.MIME_TYPE, "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet")
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: error("Could not create download.")
        try {
            checkNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) }
            val published = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
            check(contentResolver.update(uri, published, null, null) == 1)
            return filename
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }
}
