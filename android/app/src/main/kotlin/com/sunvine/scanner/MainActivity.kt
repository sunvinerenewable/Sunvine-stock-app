package com.sunvine.scanner

import android.Manifest
import android.content.ClipData
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import androidx.core.content.FileProvider
import java.io.File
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
    private var appUpdate: AppUpdate? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        flutterEngine.platformViewsController.registry.registerViewFactory(
            "sunvine/native-camera",
            NativeCameraViewFactory(this, messenger)
        )
        appUpdate = AppUpdate(this, MethodChannel(messenger, "sunvine/app-update")).also { it.bind() }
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
                        val template = assets.open("SUNVINE_MASTER_STOCK.xlsm").use { MasterWorkbook.copy(it) }
                        result.success(MasterWorkbook.populate(
                            template,
                            snapshot["inward"] as List<*>,
                            snapshot["outward"] as List<*>,
                            snapshot["warehouse_name"] as? String,
                            (snapshot["returns"] as? List<*>) ?: emptyList<Any>(),
                            (snapshot["damaged"] as? List<*>) ?: emptyList<Any>()
                        ))
                    }
                    "save" -> {
                        val bytes = requireNotNull(call.arguments as? ByteArray)
                        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q &&
                            checkSelfPermission(Manifest.permission.WRITE_EXTERNAL_STORAGE) != PackageManager.PERMISSION_GRANTED) {
                            runOnUiThread {
                                if (pendingDownload != null) {
                                    result.error("SAVE_BUSY", "A workbook save is already in progress.", null)
                                    return@runOnUiThread
                                }
                                pendingDownload = bytes to result
                                requestPermissions(arrayOf(Manifest.permission.WRITE_EXTERNAL_STORAGE), 9241)
                            }
                        } else publishAndShare(bytes, result)
                    }
                    else -> result.notImplemented()
                }
            } catch (e: IllegalArgumentException) {
                result.error("WORKBOOK_EXPORT", e.message ?: "The stock export could not be completed.", null)
            } catch (_: Exception) {
                result.error("WORKBOOK_EXPORT", "The workbook could not be generated or saved.", null)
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

    @Suppress("DEPRECATION")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        appUpdate?.onActivityResult(requestCode, resultCode)
    }

    private val workbookMime = "application/vnd.ms-excel.sheet.macroEnabled.12"
    private var pendingDownload: Pair<ByteArray, MethodChannel.Result>? = null
    private var cameraPermissionCallback: ((Boolean) -> Unit)? = null

    fun registerCameraPermissionCallback(callback: (Boolean) -> Unit) {
        cameraPermissionCallback = callback
    }

    fun unregisterCameraPermissionCallback(callback: (Boolean) -> Unit) {
        if (cameraPermissionCallback === callback) {
            cameraPermissionCallback = null
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == NativeCameraView.CAMERA_PERMISSION_REQUEST_CODE) {
            val granted = grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED
            cameraPermissionCallback?.invoke(granted)
            return
        }
        if (requestCode != 9241) return
        val pending = pendingDownload ?: return
        pendingDownload = null
        if (grantResults.firstOrNull() != PackageManager.PERMISSION_GRANTED) {
            pending.second.error("DOWNLOAD_PERMISSION", "Allow storage access to save to Downloads.", null)
        } else Thread { publishAndShare(pending.first, pending.second) }.start()
    }

    private fun publishAndShare(bytes: ByteArray, result: MethodChannel.Result) {
        try {
            val filename = "Sunvine_Master_Stock_${System.currentTimeMillis()}.xlsm"
            val uri = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) saveWorkbook(bytes, filename) else {
                val dir = Environment.getExternalStoragePublicDirectory(Environment.DIRECTORY_DOWNLOADS)
                check(dir.isDirectory || dir.mkdirs())
                val file = File(dir, filename)
                try {
                    file.outputStream().use { it.write(bytes) }
                    FileProvider.getUriForFile(this, "${packageName}.masterfiles", file)
                } catch (e: Exception) {
                    file.delete()
                    throw e
                }
            }
            runOnUiThread {
                try {
                    val send = Intent(Intent.ACTION_SEND).apply {
                        type = workbookMime
                        putExtra(Intent.EXTRA_STREAM, uri)
                        clipData = ClipData.newRawUri(filename, uri)
                        addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    }
                    val open = Intent(Intent.ACTION_VIEW).setDataAndType(uri, workbookMime)
                        .addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
                    val chooser = Intent.createChooser(send, "Share or open workbook")
                    if (open.resolveActivity(packageManager) != null)
                        chooser.putExtra(Intent.EXTRA_INITIAL_INTENTS, arrayOf(open))
                    startActivity(chooser)
                    result.success(filename)
                } catch (_: Exception) {
                    result.error("SHARE_FAILED", "Saved to Downloads/$filename. Open it from Downloads.", null)
                }
            }
        } catch (_: Exception) {
            result.error("SAVE_FAILED", "Could not save workbook to Downloads.", null)
        }
    }

    @android.annotation.TargetApi(Build.VERSION_CODES.Q)
    private fun saveWorkbook(bytes: ByteArray, filename: String): Uri {
        val values = ContentValues().apply {
            put(MediaStore.Downloads.DISPLAY_NAME, filename)
            put(MediaStore.Downloads.MIME_TYPE, workbookMime)
            put(MediaStore.Downloads.RELATIVE_PATH, Environment.DIRECTORY_DOWNLOADS)
            put(MediaStore.Downloads.IS_PENDING, 1)
        }
        val uri = contentResolver.insert(MediaStore.Downloads.EXTERNAL_CONTENT_URI, values)
            ?: error("Could not create download.")
        try {
            checkNotNull(contentResolver.openOutputStream(uri)).use { it.write(bytes) }
            val published = ContentValues().apply { put(MediaStore.Downloads.IS_PENDING, 0) }
            check(contentResolver.update(uri, published, null, null) == 1)
            return uri
        } catch (error: Exception) {
            contentResolver.delete(uri, null, null)
            throw error
        }
    }
}
