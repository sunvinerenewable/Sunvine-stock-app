package com.sunvine.scanner

import android.Manifest
import android.content.Context
import android.content.pm.PackageManager
import android.hardware.camera2.CameraCharacteristics
import android.hardware.camera2.CaptureRequest
import android.util.Range
import android.util.Size
import android.view.View
import androidx.annotation.OptIn
import androidx.camera.camera2.interop.Camera2CameraInfo
import androidx.camera.camera2.interop.Camera2Interop
import androidx.camera.camera2.interop.ExperimentalCamera2Interop
import androidx.camera.core.Camera
import androidx.camera.core.CameraSelector
import androidx.camera.core.FocusMeteringAction
import androidx.camera.core.ImageAnalysis
import androidx.camera.core.ImageProxy
import androidx.camera.core.Preview
import androidx.camera.core.resolutionselector.AspectRatioStrategy
import androidx.camera.core.resolutionselector.ResolutionSelector
import androidx.camera.core.resolutionselector.ResolutionStrategy
import androidx.camera.lifecycle.ProcessCameraProvider
import androidx.camera.view.PreviewView
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import androidx.lifecycle.LifecycleOwner
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.barcode.BarcodeScannerOptions
import com.google.mlkit.vision.barcode.BarcodeScanning
import com.google.mlkit.vision.barcode.common.Barcode
import com.google.mlkit.vision.common.InputImage
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import java.util.concurrent.ExecutorService
import java.util.concurrent.Executors
import java.util.concurrent.TimeUnit

class NativeCameraView(
    private val context: Context,
    private val activity: MainActivity,
    private val lifecycleOwner: LifecycleOwner,
    messenger: BinaryMessenger,
    viewId: Int,
) : PlatformView, MethodChannel.MethodCallHandler, EventChannel.StreamHandler {

    private val previewView = PreviewView(context).apply {
        // Use COMPATIBLE (TextureView) so Flutter overlays (guide, buttons, tray) never get covered by a SurfaceView layer.
        implementationMode = PreviewView.ImplementationMode.COMPATIBLE
        scaleType = PreviewView.ScaleType.FILL_CENTER
        keepScreenOn = true
    }

    private val methodChannel = MethodChannel(messenger, "sunvine/native-camera-control")
    private val eventChannel = EventChannel(messenger, "sunvine/native-camera-events")
    private var eventSink: EventChannel.EventSink? = null

    private val analysisExecutor: ExecutorService = Executors.newSingleThreadExecutor()
    private val barcodeScanner: BarcodeScanner = BarcodeScanning.getClient(
        BarcodeScannerOptions.Builder()
            .setBarcodeFormats(
                Barcode.FORMAT_QR_CODE,
                Barcode.FORMAT_CODE_128,
                Barcode.FORMAT_CODE_39,
                Barcode.FORMAT_CODE_93,
                Barcode.FORMAT_CODABAR,
                Barcode.FORMAT_EAN_13,
                Barcode.FORMAT_EAN_8,
                Barcode.FORMAT_ITF,
                Barcode.FORMAT_UPC_A,
                Barcode.FORMAT_UPC_E,
            )
            .build()
    )

    private var cameraProvider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var lensFacing: Int = CameraSelector.LENS_FACING_BACK
    private var torchEnabled = false
    private var linearZoom = 0f
    private var isStarted = false
    private var isDisposed = false
    private var pendingStartResult: MethodChannel.Result? = null

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        activity.registerCameraPermissionCallback(::onPermissionResult)
    }

    override fun getView(): View = previewView

    override fun onListen(arguments: Any?, events: EventChannel.EventSink) {
        eventSink = events
    }

    override fun onCancel(arguments: Any?) {
        eventSink = null
    }

    override fun onMethodCall(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "start" -> startCamera(result)
            "stop" -> {
                stopCamera()
                result.success(null)
            }
            "toggleTorch" -> {
                setTorch(!torchEnabled, result)
            }
            "switchCamera" -> {
                lensFacing = if (lensFacing == CameraSelector.LENS_FACING_BACK) {
                    CameraSelector.LENS_FACING_FRONT
                } else {
                    CameraSelector.LENS_FACING_BACK
                }
                torchEnabled = false
                bindCamera(result)
            }
            "setTorch" -> {
                val enabled = call.argument<Boolean>("enabled") ?: false
                setTorch(enabled, result)
            }
            "setZoom" -> {
                val zoom = (call.argument<Double>("zoom") ?: 0.0).toFloat().coerceIn(0f, 1f)
                linearZoom = zoom
                camera?.cameraControl?.setLinearZoom(zoom)
                result.success(null)
            }
            "focusAt" -> {
                val x = (call.argument<Double>("x") ?: 0.0).toFloat()
                val y = (call.argument<Double>("y") ?: 0.0).toFloat()
                focusAt(x, y)
                result.success(null)
            }
            else -> result.notImplemented()
        }
    }

    private fun startCamera(result: MethodChannel.Result) {
        if (isDisposed) {
            result.success(false)
            return
        }
        val granted = ContextCompat.checkSelfPermission(
            context,
            Manifest.permission.CAMERA
        ) == PackageManager.PERMISSION_GRANTED
        if (!granted) {
            pendingStartResult = result
            ActivityCompat.requestPermissions(
                activity,
                arrayOf(Manifest.permission.CAMERA),
                CAMERA_PERMISSION_REQUEST_CODE
            )
            return
        }
        bindCamera(result)
    }

    private fun onPermissionResult(granted: Boolean) {
        val pending = pendingStartResult ?: return
        pendingStartResult = null
        if (isDisposed) {
            pending.success(false)
            return
        }
        if (granted) {
            bindCamera(pending)
        } else {
            emitState(running = false, error = "permission_denied")
            pending.error("PERMISSION_DENIED", "Camera permission is required to scan barcodes.", null)
        }
    }

    @OptIn(ExperimentalCamera2Interop::class)
    private fun bindCamera(result: MethodChannel.Result?) {
        val providerFuture = ProcessCameraProvider.getInstance(context)
        providerFuture.addListener({
            if (isDisposed) {
                result?.success(false)
                return@addListener
            }
            try {
                val provider = providerFuture.get()
                cameraProvider = provider

                val cameraSelector = CameraSelector.Builder()
                    .requireLensFacing(lensFacing)
                    .build()
                val targetFpsRange = selectHighFpsRange(provider, cameraSelector)

                val highResSelector = ResolutionSelector.Builder()
                    .setAspectRatioStrategy(AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY)
                    .setResolutionStrategy(
                        ResolutionStrategy(
                            Size(1920, 1080),
                            ResolutionStrategy.FALLBACK_RULE_CLOSEST_HIGHER_THEN_LOWER
                        )
                    )
                    .build()

                val previewBuilder = Preview.Builder()
                    .setResolutionSelector(highResSelector)
                val previewInterop = Camera2Interop.Extender(previewBuilder)
                if (targetFpsRange != null) {
                    previewInterop.setCaptureRequestOption(
                        CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
                        targetFpsRange
                    )
                }
                val preview = previewBuilder.build().also {
                    it.surfaceProvider = previewView.surfaceProvider
                }

                val analysisBuilder = ImageAnalysis.Builder()
                    .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
                    .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
                    .setResolutionSelector(highResSelector)

                val imageAnalysis = analysisBuilder.build().also { analysis ->
                    analysis.setAnalyzer(analysisExecutor) { imageProxy ->
                        processImageProxy(imageProxy)
                    }
                }

                provider.unbindAll()
                val boundCamera = provider.bindToLifecycle(
                    lifecycleOwner,
                    cameraSelector,
                    preview,
                    imageAnalysis
                )
                camera = boundCamera
                isStarted = true

                if (linearZoom > 0.01f) {
                    boundCamera.cameraControl.setLinearZoom(linearZoom)
                }
                val hasFlash = boundCamera.cameraInfo.hasFlashUnit()
                if (hasFlash && torchEnabled) {
                    boundCamera.cameraControl.enableTorch(true)
                } else if (!hasFlash) {
                    torchEnabled = false
                }

                emitState(running = true)
                result?.success(true)
            } catch (e: Exception) {
                isStarted = false
                emitState(running = false, error = e.message ?: "camera_start_failed")
                result?.error("CAMERA_START_FAILED", e.message ?: "Could not start camera.", null)
            }
        }, ContextCompat.getMainExecutor(context))
    }

    @OptIn(ExperimentalCamera2Interop::class)
    private fun selectHighFpsRange(
        provider: ProcessCameraProvider,
        selector: CameraSelector,
    ): Range<Int>? {
        return try {
            val info = provider.availableCameraInfos.firstOrNull {
                selector.filter(listOf(it)).isNotEmpty()
            } ?: return null
            val ranges = Camera2CameraInfo.from(info)
                .getCameraCharacteristic(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
                ?: return null
            // Prefer [30, 60] so preview hits 60 FPS in good light and stays bright in dim warehouses.
            ranges.firstOrNull { it.lower <= 30 && it.upper >= 60 }
                ?: ranges.firstOrNull { it.upper >= 60 }
                ?: ranges.maxByOrNull { it.upper }
        } catch (_: Exception) {
            null
        }
    }

    @OptIn(androidx.camera.core.ExperimentalGetImage::class)
    private fun processImageProxy(imageProxy: ImageProxy) {
        val mediaImage = imageProxy.image
        if (mediaImage == null || isDisposed || !isStarted) {
            imageProxy.close()
            return
        }
        val rotation = imageProxy.imageInfo.rotationDegrees
        val uprightWidth = if (rotation == 90 || rotation == 270) imageProxy.height else imageProxy.width
        val uprightHeight = if (rotation == 90 || rotation == 270) imageProxy.width else imageProxy.height

        val inputImage = InputImage.fromMediaImage(mediaImage, rotation)
        barcodeScanner.process(inputImage)
            .addOnSuccessListener { barcodes ->
                if (isDisposed || !isStarted || barcodes.isEmpty()) return@addOnSuccessListener
                val mapped = barcodes.mapNotNull { barcode ->
                    val raw = barcode.rawValue ?: return@mapNotNull null
                    if (raw.isBlank()) return@mapNotNull null
                    val corners = barcode.cornerPoints?.map { pt ->
                        listOf(pt.x.toDouble(), pt.y.toDouble())
                    } ?: emptyList()
                    mapOf(
                        "rawValue" to raw,
                        "format" to barcode.format,
                        "corners" to corners,
                    )
                }
                if (mapped.isNotEmpty()) {
                    ContextCompat.getMainExecutor(context).execute {
                        if (!isDisposed && isStarted) {
                            eventSink?.success(
                                mapOf(
                                    "type" to "barcodes",
                                    "width" to uprightWidth.toDouble(),
                                    "height" to uprightHeight.toDouble(),
                                    "barcodes" to mapped,
                                )
                            )
                        }
                    }
                }
            }
            .addOnCompleteListener {
                imageProxy.close()
            }
    }

    private fun setTorch(enabled: Boolean, result: MethodChannel.Result) {
        val cam = camera
        if (cam == null || !cam.cameraInfo.hasFlashUnit()) {
            torchEnabled = false
            emitState(running = isStarted)
            result.success(false)
            return
        }
        torchEnabled = enabled
        cam.cameraControl.enableTorch(enabled)
        emitState(running = isStarted)
        result.success(enabled)
    }

    private fun focusAt(x: Float, y: Float) {
        val cam = camera ?: return
        if (previewView.width <= 0 || previewView.height <= 0) return
        val density = context.resources.displayMetrics.density
        val px = (x * density).coerceIn(0f, previewView.width.toFloat())
        val py = (y * density).coerceIn(0f, previewView.height.toFloat())
        val point = previewView.meteringPointFactory.createPoint(px, py)
        val action = FocusMeteringAction.Builder(
            point,
            FocusMeteringAction.FLAG_AF or FocusMeteringAction.FLAG_AE
        )
            .setAutoCancelDuration(5, TimeUnit.SECONDS)
            .build()
        cam.cameraControl.startFocusAndMetering(action)
    }

    private fun stopCamera() {
        isStarted = false
        camera = null
        cameraProvider?.unbindAll()
        emitState(running = false)
    }

    private fun emitState(running: Boolean, error: String? = null) {
        val hasFlash = camera?.cameraInfo?.hasFlashUnit() == true
        val torchState = when {
            !hasFlash -> "unavailable"
            torchEnabled -> "on"
            else -> "off"
        }
        ContextCompat.getMainExecutor(context).execute {
            if (!isDisposed) {
                eventSink?.success(
                    mapOf(
                        "type" to "state",
                        "running" to running,
                        "torchState" to torchState,
                        "error" to error,
                    )
                )
            }
        }
    }

    override fun dispose() {
        isDisposed = true
        isStarted = false
        activity.unregisterCameraPermissionCallback()
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        cameraProvider?.unbindAll()
        camera = null
        cameraProvider = null
        barcodeScanner.close()
        analysisExecutor.shutdown()
    }

    companion object {
        const val CAMERA_PERMISSION_REQUEST_CODE = 9242
    }
}
