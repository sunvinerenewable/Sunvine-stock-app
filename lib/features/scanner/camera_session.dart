import 'dart:async';
import 'dart:math';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';

class CameraSession {
  static Future<void> _cameraWork = Future.value();

  CameraSession({
    required this.camera,
    required this.cameraOperation,
    required this.diagnostics,
    required this.isMounted,
    required this.isDialogOpen,
    required this.onFlashChanged,
    required this.onSubmitBarcode,
  });

  final MobileScannerController camera;
  final LogOperation cameraOperation;
  final bool diagnostics;
  final bool Function() isMounted;
  final bool Function() isDialogOpen;
  final void Function(Color? color) onFlashChanged;
  final Future<void> Function(String raw) onSubmitBarcode;

  LogOperation? _firstCandidate;
  int _suppressionWindow = 0;
  int _suppressedHeld = 0;
  int _suppressedBusy = 0;
  int _suppressedCooldown = 0;
  static const _scanGapMs = 1500;
  static const _labelAbsentMs = 750;
  final Stopwatch _scanClock = Stopwatch()..start();
  final Map<String, int> _lastSeenSubmittedLabels = {};
  int _nextScanAt = 0;
  bool _submittingScan = false;
  Timer? _flashTimer;

  void queue(Future<void> Function() work) {
    _cameraWork = _cameraWork.then((_) => work()).catchError((Object err) {
      AppLogger.record(LogEvent.cameraError, LogCategory.camera,
          LogOutcome.failed, level: LogLevel.error,
          operation: cameraOperation, error: err);
    });
  }

  void syncCamera() => queue(() async {
        if (!isMounted()) return;
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        final isResumed =
            lifecycle == null || lifecycle == AppLifecycleState.resumed;
        if (isResumed) {
          if (!camera.value.isRunning) {
            final start = AppLogger.operation(parent: cameraOperation);
            await camera.start();
            final error = camera.value.error;
            AppLogger.record(LogEvent.cameraStart, LogCategory.camera,
                camera.value.isRunning ? LogOutcome.success : LogOutcome.failed,
                level: camera.value.isRunning ? LogLevel.info : LogLevel.error,
                operation: start, timed: true, error: error);
            if (camera.value.isRunning) {
              AppLogger.record(LogEvent.cameraRoute, LogCategory.performance,
                  LogOutcome.success, operation: cameraOperation, timed: true);
            }
            _firstCandidate = diagnostics && camera.value.isRunning
                ? AppLogger.operation(parent: cameraOperation)
                : null;
          }
        } else {
          if (camera.value.isRunning) {
            await camera.stop();
            AppLogger.record(LogEvent.cameraStop, LogCategory.camera,
                LogOutcome.success, operation: cameraOperation);
          }
        }
      });

  void flushSuppression() {
    if (_suppressedHeld + _suppressedBusy + _suppressedCooldown == 0) return;
    AppLogger.record(LogEvent.scanSuppression, LogCategory.scanner,
        LogOutcome.ignored, operation: cameraOperation,
        cooldown: _suppressedCooldown, busy: _suppressedBusy,
        held: _suppressedHeld);
    _suppressedHeld = _suppressedBusy = _suppressedCooldown = 0;
  }

  void triggerFlash(Color color) {
    _flashTimer?.cancel();
    onFlashChanged(color);
    _flashTimer = Timer(const Duration(milliseconds: 350), () {
      if (isMounted()) onFlashChanged(null);
    });
  }

  Future<void> onDetect(
    BarcodeCapture capture, {
    Rect? guideRect,
    Size? widgetSize,
  }) async {
    if (isDialogOpen()) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!isMounted() ||
        (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    final now = _scanClock.elapsedMilliseconds;
    _lastSeenSubmittedLabels.removeWhere(
      (_, lastSeen) => now - lastSeen >= _labelAbsentMs,
    );
    String? candidate;
    var heldLabel = false;

    final previewSize = capture.size != Size.zero
        ? capture.size
        : (camera.value.isInitialized ? camera.value.size : Size.zero);

    // Filter barcodes to only those geometrically positioned inside the guide reticle
    final eligibleBarcodes =
        <({Barcode barcode, String clean, double distSq})>[];

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final clean = raw.trim();

      if (guideRect != null && widgetSize != null && !previewSize.isEmpty) {
        if (!isBarcodeInGuide(
          barcode: barcode,
          guideRect: guideRect,
          widgetSize: widgetSize,
          previewSize: previewSize,
        )) {
          continue;
        }
      }

      final center = getBarcodeCenterInWidget(
        barcode: barcode,
        widgetSize: widgetSize,
        previewSize: previewSize,
      );
      final distSq = center != null && guideRect != null
          ? (center - guideRect.center).distanceSquared
          : 0.0;

      eligibleBarcodes.add((barcode: barcode, clean: clean, distSq: distSq));
    }

    if (eligibleBarcodes.length > 1) {
      eligibleBarcodes.sort((a, b) => a.distSq.compareTo(b.distSq));
    }

    for (final item in eligibleBarcodes) {
      if (_lastSeenSubmittedLabels.containsKey(item.clean)) {
        _lastSeenSubmittedLabels[item.clean] = now;
        heldLabel = true;
      } else {
        candidate ??= item.clean;
      }
    }

    if (diagnostics) {
      if (now - _suppressionWindow >= 2000) {
        flushSuppression();
        _suppressionWindow = now;
      }
      if (candidate == null) {
        if (heldLabel) _suppressedHeld++;
      } else if (_submittingScan) {
        _suppressedBusy++;
      } else if (now < _nextScanAt) {
        _suppressedCooldown++;
      }
    }
    if (candidate == null || _submittingScan || now < _nextScanAt) return;
    final firstCandidate = _firstCandidate;
    if (firstCandidate != null) {
      AppLogger.record(LogEvent.cameraFirstCandidate, LogCategory.performance,
          LogOutcome.success, operation: firstCandidate, timed: true);
      _firstCandidate = null;
    }
    final scan = AppLogger.operation(parent: cameraOperation);
    AppLogger.record(LogEvent.scanCandidate, LogCategory.scanner,
        LogOutcome.started, operation: scan);
    _lastSeenSubmittedLabels[candidate] = now;
    _submittingScan = true;
    try {
      await scan.run(() => onSubmitBarcode(candidate!));
    } finally {
      _nextScanAt = _scanClock.elapsedMilliseconds + _scanGapMs;
      _submittingScan = false;
    }
  }

  void stopCamera() {
    queue(() async {
      if (camera.value.isRunning) {
        await camera.stop();
        AppLogger.record(LogEvent.cameraStop, LogCategory.camera,
            LogOutcome.success, operation: cameraOperation);
      }
    });
  }

  void dispose() {
    flushSuppression();
    _flashTimer?.cancel();
    queue(() => camera.dispose());
  }
}

/// Converts barcode corner points to widget coordinates and determines if its center
/// lies within the guide reticle.
bool isBarcodeInGuide({
  required Barcode barcode,
  required Rect guideRect,
  required Size widgetSize,
  required Size previewSize,
  BoxFit fit = BoxFit.cover,
}) {
  if (barcode.corners.isEmpty) {
    return true;
  }

  final center = getBarcodeCenterInWidget(
    barcode: barcode,
    widgetSize: widgetSize,
    previewSize: previewSize,
    fit: fit,
  );

  if (center == null) return true;

  // Barcode center must be inside the guide reticle (+8px margin for bracket stroke)
  return guideRect.inflate(8.0).contains(center);
}

/// Computes the center of the barcode mapped into widget coordinate space.
Offset? getBarcodeCenterInWidget({
  required Barcode barcode,
  Size? widgetSize,
  Size? previewSize,
  BoxFit fit = BoxFit.cover,
}) {
  if (barcode.corners.isEmpty ||
      widgetSize == null ||
      previewSize == null ||
      widgetSize.isEmpty ||
      previewSize.isEmpty) {
    return null;
  }

  Size effectivePreviewSize = previewSize;
  final maxCornerX = barcode.corners.map((c) => c.dx).reduce(max);
  final maxCornerY = barcode.corners.map((c) => c.dy).reduce(max);
  if (maxCornerX > effectivePreviewSize.width &&
      maxCornerX <= effectivePreviewSize.height) {
    effectivePreviewSize =
        Size(effectivePreviewSize.height, effectivePreviewSize.width);
  }

  final isNormalized = maxCornerX <= 1.0 &&
      maxCornerY <= 1.0 &&
      effectivePreviewSize.width > 1.0;
  final normScaleX = isNormalized ? effectivePreviewSize.width : 1.0;
  final normScaleY = isNormalized ? effectivePreviewSize.height : 1.0;

  final fittedTextureSize = applyBoxFit(fit, effectivePreviewSize, widgetSize);
  final double sx =
      fittedTextureSize.destination.width / effectivePreviewSize.width;
  final double sy =
      fittedTextureSize.destination.height / effectivePreviewSize.height;

  final textureWindow = Alignment.center.inscribe(
    Size(effectivePreviewSize.width * sx, effectivePreviewSize.height * sy),
    Rect.fromLTWH(0, 0, widgetSize.width, widgetSize.height),
  );

  double sumX = 0;
  double sumY = 0;
  for (final c in barcode.corners) {
    sumX += textureWindow.left + (c.dx * normScaleX) * sx;
    sumY += textureWindow.top + (c.dy * normScaleY) * sy;
  }
  return Offset(sumX / barcode.corners.length, sumY / barcode.corners.length);
}
