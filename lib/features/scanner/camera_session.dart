import 'dart:math';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform;
import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';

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
  static const _consensusFrameGapMs = 250;
  static const _qrConsensusFrames = 2;
  static const _linear1DConsensusFrames = 3;
  static const _weakFormatConsensusFrames = 4;
  static const _minCameraSerialLength = 5;
  static const _ambiguityHoldMs = 400;

  static int _requiredFramesFor(BarcodeFormat format) => switch (format) {
        BarcodeFormat.qrCode => _qrConsensusFrames,
        BarcodeFormat.code39 ||
        BarcodeFormat.ean13 ||
        BarcodeFormat.itf ||
        BarcodeFormat.codabar =>
          _weakFormatConsensusFrames,
        _ => _linear1DConsensusFrames,
      };
  final Stopwatch _scanClock = Stopwatch()..start();
  final Map<String, int> _lastSeenSubmittedLabels = {};
  int _nextScanAt = 0;
  bool _submittingScan = false;
  String? _pendingCandidate;
  BarcodeFormat? _pendingFormat;
  int _pendingCount = 0;
  int _pendingLastSeenMs = 0;
  int _ambiguityHoldUntilMs = 0;

  void _resetConsensus() {
    _pendingCandidate = null;
    _pendingFormat = null;
    _pendingCount = 0;
    _pendingLastSeenMs = 0;
  }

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
    _ambiguityHoldUntilMs = 0;
    _resetConsensus();
    onAmbiguityChanged?.call(false);
  }

  void switchController(
    MobileScannerController Function() createController, {
    bool syncNow = true,
  }) {
    _pendingController = createController;
    _lastSeenSubmittedLabels.clear();
    _nextScanAt = 0;
    _ambiguityHoldUntilMs = 0;
    _resetConsensus();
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

    // Track both barcodes fully inside the guide and barcodes touching/overlapping it.
    final eligibleBarcodes =
        <({Barcode barcode, String clean, double distSq})>[];
    int touchingGuideCount = 0;

    final allowed = allowedFormats;
    for (final barcode in capture.barcodes) {
      if (allowed != null &&
          barcode.format != BarcodeFormat.unknown &&
          !allowed.contains(barcode.format)) {
        continue;
      }
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final clean = barcode.format == BarcodeFormat.qrCode
          ? SupabaseService.sanitizeBarcodePayload(raw)
          : SupabaseService.sanitizeScannedSerial(raw);
      if (clean.length < _minCameraSerialLength) continue;
      if (barcode.format != BarcodeFormat.qrCode &&
          !SupabaseService.isValidSerial(clean,
              minLength: _minCameraSerialLength)) {
        continue;
      }

      if (guideRect != null && widgetSize != null && !previewSize.isEmpty) {
        if (doesBarcodeTouchGuide(
          barcode: barcode,
          guideRect: guideRect,
          widgetSize: widgetSize,
          previewSize: previewSize,
        )) {
          touchingGuideCount++;
        }
        if (!isBarcodeInGuide(
          barcode: barcode,
          guideRect: guideRect,
          widgetSize: widgetSize,
          previewSize: previewSize,
        )) {
          continue;
        }
      } else {
        touchingGuideCount++;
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
    for (final item in eligibleBarcodes) {
      if (_lastSeenSubmittedLabels.containsKey(item.clean)) {
        _lastSeenSubmittedLabels[item.clean] = now;
      }
    }
    if (touchingGuideCount >= 2 || eligibleBarcodes.length >= 2) {
      _ambiguityHoldUntilMs = now + _ambiguityHoldMs;
      _resetConsensus();
      onAmbiguityChanged?.call(true);
      return;
    }
    if (now < _ambiguityHoldUntilMs) {
      _resetConsensus();
      onAmbiguityChanged?.call(true);
      return;
    }
    onAmbiguityChanged?.call(false);

    final selected = eligibleBarcodes.firstOrNull;
    final nearest = selected?.clean;
    final heldLabel =
        nearest != null && _lastSeenSubmittedLabels.containsKey(nearest);

    String? candidate;
    if (selected != null && !heldLabel) {
      final format = selected.barcode.format;
      if (_pendingCandidate == nearest &&
          _pendingFormat == format &&
          (now - _pendingLastSeenMs) <= _consensusFrameGapMs) {
        _pendingCount++;
      } else {
        _pendingCandidate = nearest;
        _pendingFormat = format;
        _pendingCount = 1;
      }
      _pendingLastSeenMs = now;
      if (_pendingCount >= _requiredFramesFor(format)) {
        candidate = nearest;
      }
    } else {
      _resetConsensus();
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
    _resetConsensus();
    _submittingScan = true;
    final submittedCandidate = candidate;
    var scanOutcome = LogOutcome.success;
    Object? scanError;
    try {
      await scan.run(() => onSubmitBarcode(submittedCandidate));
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

/// Returns true if any part of the barcode's bounding box touches or overlaps [guideRect].
bool doesBarcodeTouchGuide({
  required Barcode barcode,
  required Rect guideRect,
  required Size widgetSize,
  required Size previewSize,
  BoxFit fit = BoxFit.cover,
}) {
  final corners = getBarcodeCornersInWidget(
    barcode: barcode,
    widgetSize: widgetSize,
    previewSize: previewSize,
    fit: fit,
  );
  if (corners == null || corners.isEmpty) {
    return false;
  }

  final allowedRect = guideRect;
  if (corners.length == 1) {
    return allowedRect.contains(corners.first);
  }
  double minX = corners.first.dx;
  double maxX = corners.first.dx;
  double minY = corners.first.dy;
  double maxY = corners.first.dy;
  for (final c in corners.skip(1)) {
    if (c.dx < minX) minX = c.dx;
    if (c.dx > maxX) maxX = c.dx;
    if (c.dy < minY) minY = c.dy;
    if (c.dy > maxY) maxY = c.dy;
  }
  if (maxX == minX || maxY == minY) {
    return corners.any(allowedRect.contains);
  }
  return Rect.fromLTRB(minX, minY, maxX, maxY).overlaps(allowedRect);
}

/// Converts barcode corner points to widget coordinates and determines if the
/// entire barcode lies within the guide reticle.
bool isBarcodeInGuide({
  required Barcode barcode,
  required Rect guideRect,
  required Size widgetSize,
  required Size previewSize,
  BoxFit fit = BoxFit.cover,
}) {
  final corners = getBarcodeCornersInWidget(
    barcode: barcode,
    widgetSize: widgetSize,
    previewSize: previewSize,
    fit: fit,
  );
  if (corners == null || corners.isEmpty) {
    return false;
  }

  // All corners of the barcode must sit strictly inside the white guide box.
  final allowedRect = guideRect.deflate(8.0);
  if (allowedRect.isEmpty) {
    return false;
  }
  for (final corner in corners) {
    if (!allowedRect.contains(corner)) {
      return false;
    }
  }
  return true;
}

/// Computes the center of the barcode mapped into widget coordinate space.
Offset? getBarcodeCenterInWidget({
  required Barcode barcode,
  Size? widgetSize,
  Size? previewSize,
  BoxFit fit = BoxFit.cover,
}) {
  final corners = getBarcodeCornersInWidget(
    barcode: barcode,
    widgetSize: widgetSize,
    previewSize: previewSize,
    fit: fit,
  );
  if (corners == null || corners.isEmpty) {
    return null;
  }

  double sumX = 0;
  double sumY = 0;
  for (final c in corners) {
    sumX += c.dx;
    sumY += c.dy;
  }
  return Offset(sumX / corners.length, sumY / corners.length);
}

/// Maps all barcode corner points into widget coordinate space.
List<Offset>? getBarcodeCornersInWidget({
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

  return barcode.corners
      .map((c) => Offset(
            textureWindow.left + (c.dx * normScaleX) * sx,
            textureWindow.top + (c.dy * normScaleY) * sy,
          ))
      .toList(growable: false);
}
