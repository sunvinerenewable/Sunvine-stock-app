import 'dart:math';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';

class CameraSession {
  static Future<void> _cameraWork = Future.value();

  @visibleForTesting
  static Future<void> flushQueueForTest() => _cameraWork;

  CameraSession({
    required this.camera,
    required this.cameraOperation,
    required this.diagnostics,
    required this.isMounted,
    required this.isDialogOpen,
    required this.onSubmitBarcode,
    this.onAmbiguityChanged,
    this.onCreateController,
    this.onControllerReplaced,
    this.onCameraStarted,
    this.allowedFormats,
  });

  MobileScannerController camera;
  final LogOperation cameraOperation;
  final bool diagnostics;
  final bool Function() isMounted;
  final bool Function() isDialogOpen;
  final Future<void> Function(String raw) onSubmitBarcode;
  final void Function(bool ambiguous)? onAmbiguityChanged;
  final MobileScannerController Function()? onCreateController;
  final VoidCallback? onControllerReplaced;
  final VoidCallback? onCameraStarted;
  Set<BarcodeFormat>? allowedFormats;

  static const double _ambiguityMarginPx = 28.0;
  static const MethodChannel _scannerMethodChannel =
      MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');

  MobileScannerController Function()? _pendingController;
  bool _needsNativeStop = false;

  bool get _isResumed {
    final state = WidgetsBinding.instance.lifecycleState;
    return state == null || state == AppLifecycleState.resumed;
  }

  Future<void> _stopCamera() async {
    if (camera.value.isRunning) {
      _needsNativeStop = true;
      await camera.stop();
      _needsNativeStop = false;
    }
    if (!_needsNativeStop) return;
    await MobileScannerPlatform.instance.stop();
    if (defaultTargetPlatform == TargetPlatform.android) {
      // The platform stop skips Android if its texture ID is missing.
      await _scannerMethodChannel.invokeMethod<void>('stop');
    }
    _needsNativeStop = false;
  }

  LogOperation? _firstCandidate;
  int _suppressionWindow = 0;
  int _suppressedHeld = 0;
  int _suppressedBusy = 0;
  int _suppressedCooldown = 0;
  static const _scanGapMs = 200;
  static const _labelAbsentMs = 750;
  final Stopwatch _scanClock = Stopwatch()..start();
  final Map<String, int> _lastSeenSubmittedLabels = {};
  int _nextScanAt = 0;
  bool _submittingScan = false;

  void queue(Future<void> Function() work) {
    _cameraWork = _cameraWork.then((_) => work()).catchError((Object err) {
      AppLogger.record(
          LogEvent.cameraError, LogCategory.camera, LogOutcome.failed,
          level: LogLevel.error, operation: cameraOperation, error: err);
    });
  }

  Future<void> _startCamera({required bool recordRoute}) async {
    final start = AppLogger.operation(parent: cameraOperation);
    await camera.start();
    if (AppLogger.errorCode(camera.value.error) == 'camera_already_started') {
      _needsNativeStop = true;
      await _stopCamera();
      if (!isMounted() || !_isResumed || _pendingController != null) return;
      final factory = onCreateController;
      if (factory != null) {
        await camera.dispose();
        camera = factory();
        onControllerReplaced?.call();
      }
      if (isMounted() && _isResumed && _pendingController == null) {
        await camera.start();
        _needsNativeStop =
            AppLogger.errorCode(camera.value.error) == 'camera_already_started';
      }
    }
    final error = camera.value.error;
    AppLogger.record(LogEvent.cameraStart, LogCategory.camera,
        camera.value.isRunning ? LogOutcome.success : LogOutcome.failed,
        level: camera.value.isRunning ? LogLevel.info : LogLevel.error,
        operation: start,
        timed: true,
        error: error);
    if (recordRoute && camera.value.isRunning) {
      AppLogger.record(
          LogEvent.cameraRoute, LogCategory.performance, LogOutcome.success,
          operation: cameraOperation, timed: true);
    }
    if (camera.value.isRunning) {
      onCameraStarted?.call();
    }
    _firstCandidate = diagnostics && camera.value.isRunning
        ? AppLogger.operation(parent: cameraOperation)
        : null;
  }

  void syncCamera() => queue(() async {
        if (!isMounted() || !_isResumed) return;
        final replacing = _pendingController != null;
        if (replacing || _needsNativeStop) await _stopCamera();
        if (!isMounted() || !_isResumed) return;
        if (_pendingController != null) {
          await camera.dispose();
          if (!isMounted()) return;
          camera = _pendingController!();
          _pendingController = null;
          onControllerReplaced?.call();
        }
        if (_isResumed && !camera.value.isRunning) {
          await _startCamera(recordRoute: !replacing);
        }
      });

  void flushSuppression() {
    if (_suppressedHeld + _suppressedBusy + _suppressedCooldown == 0) return;
    AppLogger.record(
        LogEvent.scanSuppression, LogCategory.scanner, LogOutcome.ignored,
        operation: cameraOperation,
        cooldown: _suppressedCooldown,
        busy: _suppressedBusy,
        held: _suppressedHeld);
    _suppressedHeld = _suppressedBusy = _suppressedCooldown = 0;
  }

  void setAllowedFormats(Set<BarcodeFormat>? formats) {
    allowedFormats = formats;
    _lastSeenSubmittedLabels.clear();
    _nextScanAt = 0;
    onAmbiguityChanged?.call(false);
  }

  void switchController(
    MobileScannerController Function() createController, {
    bool syncNow = true,
  }) {
    _pendingController = createController;
    _lastSeenSubmittedLabels.clear();
    _nextScanAt = 0;
    onAmbiguityChanged?.call(false);
    if (syncNow) {
      syncCamera();
    }
  }

  Future<void> onDetect(
    BarcodeCapture capture, {
    Rect? guideRect,
    Size? widgetSize,
    MobileScannerController? sourceController,
  }) async {
    if (sourceController != null &&
        (!identical(sourceController, camera) ||
            _pendingController != null ||
            !camera.value.isRunning)) {
      return;
    }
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

    final previewSize = capture.size != Size.zero
        ? capture.size
        : (camera.value.isInitialized ? camera.value.size : Size.zero);

    // Filter barcodes to only those geometrically positioned inside the guide reticle
    final eligibleBarcodes =
        <({Barcode barcode, String clean, double distSq})>[];

    final allowed = allowedFormats;
    for (final barcode in capture.barcodes) {
      if (allowed != null &&
          barcode.format != BarcodeFormat.unknown &&
          !allowed.contains(barcode.format)) {
        continue;
      }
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

    // A held label at the aim point must not expose a neighboring candidate.
    final selected = eligibleBarcodes.firstOrNull;
    final nearest = selected?.clean;
    final heldLabel = _lastSeenSubmittedLabels.containsKey(nearest);
    for (final item in eligibleBarcodes) {
      if (_lastSeenSubmittedLabels.containsKey(item.clean)) {
        _lastSeenSubmittedLabels[item.clean] = now;
      }
    }
    if (!heldLabel && eligibleBarcodes.length >= 2) {
      final d1 = sqrt(eligibleBarcodes[0].distSq);
      final d2 = sqrt(eligibleBarcodes[1].distSq);
      if ((d2 - d1) < _ambiguityMarginPx) {
        onAmbiguityChanged?.call(true);
        return;
      }
    }
    onAmbiguityChanged?.call(false);
    final candidate = heldLabel ? null : nearest;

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
          LogOutcome.success,
          operation: firstCandidate, timed: true);
      _firstCandidate = null;
    }
    final scan = AppLogger.operation(parent: cameraOperation);
    AppLogger.record(
      LogEvent.scanCandidate,
      LogCategory.scanner,
      LogOutcome.started,
      operation: scan,
      barcodeFormat: selected?.barcode.format.name,
      candidateCount: eligibleBarcodes.length,
      hasCorners: selected?.barcode.corners.isNotEmpty,
    );
    _lastSeenSubmittedLabels[candidate] = now;
    _submittingScan = true;
    var scanOutcome = LogOutcome.success;
    Object? scanError;
    try {
      await scan.run(() => onSubmitBarcode(candidate));
    } catch (err) {
      scanOutcome = LogOutcome.failed;
      scanError = err;
      rethrow;
    } finally {
      AppLogger.record(
        LogEvent.scanCandidate,
        LogCategory.performance,
        scanOutcome,
        level:
            scanOutcome == LogOutcome.failed ? LogLevel.error : LogLevel.debug,
        operation: scan,
        timed: true,
        error: scanError,
      );
      _nextScanAt = _scanClock.elapsedMilliseconds + _scanGapMs;
      _submittingScan = false;
    }
  }

  void stopCamera() {
    queue(() async {
      if (!camera.value.isRunning && !_needsNativeStop) return;
      await _stopCamera();
      AppLogger.record(
          LogEvent.cameraStop, LogCategory.camera, LogOutcome.success,
          operation: cameraOperation);
    });
  }

  void dispose() {
    flushSuppression();
    queue(() async {
      try {
        await _stopCamera();
      } finally {
        await camera.dispose();
      }
    });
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
    return false;
  }

  final center = getBarcodeCenterInWidget(
    barcode: barcode,
    widgetSize: widgetSize,
    previewSize: previewSize,
    fit: fit,
  );

  if (center == null) return false;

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
