import 'dart:async';

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// Controls the native Android CameraX [PreviewView] + decoupled ML Kit stream.
class NativeCameraController {
  NativeCameraController({
    required this.onDetect,
    this.onError,
  });

  static const _methodChannel = MethodChannel('sunvine/native-camera-control');
  static const _eventChannel = EventChannel('sunvine/native-camera-events');

  final void Function(BarcodeCapture capture) onDetect;
  final void Function(String code)? onError;

  final ValueNotifier<TorchState> torchState = ValueNotifier<TorchState>(
    TorchState.off,
  );
  final ValueNotifier<bool> isRunning = ValueNotifier<bool>(false);

  StreamSubscription<dynamic>? _eventSub;
  bool _viewCreated = false;
  bool _pendingStart = false;
  bool _disposed = false;
  double _pendingZoom = 0.0;
  String _pendingMode = '1d';
  Rect? _lastSentGuideRect;
  Size? _lastSentWidgetSize;

  void attachPlatformView() {
    if (_disposed) return;
    _viewCreated = true;
    _eventSub ??= _eventChannel.receiveBroadcastStream().listen(
      _handleEvent,
      onError: (_) {},
    );
    unawaited(_syncMode());
    unawaited(_syncScanRegion());
    if (_pendingStart) {
      _pendingStart = false;
      unawaited(start());
    }
  }

  Future<void> start() async {
    if (_disposed) return;
    if (!_viewCreated) {
      _pendingStart = true;
      return;
    }
    try {
      await _methodChannel.invokeMethod<bool>('start');
      if (_pendingZoom > 0.01) {
        await setZoomScale(_pendingZoom);
      }
    } on PlatformException catch (error) {
      onError?.call(error.code);
    } catch (_) {
      onError?.call('camera_start_failed');
    }
  }

  Future<void> stop() async {
    _pendingStart = false;
    if (!_viewCreated || _disposed) return;
    try {
      await _methodChannel.invokeMethod<void>('stop');
    } catch (_) {}
  }

  Future<void> toggleTorch() async {
    if (!_viewCreated || _disposed) return;
    try {
      await _methodChannel.invokeMethod<bool>('toggleTorch');
    } catch (_) {}
  }

  Future<void> switchCamera() async {
    if (!_viewCreated || _disposed) return;
    try {
      await _methodChannel.invokeMethod<bool>('switchCamera');
    } catch (_) {}
  }

  Future<void> setZoomScale(double zoom) async {
    final clamped = zoom.clamp(0.0, 1.0);
    _pendingZoom = clamped;
    if (!_viewCreated || _disposed) return;
    try {
      await _methodChannel.invokeMethod<void>('setZoom', {'zoom': clamped});
    } catch (_) {}
  }

  Future<void> setSymbologyMode(bool isQrMode) async {
    final mode = isQrMode ? 'qr' : '1d';
    if (mode == _pendingMode && _viewCreated) return;
    _pendingMode = mode;
    await _syncMode();
  }

  Future<void> _syncMode() async {
    if (!_viewCreated || _disposed) return;
    try {
      await _methodChannel.invokeMethod<void>('setMode', {'mode': _pendingMode});
    } catch (_) {}
  }

  Future<void> setScanRegion(Rect guideRect, Size widgetSize) async {
    if (widgetSize.isEmpty || guideRect.isEmpty) return;
    if (_lastSentGuideRect == guideRect && _lastSentWidgetSize == widgetSize) {
      return;
    }
    _lastSentGuideRect = guideRect;
    _lastSentWidgetSize = widgetSize;
    await _syncScanRegion();
  }

  Future<void> _syncScanRegion() async {
    final rect = _lastSentGuideRect;
    final size = _lastSentWidgetSize;
    if (!_viewCreated || _disposed || rect == null || size == null || size.isEmpty) {
      return;
    }
    try {
      await _methodChannel.invokeMethod<void>('setScanRegion', {
        'left': (rect.left / size.width).clamp(0.0, 1.0),
        'top': (rect.top / size.height).clamp(0.0, 1.0),
        'right': (rect.right / size.width).clamp(0.0, 1.0),
        'bottom': (rect.bottom / size.height).clamp(0.0, 1.0),
        'widgetWidth': size.width,
        'widgetHeight': size.height,
      });
    } catch (_) {}
  }

  Future<void> focusAt(Offset localPosition) async {
    if (!_viewCreated || _disposed) return;
    try {
      await _methodChannel.invokeMethod<void>('focusAt', {
        'x': localPosition.dx,
        'y': localPosition.dy,
      });
    } catch (_) {}
  }

  void _handleEvent(dynamic raw) {
    if (_disposed || raw is! Map) return;
    final type = raw['type'];
    if (type == 'barcodes') {
      final capture = parseBarcodeCapture(raw);
      if (capture != null) {
        onDetect(capture);
      }
      return;
    }
    if (type == 'state') {
      isRunning.value = raw['running'] == true;
      torchState.value = switch (raw['torchState']) {
        'on' => TorchState.on,
        'unavailable' => TorchState.unavailable,
        _ => TorchState.off,
      };
      final error = raw['error'];
      if (error is String && error.isNotEmpty) {
        onError?.call(error);
      }
    }
  }

  /// Parses a native ML Kit event payload into a [BarcodeCapture].
  @visibleForTesting
  static BarcodeCapture? parseBarcodeCapture(Map<Object?, Object?> event) {
    final width = (event['width'] as num?)?.toDouble() ?? 0.0;
    final height = (event['height'] as num?)?.toDouble() ?? 0.0;
    final rawBarcodes = event['barcodes'];
    if (rawBarcodes is! List || rawBarcodes.isEmpty) return null;

    final barcodes = <Barcode>[];
    for (final entry in rawBarcodes) {
      if (entry is! Map) continue;
      final value = entry['rawValue'] as String?;
      if (value == null || value.trim().isEmpty) continue;
      final formatCode = (entry['format'] as num?)?.toInt() ?? -1;
      final rawCorners = entry['corners'];
      final corners = <Offset>[];
      if (rawCorners is List) {
        for (final pt in rawCorners) {
          if (pt is List && pt.length >= 2) {
            final dx = (pt[0] as num?)?.toDouble();
            final dy = (pt[1] as num?)?.toDouble();
            if (dx != null && dy != null) {
              corners.add(Offset(dx, dy));
            }
          }
        }
      }
      barcodes.add(
        Barcode(
          rawValue: value,
          format: mapMlKitFormat(formatCode),
          corners: corners,
        ),
      );
    }

    if (barcodes.isEmpty) return null;
    return BarcodeCapture(
      barcodes: barcodes,
      size: Size(width, height),
    );
  }

  /// Maps Android ML Kit `Barcode.FORMAT_*` integers to [BarcodeFormat].
  @visibleForTesting
  static BarcodeFormat mapMlKitFormat(int mlKitFormat) => switch (mlKitFormat) {
        1 => BarcodeFormat.code128,
        2 => BarcodeFormat.code39,
        4 => BarcodeFormat.code93,
        8 => BarcodeFormat.codabar,
        32 => BarcodeFormat.ean13,
        64 => BarcodeFormat.ean8,
        128 => BarcodeFormat.itf,
        256 => BarcodeFormat.qrCode,
        512 => BarcodeFormat.upcA,
        1024 => BarcodeFormat.upcE,
        _ => BarcodeFormat.unknown,
      };

  void dispose() {
    _disposed = true;
    unawaited(_eventSub?.cancel());
    _eventSub = null;
    torchState.dispose();
    isRunning.dispose();
  }
}

/// Hosts the native Android CameraX [PreviewView].
class NativeCameraPreview extends StatelessWidget {
  const NativeCameraPreview({
    super.key,
    required this.controller,
  });

  final NativeCameraController controller;

  @override
  Widget build(BuildContext context) {
    return AndroidView(
      viewType: 'sunvine/native-camera',
      layoutDirection: TextDirection.ltr,
      hitTestBehavior: PlatformViewHitTestBehavior.transparent,
      onPlatformViewCreated: (_) => controller.attachPlatformView(),
    );
  }
}
