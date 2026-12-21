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
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugin.platform.PlatformView
import java.util.concurrent.ExecutionException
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
    private val linearScanner: BarcodeScanner = BarcodeScanning.getClient(
        BarcodeScannerOptions.Builder()
            .setBarcodeFormats(
                Barcode.FORMAT_CODE_128,
                Barcode.FORMAT_CODE_39,
                Barcode.FORMAT_CODE_93,
                Barcode.FORMAT_CODABAR,
                Barcode.FORMAT_EAN_13,
                Barcode.FORMAT_ITF,
            )
            .build()
    )
    private val qrScanner: BarcodeScanner = BarcodeScanning.getClient(
        BarcodeScannerOptions.Builder()
            .setBarcodeFormats(Barcode.FORMAT_QR_CODE)
            .build()
    )
    @Volatile
    private var isQrMode: Boolean = false
    @Volatile
    private var scanRegion: ScanRegion? = null

    private var cameraProvider: ProcessCameraProvider? = null
    private var camera: Camera? = null
    private var lensFacing: Int = CameraSelector.LENS_FACING_BACK
    private var torchEnabled = false
    private var linearZoom = 0f
    @Volatile
    private var isStarted = false
    @Volatile
    private var isDisposed = false
    private var pendingStartResult: MethodChannel.Result? = null
    private val cameraPermissionCallback: (Boolean) -> Unit = callback@{ granted ->
        val pending = pendingStartResult ?: return@callback
        pendingStartResult = null
        if (isDisposed) {
            pending.success(false)
        } else if (granted) {
            bindCamera(pending)
        } else {
            emitState(running = false, error = "permission_denied")
            pending.error("PERMISSION_DENIED", "Camera permission is required to scan barcodes.", null)
        }
    }

    init {
        methodChannel.setMethodCallHandler(this)
        eventChannel.setStreamHandler(this)
        activity.registerCameraPermissionCallback(cameraPermissionCallback)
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
            "toggleTorch" -> setTorch(!torchEnabled, result)
            "switchCamera" -> {
                lensFacing = toggleLensFacing(lensFacing)
                torchEnabled = false
                bindCamera(result)
            }
            "setTorch" -> setTorch(call.argument<Boolean>("enabled") == true, result)
            "setZoom" -> {
                linearZoom = readNormalizedZoom(call)
                camera?.cameraControl?.setLinearZoom(linearZoom)
                result.success(null)
            }
            "setMode" -> {
                isQrMode = call.argument<String>("mode") == "qr"
                result.success(null)
            }
            "setScanRegion" -> {
                ScanRegion.fromCall(call)?.let { scanRegion = it }
                result.success(null)
            }
            "focusAt" -> {
                focusCameraAt(camera, previewView, context, call)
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
            pendingStartResult?.success(false)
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

    private fun bindCamera(result: MethodChannel.Result?) {
        val providerFuture = ProcessCameraProvider.getInstance(context)
        providerFuture.addListener({
            if (isDisposed) {
                result?.success(false)
                return@addListener
            }
            val outcome = runCatchingBindCamera(
                CameraBindRequest(
                    providerFuture = providerFuture,
                    lifecycleOwner = lifecycleOwner,
                    lensFacing = lensFacing,
                    previewView = previewView,
                    analysisExecutor = analysisExecutor,
                    activeScanner = { if (isQrMode) qrScanner else linearScanner },
                    scanRegion = { scanRegion },
                    linearZoom = linearZoom,
                    torchEnabled = torchEnabled,
                    isActive = { !isDisposed && isStarted },
                    onBarcodes = { payload ->
                        ContextCompat.getMainExecutor(context).execute {
                            if (!isDisposed && isStarted) {
                                eventSink?.success(payload)
                            }
                        }
                    },
                )
            )
            if (outcome.boundCamera != null) {
                cameraProvider = outcome.provider
                camera = outcome.boundCamera
                isStarted = true
                torchEnabled = outcome.torchEnabled
                emitState(running = true)
                result?.success(true)
            } else {
                isStarted = false
                val msg = outcome.errorMessage ?: "camera_start_failed"
                emitState(running = false, error = msg)
                result?.error("CAMERA_START_FAILED", outcome.errorMessage ?: "Could not start camera.", null)
            }
        }, ContextCompat.getMainExecutor(context))
    }



    private fun setTorch(enabled: Boolean, result: MethodChannel.Result) {
        val cam = camera
        if (cam == null || !cam.cameraInfo.hasFlashUnit()) {
            torchEnabled = false
            emitState(running = isStarted)
            result.success(false)
            return
        }
        val future = cam.cameraControl.enableTorch(enabled)
        future.addListener({
            try {
                future.get()
                torchEnabled = enabled
                emitState(running = isStarted)
                result.success(enabled)
            } catch (_: Exception) {
                torchEnabled = false
                emitState(running = isStarted)
                result.success(false)
            }
        }, ContextCompat.getMainExecutor(context))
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
        pendingStartResult?.success(false)
        pendingStartResult = null
        activity.unregisterCameraPermissionCallback(cameraPermissionCallback)
        methodChannel.setMethodCallHandler(null)
        eventChannel.setStreamHandler(null)
        eventSink = null
        cameraProvider?.unbindAll()
        camera = null
        cameraProvider = null
        analysisExecutor.execute {
            linearScanner.close()
            qrScanner.close()
        }
        analysisExecutor.shutdown()
    }

    companion object {
        const val CAMERA_PERMISSION_REQUEST_CODE = 9242
    }
}

private data class CameraBindRequest(
    val providerFuture: com.google.common.util.concurrent.ListenableFuture<ProcessCameraProvider>,
    val lifecycleOwner: LifecycleOwner,
    val lensFacing: Int,
    val previewView: PreviewView,
    val analysisExecutor: ExecutorService,
    val activeScanner: () -> BarcodeScanner,
    val scanRegion: () -> ScanRegion?,
    val linearZoom: Float,
    val torchEnabled: Boolean,
    val isActive: () -> Boolean,
    val onBarcodes: (Map<String, Any>) -> Unit,
)

private data class CameraBindOutcome(
    val provider: ProcessCameraProvider? = null,
    val boundCamera: Camera? = null,
    val torchEnabled: Boolean = false,
    val errorMessage: String? = null,
)

private fun runCatchingBindCamera(req: CameraBindRequest): CameraBindOutcome = try {
    val provider = req.providerFuture.get()
    val selector = CameraSelector.Builder().requireLensFacing(req.lensFacing).build()
    val preview = buildPreviewUseCase(findCameraInfo(provider, selector), req.previewView)
    val analysis = buildAnalysisUseCase(req.analysisExecutor) { imageProxy ->
        processBarcodeImageProxy(
            imageProxy = imageProxy,
            barcodeScanner = req.activeScanner(),
            scanRegion = req.scanRegion(),
            isActive = req.isActive,
            onBarcodes = req.onBarcodes,
        )
    }
    provider.unbindAll()
    val boundCamera = provider.bindToLifecycle(req.lifecycleOwner, selector, preview, analysis)
    if (req.linearZoom > 0.01f) {
        boundCamera.cameraControl.setLinearZoom(req.linearZoom)
    }
    val hasFlash = boundCamera.cameraInfo.hasFlashUnit()
    val effectiveTorch = hasFlash && req.torchEnabled
    if (effectiveTorch) {
        boundCamera.cameraControl.enableTorch(true)
    }
    CameraBindOutcome(provider = provider, boundCamera = boundCamera, torchEnabled = effectiveTorch)
} catch (e: ExecutionException) {
    CameraBindOutcome(errorMessage = e.message)
} catch (e: InterruptedException) {
    CameraBindOutcome(errorMessage = e.message)
} catch (e: IllegalStateException) {
    CameraBindOutcome(errorMessage = e.message)
} catch (e: IllegalArgumentException) {
    CameraBindOutcome(errorMessage = e.message)
}

private fun toggleLensFacing(current: Int): Int =
    if (current == CameraSelector.LENS_FACING_BACK) {
        CameraSelector.LENS_FACING_FRONT
    } else {
        CameraSelector.LENS_FACING_BACK
    }

private fun readNormalizedZoom(call: MethodCall): Float =
    (call.argument<Double>("zoom") ?: 0.0).toFloat().coerceIn(0f, 1f)

private fun focusCameraAt(
    cam: Camera?,
    previewView: PreviewView,
    context: Context,
    call: MethodCall,
) {
    if (cam == null || previewView.width <= 0 || previewView.height <= 0) return
    val x = (call.argument<Double>("x") ?: 0.0).toFloat()
    val y = (call.argument<Double>("y") ?: 0.0).toFloat()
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

@OptIn(ExperimentalCamera2Interop::class)
private fun findCameraInfo(
    provider: ProcessCameraProvider,
    selector: CameraSelector,
): androidx.camera.core.CameraInfo? = try {
    provider.availableCameraInfos.firstOrNull {
        selector.filter(listOf(it)).isNotEmpty()
    }
} catch (_: IllegalArgumentException) {
    null
}

@OptIn(ExperimentalCamera2Interop::class)
private fun selectStableFpsRange(info: androidx.camera.core.CameraInfo?): Range<Int>? {
    if (info == null) return null
    return try {
        val ranges = Camera2CameraInfo.from(info)
            .getCameraCharacteristic(CameraCharacteristics.CONTROL_AE_AVAILABLE_TARGET_FPS_RANGES)
            ?: return null
        // Cap at 30 FPS so mid-end devices avoid frame drops and preview stutter.
        ranges.firstOrNull { it.lower in 15..24 && it.upper == 30 }
            ?: ranges.firstOrNull { it.lower <= 30 && it.upper == 30 }
            ?: ranges.filter { it.upper <= 30 }.maxByOrNull { it.upper }
            ?: ranges.minByOrNull { it.upper }
    } catch (_: IllegalArgumentException) {
        null
    }
}

@OptIn(ExperimentalCamera2Interop::class)
private fun buildPreviewUseCase(
    cameraInfo: androidx.camera.core.CameraInfo?,
    previewView: PreviewView,
): Preview {
    val previewResSelector = ResolutionSelector.Builder()
        .setAspectRatioStrategy(AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY)
        .setResolutionStrategy(
            ResolutionStrategy(
                Size(1920, 1080),
                ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER
            )
        )
        .build()
    val previewBuilder = Preview.Builder().setResolutionSelector(previewResSelector)
    val previewInterop = Camera2Interop.Extender(previewBuilder)
    val targetFpsRange = selectStableFpsRange(cameraInfo)
    if (targetFpsRange != null) {
        previewInterop.setCaptureRequestOption(
            CaptureRequest.CONTROL_AE_TARGET_FPS_RANGE,
            targetFpsRange
        )
    }
    applySmoothFocus(cameraInfo, previewInterop)
    return previewBuilder.build().also {
        it.surfaceProvider = previewView.surfaceProvider
    }
}

private fun buildAnalysisUseCase(
    executor: ExecutorService,
    analyzer: (ImageProxy) -> Unit,
): ImageAnalysis {
    // 1080p analysis preserves sharp bar edges at longer distances; ROI cropping keeps ML Kit fast.
    val analysisResSelector = ResolutionSelector.Builder()
        .setAspectRatioStrategy(AspectRatioStrategy.RATIO_16_9_FALLBACK_AUTO_STRATEGY)
        .setResolutionStrategy(
            ResolutionStrategy(
                Size(1920, 1080),
                ResolutionStrategy.FALLBACK_RULE_CLOSEST_LOWER_THEN_HIGHER
            )
        )
        .build()
    return ImageAnalysis.Builder()
        .setBackpressureStrategy(ImageAnalysis.STRATEGY_KEEP_ONLY_LATEST)
        .setOutputImageFormat(ImageAnalysis.OUTPUT_IMAGE_FORMAT_YUV_420_888)
        .setResolutionSelector(analysisResSelector)
        .build()
        .also { analysis -> analysis.setAnalyzer(executor, analyzer) }
}

@OptIn(ExperimentalCamera2Interop::class)
private fun applySmoothFocus(
    info: androidx.camera.core.CameraInfo?,
    interop: Camera2Interop.Extender<Preview>,
) {
    if (info == null) return
    try {
        val c2 = Camera2CameraInfo.from(info)
        val afModes = c2.getCameraCharacteristic(CameraCharacteristics.CONTROL_AF_AVAILABLE_MODES)
        if (afModes?.contains(CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO) == true) {
            interop.setCaptureRequestOption(
                CaptureRequest.CONTROL_AF_MODE,
                CaptureRequest.CONTROL_AF_MODE_CONTINUOUS_VIDEO
            )
        }
    } catch (_: IllegalArgumentException) {
        // Ignore unsupported Camera2 characteristics on older HALs.
    }
}
