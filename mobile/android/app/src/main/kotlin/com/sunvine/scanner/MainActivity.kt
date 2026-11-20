package com.sunvine.scanner

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import android.os.Bundle
import android.view.InputDevice
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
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
}
