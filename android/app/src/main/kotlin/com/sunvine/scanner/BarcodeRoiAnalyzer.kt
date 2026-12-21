package com.sunvine.scanner

import android.graphics.ImageFormat
import androidx.annotation.OptIn
import androidx.camera.core.ExperimentalGetImage
import androidx.camera.core.ImageProxy
import com.google.mlkit.vision.barcode.BarcodeScanner
import com.google.mlkit.vision.common.InputImage
import io.flutter.plugin.common.MethodCall
import java.util.Arrays

internal data class ScanRegion(
    val left: Float,
    val top: Float,
    val right: Float,
    val bottom: Float,
    val widgetWidth: Float,
    val widgetHeight: Float,
) {
    companion object {
        fun fromCall(call: MethodCall): ScanRegion? {
            val left = (call.argument<Double>("left") ?: 0.0).toFloat()
            val top = (call.argument<Double>("top") ?: 0.0).toFloat()
            val right = (call.argument<Double>("right") ?: 1.0).toFloat()
            val bottom = (call.argument<Double>("bottom") ?: 1.0).toFloat()
            val widgetW = (call.argument<Double>("widgetWidth") ?: 0.0).toFloat()
            val widgetH = (call.argument<Double>("widgetHeight") ?: 0.0).toFloat()
            if (widgetW <= 0f || widgetH <= 0f) return null
            if (right <= left || bottom <= top) return null
            return ScanRegion(left, top, right, bottom, widgetW, widgetH)
        }
    }
}

private data class UprightCrop(
    val left: Int,
    val top: Int,
    val width: Int,
    val height: Int,
)

private data class RawBounds(
    val left: Int,
    val top: Int,
    val right: Int,
    val bottom: Int,
)

private fun computeUprightCrop(
    scanRegion: ScanRegion?,
    uprightWidth: Int,
    uprightHeight: Int,
): UprightCrop? {
    if (scanRegion == null || uprightWidth <= 0 || uprightHeight <= 0) return null
    val widgetW = scanRegion.widgetWidth
    val widgetH = scanRegion.widgetHeight
    if (widgetW <= 0f || widgetH <= 0f) return null

    // PreviewView uses FILL_CENTER (BoxFit.cover). Invert it to map widget -> upright image.
    val scale = maxOf(widgetW / uprightWidth.toFloat(), widgetH / uprightHeight.toFloat())
    val offsetX = (widgetW - uprightWidth * scale) * 0.5f
    val offsetY = (widgetH - uprightHeight * scale) * 0.5f

    val guideLeft = (scanRegion.left * widgetW - offsetX) / scale
    val guideTop = (scanRegion.top * widgetH - offsetY) / scale
    val guideRight = (scanRegion.right * widgetW - offsetX) / scale
    val guideBottom = (scanRegion.bottom * widgetH - offsetY) / scale

    // Add 25% quiet-zone padding (min 48px) around the guide box so edge barcodes decode cleanly.
    val padX = maxOf((guideRight - guideLeft) * 0.25f, 48f)
    val padY = maxOf((guideBottom - guideTop) * 0.25f, 48f)

    val left = ((guideLeft - padX).toInt() and 1.inv()).coerceIn(0, uprightWidth - 2)
    val top = ((guideTop - padY).toInt() and 1.inv()).coerceIn(0, uprightHeight - 2)
    val right = (((guideRight + padX).toInt() + 1) and 1.inv()).coerceIn(left + 2, uprightWidth)
    val bottom = (((guideBottom + padY).toInt() + 1) and 1.inv()).coerceIn(top + 2, uprightHeight)

    if (right - left < 32 || bottom - top < 32) return null
    return UprightCrop(left, top, right - left, bottom - top)
}

private fun mapUprightToRawBounds(
    crop: UprightCrop,
    rawW: Int,
    rawH: Int,
    rotation: Int,
): RawBounds {
    val (rawLeft, rawTop, rawRight, rawBottom) = when (rotation) {
        90 -> intArrayOf(
            crop.top,
            rawH - (crop.left + crop.width),
            crop.top + crop.height,
            rawH - crop.left,
        )
        180 -> intArrayOf(
            rawW - (crop.left + crop.width),
            rawH - (crop.top + crop.height),
            rawW - crop.left,
            rawH - crop.top,
        )
        270 -> intArrayOf(
            rawW - (crop.top + crop.height),
            crop.left,
            rawW - crop.top,
            crop.left + crop.width,
        )
        else -> intArrayOf(
            crop.left,
            crop.top,
            crop.left + crop.width,
            crop.top + crop.height,
        )
    }

    val rL = (rawLeft and 1.inv()).coerceIn(0, rawW - 2)
    val rT = (rawTop and 1.inv()).coerceIn(0, rawH - 2)
    val rR = ((rawRight + 1) and 1.inv()).coerceIn(rL + 2, rawW)
    val rB = ((rawBottom + 1) and 1.inv()).coerceIn(rT + 2, rawH)
    return RawBounds(rL, rT, rR, rB)
}

private fun mapRawToAdjustedUpright(
    bounds: RawBounds,
    rawW: Int,
    rawH: Int,
    rotation: Int,
): UprightCrop {
    val cropRawW = bounds.right - bounds.left
    val cropRawH = bounds.bottom - bounds.top
    return when (rotation) {
        90 -> UprightCrop(rawH - bounds.bottom, bounds.left, cropRawH, cropRawW)
        180 -> UprightCrop(rawW - bounds.right, rawH - bounds.bottom, cropRawW, cropRawH)
        270 -> UprightCrop(bounds.top, rawW - bounds.right, cropRawH, cropRawW)
        else -> UprightCrop(bounds.left, bounds.top, cropRawW, cropRawH)
    }
}

private fun copyLuminancePlaneToNv21(
    yPlane: ImageProxy.PlaneProxy,
    bounds: RawBounds,
    nv21: ByteArray,
) {
    val cropRawW = bounds.right - bounds.left
    val cropRawH = bounds.bottom - bounds.top
    val yBuf = yPlane.buffer
    val yRowStride = yPlane.rowStride
    val yPixelStride = yPlane.pixelStride
    var outIdx = 0

    if (yPixelStride == 1) {
        for (row in 0 until cropRawH) {
            yBuf.position((bounds.top + row) * yRowStride + bounds.left)
            yBuf.get(nv21, outIdx, cropRawW)
            outIdx += cropRawW
        }
        return
    }

    for (row in 0 until cropRawH) {
        val rowBase = (bounds.top + row) * yRowStride + bounds.left * yPixelStride
        for (col in 0 until cropRawW) {
            nv21[outIdx++] = yBuf.get(rowBase + col * yPixelStride)
        }
    }
}

private fun buildCroppedNv21Input(
    imageProxy: ImageProxy,
    crop: UprightCrop,
    rotation: Int,
): Pair<InputImage, UprightCrop>? {
    val planes = imageProxy.planes
    if (planes.isEmpty()) return null

    val rawW = imageProxy.width
    val rawH = imageProxy.height
    val bounds = mapUprightToRawBounds(crop, rawW, rawH, rotation)
    val cropRawW = bounds.right - bounds.left
    val cropRawH = bounds.bottom - bounds.top
    if (cropRawW < 32 || cropRawH < 32) return null

    val ySize = cropRawW * cropRawH
    val totalSize = ySize + (ySize / 2)
    val nv21 = ByteArray(totalSize)

    copyLuminancePlaneToNv21(planes[0], bounds, nv21)
    // Barcode decoding uses luminance (Y) only; neutral chroma avoids slow per-pixel UV loops.
    Arrays.fill(nv21, ySize, totalSize, 0x80.toByte())

    val input = InputImage.fromByteArray(nv21, cropRawW, cropRawH, rotation, ImageFormat.NV21)
    return input to mapRawToAdjustedUpright(bounds, rawW, rawH, rotation)
}

private const val CROP_QUIET_ZONE_PX = 24.0
private val AIM_PREFIX_REGEX = Regex("^(?:\\][A-Za-z][0-9])+")

private fun isClippedByCrop(
    corners: Array<android.graphics.Point>?,
    cropWidth: Int,
    cropHeight: Int,
): Boolean {
    if (corners == null || corners.isEmpty()) return false
    val maxX = cropWidth.toDouble() - CROP_QUIET_ZONE_PX
    val maxY = cropHeight.toDouble() - CROP_QUIET_ZONE_PX
    return corners.any { pt ->
        pt.x < CROP_QUIET_ZONE_PX ||
            pt.y < CROP_QUIET_ZONE_PX ||
            pt.x > maxX ||
            pt.y > maxY
    }
}

@OptIn(ExperimentalGetImage::class)
internal fun processBarcodeImageProxy(
    imageProxy: ImageProxy,
    barcodeScanner: BarcodeScanner,
    scanRegion: ScanRegion?,
    isActive: () -> Boolean,
    onBarcodes: (Map<String, Any>) -> Unit,
) {
    val mediaImage = imageProxy.image
    if (mediaImage == null || !isActive()) {
        imageProxy.close()
        return
    }
    try {
        val rotation = imageProxy.imageInfo.rotationDegrees
        val uprightWidth = if (rotation == 90 || rotation == 270) imageProxy.height else imageProxy.width
        val uprightHeight = if (rotation == 90 || rotation == 270) imageProxy.width else imageProxy.height

        val requestedCrop = computeUprightCrop(scanRegion, uprightWidth, uprightHeight)
        val cropped = requestedCrop?.let { buildCroppedNv21Input(imageProxy, it, rotation) }
        val inputImage = cropped?.first ?: InputImage.fromMediaImage(mediaImage, rotation)
        val adjustedCrop = cropped?.second
        val offsetX = adjustedCrop?.left?.toDouble() ?: 0.0
        val offsetY = adjustedCrop?.top?.toDouble() ?: 0.0

        barcodeScanner.process(inputImage)
            .addOnSuccessListener { barcodes ->
                if (!isActive() || barcodes.isEmpty()) return@addOnSuccessListener
                val mapped = barcodes.mapNotNull { barcode ->
                    val raw = barcode.rawValue
                        ?.trim()
                        ?.replace(AIM_PREFIX_REGEX, "")
                        ?.trim()
                        ?: return@mapNotNull null
                    if (raw.isBlank()) return@mapNotNull null
                    if (adjustedCrop != null &&
                        isClippedByCrop(barcode.cornerPoints, adjustedCrop.width, adjustedCrop.height)
                    ) {
                        return@mapNotNull null
                    }
                    val corners = barcode.cornerPoints?.map { pt ->
                        listOf(pt.x.toDouble() + offsetX, pt.y.toDouble() + offsetY)
                    } ?: emptyList()
                    mapOf("rawValue" to raw, "format" to barcode.format, "corners" to corners)
                }
                if (mapped.isNotEmpty()) {
                    onBarcodes(
                        mapOf(
                            "type" to "barcodes",
                            "width" to uprightWidth.toDouble(),
                            "height" to uprightHeight.toDouble(),
                            "barcodes" to mapped,
                        )
                    )
                }
            }
            .addOnCompleteListener { imageProxy.close() }
    } catch (_: Throwable) {
        imageProxy.close()
    }
}
