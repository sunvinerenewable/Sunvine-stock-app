import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:collection/collection.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/features/scanner/camera_panels.dart';
import 'package:sunvine_scanner/features/scanner/camera_session.dart';
import 'package:sunvine_scanner/features/scanner/modals/serial_format_warning_dialog.dart';
import 'package:sunvine_scanner/features/scanner/native_camera_preview.dart';
import 'package:sunvine_scanner/features/scanner/scan_guide.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/scanner/state/serial_format_validator.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class CameraScanPage extends StatefulWidget {
  const CameraScanPage({
    super.key,
    this.externalState,
    this.onExternalBarcode,
    this.onExternalRemove,
  });

  final ValueListenable<ContinuousScannerState>? externalState;
  final Future<void> Function(String candidate, {String? replaceId})?
      onExternalBarcode;
  final void Function(String id)? onExternalRemove;

  @visibleForTesting
  static void resetPreferencesForTest() {
    _CameraScanPageState._cachedSymbologyMode = null;
    _CameraScanPageState._cachedGuideOrientation = null;
  }

  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage>
    with WidgetsBindingObserver, TickerProviderStateMixin {
  static const _linear1DFormats = <BarcodeFormat>[
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.code93,
    BarcodeFormat.codabar,
    BarcodeFormat.ean13,
    BarcodeFormat.itf,
  ];
  static const _allSupportedFormats = <BarcodeFormat>[
    BarcodeFormat.qrCode,
    ..._linear1DFormats,
  ];
  static final Set<BarcodeFormat> _linear1DFormatSet = _linear1DFormats.toSet();
  static const Set<BarcodeFormat> _qrFormatSet = <BarcodeFormat>{
    BarcodeFormat.qrCode,
  };
  static const _prefsFileName = 'scanner_camera_prefs.json';
  static ScannerSymbologyMode? _cachedSymbologyMode;
  static GuideOrientation? _cachedGuideOrientation;

  ScannerSymbologyMode _symbologyMode =
      _cachedSymbologyMode ?? ScannerSymbologyMode.linear1D;
  GuideOrientation _guideOrientation =
      _cachedGuideOrientation ?? GuideOrientation.vertical;
  bool _userChangedMode = false;
  bool _userChangedOrientation = false;
  bool _preferencesReady = false;
  double _zoomScale = 0.0;
  double _pinchBaseZoom = 0.0;

  MobileScannerController _createController({
    bool torchEnabled = false,
  }) =>
      MobileScannerController(
        detectionSpeed: DetectionSpeed.normal,
        detectionTimeoutMs: 100,
        facing: CameraFacing.back,
        torchEnabled: torchEnabled,
        autoStart: false,
        formats: _allSupportedFormats,
      );

  Set<BarcodeFormat> _allowedFormatsFor(ScannerSymbologyMode mode) =>
      mode == ScannerSymbologyMode.qrCode ? _qrFormatSet : _linear1DFormatSet;

  final _cameraOperation = AppLogger.operation();
  final _diagnostics = AppLogger.verbose;
  final ValueNotifier<bool> _ambiguousTarget = ValueNotifier<bool>(false);
  bool _dialogOpen = false;
  late final _feedbackFade = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 280),
    value: 1,
  );
  late final _focusAnim = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 600),
    value: 1,
  );
  Offset? _focusPoint;
  Offset? _tapDownPos;
  int _activePointers = 0;
  Color _feedbackColor = Colors.white;

  late final CameraSession _session;
  NativeCameraController? _nativeCamera;
  final ValueNotifier<TorchState> _fallbackTorch =
      ValueNotifier<TorchState>(TorchState.off);
  String? _nativeError;
  Rect? _latestGuideRect;
  Size? _latestWidgetSize;

  bool get _useNativeAndroidCamera =>
      !kIsWeb &&
      defaultTargetPlatform == TargetPlatform.android &&
      !Platform.environment.containsKey('FLUTTER_TEST');

  void _syncFallbackTorch() {
    if (!mounted) return;
    _fallbackTorch.value = _session.camera.value.torchState;
  }

  @override
  void initState() {
    super.initState();
    unawaited(WakelockPlus.enable().catchError((_) {}));
    if (_useNativeAndroidCamera) {
      _nativeCamera = NativeCameraController(
        onDetect: (capture) => _onDetect(
          capture,
          guideRect: _latestGuideRect,
          widgetSize: _latestWidgetSize,
        ),
        onError: (code) {
          if (mounted) setState(() => _nativeError = code);
        },
      )..setSymbologyMode(_symbologyMode == ScannerSymbologyMode.qrCode);
    }
    _session = CameraSession(
      camera: _createController(),
      cameraOperation: _cameraOperation,
      diagnostics: _diagnostics,
      isMounted: () => mounted,
      isDialogOpen: () => _dialogOpen,
      allowedFormats: _allowedFormatsFor(_symbologyMode),
      onAmbiguityChanged: (ambiguous) {
        if (mounted && _ambiguousTarget.value != ambiguous) {
          _ambiguousTarget.value = ambiguous;
        }
      },
      onCreateController: () => _createController(),
      onControllerReplaced: () {
        if (mounted) {
          _session.camera.addListener(_syncFallbackTorch);
          _syncFallbackTorch();
          setState(() {});
        }
      },
      onCameraStarted: () {
        if (_zoomScale > 0.01) {
          unawaited(
              _session.camera.setZoomScale(_zoomScale).catchError((_) {}));
        }
      },
      onSubmitBarcode: (candidate) async {
        final external = widget.onExternalBarcode;
        if (external != null) {
          await external(candidate);
          return;
        }
        final cubit = context.read<ContinuousScannerCubit>();
        await cubit.processBarcode(candidate);
      },
    );
    if (!_useNativeAndroidCamera) {
      _session.camera.addListener(_syncFallbackTorch);
    }
    AppLogger.record(
        LogEvent.cameraRoute, LogCategory.camera, LogOutcome.started,
        operation: _cameraOperation);
    WidgetsBinding.instance.addObserver(this);
    widget.externalState?.addListener(_onExternalStateChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      await _loadCameraPrefs();
      _preferencesReady = true;
      if (mounted) _syncCamera();
    });
  }

  Future<void> _loadCameraPrefs() async {
    if (_cachedSymbologyMode != null && _cachedGuideOrientation != null) {
      return;
    }
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_prefsFileName');
      if (!await file.exists()) return;
      final decoded = jsonDecode(await file.readAsString());
      if (decoded is! Map<String, dynamic> || !mounted) return;
      final savedMode = decoded['mode'] == 'qr'
          ? ScannerSymbologyMode.qrCode
          : ScannerSymbologyMode.linear1D;
      final savedOrientation = decoded['oneDOrientation'] == 'horizontal'
          ? GuideOrientation.horizontal
          : GuideOrientation.vertical;
      _cachedSymbologyMode ??= savedMode;
      _cachedGuideOrientation ??= savedOrientation;

      if (!_userChangedOrientation && savedOrientation != _guideOrientation) {
        setState(() => _guideOrientation = savedOrientation);
      }
      if (!_userChangedMode && savedMode != _symbologyMode) {
        _applySymbologyMode(savedMode, persist: false);
      }
    } catch (_) {
      // Best-effort local preference restore.
    }
  }

  Future<void> _saveCameraPrefs() async {
    try {
      final dir = await getApplicationSupportDirectory();
      final file = File('${dir.path}/$_prefsFileName');
      await file.writeAsString(jsonEncode({
        'mode': _symbologyMode == ScannerSymbologyMode.qrCode ? 'qr' : '1d',
        'oneDOrientation': _guideOrientation == GuideOrientation.horizontal
            ? 'horizontal'
            : 'vertical',
      }));
    } catch (_) {
      // Best-effort local preference persistence.
    }
  }

  void _applySymbologyMode(
    ScannerSymbologyMode nextMode, {
    bool persist = true,
  }) {
    if (nextMode == _symbologyMode) return;
    setState(() {
      _symbologyMode = nextMode;
    });
    _cachedSymbologyMode = nextMode;
    if (persist) {
      _userChangedMode = true;
      _saveCameraPrefs();
    }
    _session.setAllowedFormats(_allowedFormatsFor(nextMode));
    unawaited(_nativeCamera
        ?.setSymbologyMode(nextMode == ScannerSymbologyMode.qrCode));
  }

  void _triggerTapFocus(Offset localPosition) {
    if (_nativeCamera == null) return;
    unawaited(_nativeCamera!.focusAt(localPosition));
    setState(() => _focusPoint = localPosition);
    _focusAnim.forward(from: 0);
  }

  Future<void> _setZoomScale(double nextZoom) async {
    final clamped = nextZoom.clamp(0.0, 1.0);
    if ((clamped - _zoomScale).abs() < 0.01) return;
    setState(() => _zoomScale = clamped);
    try {
      if (_nativeCamera != null) {
        await _nativeCamera!.setZoomScale(clamped);
      } else {
        await _session.camera.setZoomScale(clamped);
      }
    } catch (_) {}
  }

  void _cycleZoom() {
    if (_zoomScale < 0.20) {
      _setZoomScale(0.25);
    } else if (_zoomScale < 0.45) {
      _setZoomScale(0.50);
    } else {
      _setZoomScale(0.0);
    }
  }

  void _toggleGuideOrientation() {
    final next = _guideOrientation == GuideOrientation.vertical
        ? GuideOrientation.horizontal
        : GuideOrientation.vertical;
    setState(() {
      _guideOrientation = next;
    });
    _cachedGuideOrientation = next;
    _userChangedOrientation = true;
    _saveCameraPrefs();
  }

  void _queue(Future<void> Function() work) => _session.queue(work);

  void _syncCamera() {
    if (!_preferencesReady) return;
    if (_nativeCamera != null) {
      if (_nativeError != null) {
        setState(() => _nativeError = null);
      }
      unawaited(_nativeCamera!.start());
    } else {
      _session.syncCamera();
    }
  }

  Future<void> _onDetect(
    BarcodeCapture capture, {
    Rect? guideRect,
    Size? widgetSize,
    MobileScannerController? sourceController,
  }) =>
      _session.onDetect(
        capture,
        guideRect: guideRect,
        widgetSize: widgetSize,
        sourceController: sourceController,
      );

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLogger.record(
        LogEvent.cameraLifecycle,
        LogCategory.lifecycle,
        state == AppLifecycleState.resumed
            ? LogOutcome.started
            : LogOutcome.ignored,
        operation: _cameraOperation);
    // Release camera on background, automatically recover on foreground
    if (state == AppLifecycleState.resumed) {
      _syncCamera();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      if (_nativeCamera != null) {
        unawaited(_nativeCamera!.stop());
      } else {
        _session.stopCamera();
      }
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    widget.externalState?.removeListener(_onExternalStateChanged);
    _session.camera.removeListener(_syncFallbackTorch);
    _nativeCamera?.dispose();
    _fallbackTorch.dispose();
    _session.dispose();
    _ambiguousTarget.dispose();
    _feedbackFade.dispose();
    _focusAnim.dispose();
    AppLogger.record(
        LogEvent.cameraDispose, LogCategory.camera, LogOutcome.queued,
        operation: _cameraOperation);
    WakelockPlus.disable().catchError((_) {});
    super.dispose();
  }

  Future<void> _editSerial(Map<String, dynamic> item) async {
    final serial = item['rawSerial'] as String? ?? '';
    final id = item['id'] as String? ?? serial;
    _dialogOpen = true;
    final editCtrl = TextEditingController(text: serial);

    try {
      final newSerial = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Edit Serial',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: TextField(
            controller: editCtrl,
            autofocus: true,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              suffixIcon: ScannerKeyboardButton(),
              suffixIconConstraints: BoxConstraints(),
              labelText: 'Barcode Serial',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dark.accentFill,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final text = editCtrl.text.trim();
                if (text.isNotEmpty) Navigator.pop(ctx, text);
              },
              child: const Text('Update'),
            ),
          ],
        ),
      );

      if (newSerial != null && newSerial.isNotEmpty && mounted) {
        final external = widget.onExternalBarcode;
        if (external != null) {
          await external(newSerial, replaceId: id);
        } else {
          await context
              .read<ContinuousScannerCubit>()
              .processBarcode(newSerial, replaceId: id);
        }
      }
    } finally {
      _dialogOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => editCtrl.dispose());
      _drainDeferredFormatWarning();
    }
  }

  Future<void> _confirmDelete(Map<String, dynamic> item) async {
    final serial = item['serialNormalized'] as String? ?? '';
    final id = item['id'] as String? ?? serial;
    _dialogOpen = true;

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Delete Scan?',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: Text(
            'Remove "$serial" from this batch?',
            style: const TextStyle(fontSize: 13),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.of(ctx).danger,
                foregroundColor: Colors.white,
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: const Text('Delete'),
            ),
          ],
        ),
      );

      if (confirmed == true && mounted) {
        final externalRemove = widget.onExternalRemove;
        if (externalRemove != null) {
          externalRemove(id);
        } else {
          context.read<ContinuousScannerCubit>().removeItem(id);
        }
      }
    } finally {
      _dialogOpen = false;
      _drainDeferredFormatWarning();
    }
  }

  Future<void> _openManualEntry() async {
    _dialogOpen = true;
    final ctrl = TextEditingController();

    try {
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
          scrollable: true,
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: const Text('Manual Entry',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
          content: TextField(
            controller: ctrl,
            autofocus: true,
            style: const TextStyle(fontFamily: 'monospace', fontSize: 13),
            textCapitalization: TextCapitalization.characters,
            decoration: const InputDecoration(
              suffixIcon: ScannerKeyboardButton(),
              suffixIconConstraints: BoxConstraints(),
              hintText: 'Type serial number...',
              border: OutlineInputBorder(),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.dark.accentFill,
                foregroundColor: Colors.white,
              ),
              onPressed: () {
                final text = ctrl.text.trim();
                if (text.isNotEmpty) Navigator.pop(ctx, text);
              },
              child: const Text('Add Serial'),
            ),
          ],
        ),
      );

      if (result != null && result.isNotEmpty && mounted) {
        final external = widget.onExternalBarcode;
        if (external != null) {
          await external(result);
        } else {
          await context.read<ContinuousScannerCubit>().processBarcode(result);
        }
      }
    } finally {
      _dialogOpen = false;
      WidgetsBinding.instance.addPostFrameCallback((_) => ctrl.dispose());
      _drainDeferredFormatWarning();
    }
  }

  void _drainDeferredFormatWarning() {
    if (!mounted || _dialogOpen || widget.externalState != null) return;
    final warning =
        context.read<ContinuousScannerCubit>().state.pendingFormatWarning;
    if (warning != null) {
      unawaited(_showFormatWarning(warning));
    }
  }

  Future<void> _showFormatWarning(SerialFormatWarning warning) async {
    if (_dialogOpen || !mounted) return;
    final cubit = context.read<ContinuousScannerCubit>();
    _dialogOpen = true;
    var keep = false;
    try {
      keep = await SerialFormatWarningDialog.show(context, warning);
    } finally {
      _dialogOpen = false;
      if (!cubit.isClosed) {
        await cubit.resolvePendingFormatWarning(keep: mounted && keep);
      }
    }
  }

  void _onExternalStateChanged() {
    final state = widget.externalState?.value;
    if (state == null || !mounted) return;
    _applyAlertFeedback(state);
  }

  void _applyAlertFeedback(ContinuousScannerState state) {
    final warning = state.pendingFormatWarning;
    if (warning != null && (ModalRoute.of(context)?.isCurrent ?? true)) {
      _feedbackColor = AppColors.dark.warning;
      if (MediaQuery.disableAnimationsOf(context)) {
        _feedbackFade.value = 1;
      } else {
        _feedbackFade.forward(from: 0);
      }
      unawaited(_showFormatWarning(warning));
      return;
    }
    _feedbackColor = switch (state.lastAlert?.type) {
      AlertType.success => AppColors.dark.accentText,
      AlertType.error => AppColors.dark.danger,
      AlertType.warning => AppColors.dark.warning,
      _ => Colors.white,
    };
    if (MediaQuery.disableAnimationsOf(context)) {
      _feedbackFade.value = 1;
    } else {
      _feedbackFade.forward(from: 0);
    }
  }

  @override
  Widget build(BuildContext context) {
    final external = widget.externalState;
    final scaffold = AnnotatedRegion<SystemUiOverlayStyle>(
      value: AppTheme.systemOverlayStyle(Brightness.dark),
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            // 1. Full-screen Camera Viewport
            LayoutBuilder(
              builder: (context, constraints) {
                final size = constraints.biggest;
                final topSafe = MediaQuery.paddingOf(context).top + 68.0;
                final bottomSafe = AppTheme.bottomBarClearance(context) + 172.0;
                final availH =
                    math.max(180.0, size.height - topSafe - bottomSafe);
                final centerY = topSafe + availH / 2;
                final Rect guideRect;
                if (_symbologyMode == ScannerSymbologyMode.qrCode) {
                  final guideSide = math.min(size.width * 0.78, availH * 0.84);
                  guideRect = Rect.fromCenter(
                    center: Offset(size.width / 2, centerY),
                    width: guideSide,
                    height: guideSide,
                  );
                } else if (_guideOrientation == GuideOrientation.horizontal) {
                  guideRect = Rect.fromCenter(
                    center: Offset(size.width / 2, centerY),
                    width: math.min(size.width * 0.88, 420.0),
                    height: math.min(availH * 0.46, 160.0),
                  );
                } else {
                  guideRect = Rect.fromCenter(
                    center: Offset(size.width / 2, centerY),
                    width: math.min(size.width * 0.42, 185.0),
                    height: math.min(availH * 0.88, 390.0),
                  );
                }
                final controller = _session.camera;
                final reduceMotion = MediaQuery.disableAnimationsOf(context);
                final regionChanged =
                    _latestGuideRect != guideRect || _latestWidgetSize != size;
                _latestGuideRect = guideRect;
                _latestWidgetSize = size;
                if (regionChanged) {
                  unawaited(_nativeCamera?.setScanRegion(guideRect, size));
                }

                return Listener(
                  onPointerDown: (event) {
                    _activePointers++;
                    if (_activePointers == 1) {
                      _tapDownPos = event.localPosition;
                    } else {
                      _tapDownPos = null;
                    }
                  },
                  onPointerUp: (event) {
                    final start = _tapDownPos;
                    if (_activePointers == 1 &&
                        start != null &&
                        (event.localPosition - start).distance < 14.0) {
                      _triggerTapFocus(event.localPosition);
                    }
                    _activePointers = math.max(0, _activePointers - 1);
                    if (_activePointers == 0) _tapDownPos = null;
                  },
                  onPointerCancel: (_) {
                    _activePointers = math.max(0, _activePointers - 1);
                    if (_activePointers == 0) _tapDownPos = null;
                  },
                  child: GestureDetector(
                    behavior: HitTestBehavior.translucent,
                    onScaleStart: (_) => _pinchBaseZoom = _zoomScale,
                    onScaleUpdate: (details) {
                      if (details.pointerCount < 2) return;
                      _setZoomScale(
                          _pinchBaseZoom + (details.scale - 1.0) * 0.45);
                    },
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        if (_nativeCamera != null)
                          if (_nativeError != null)
                            _buildCameraError(
                              MobileScannerException(
                                errorCode: _nativeError == 'permission_denied'
                                    ? MobileScannerErrorCode.permissionDenied
                                    : MobileScannerErrorCode.genericError,
                              ),
                            )
                          else
                            NativeCameraPreview(controller: _nativeCamera!)
                        else
                          MobileScanner(
                            key: ObjectKey(controller),
                            controller: controller,
                            fit: BoxFit.cover,
                            scanWindow: guideRect.inflate(16.0),
                            onDetect: (capture) => _onDetect(
                              capture,
                              guideRect: guideRect,
                              widgetSize: size,
                              sourceController: controller,
                            ),
                            errorBuilder: (_, error, __) =>
                                _buildCameraError(error),
                          ),
                        // Smoothly morph scan guide shape & ambiguity badge on 1D/QR switches
                        Positioned.fill(
                          child: TweenAnimationBuilder<Rect?>(
                            tween: RectTween(begin: guideRect, end: guideRect),
                            duration: reduceMotion
                                ? Duration.zero
                                : const Duration(milliseconds: 260),
                            curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                            builder: (_, animatedRect, __) {
                              final rect = animatedRect ?? guideRect;
                              return Stack(
                                fit: StackFit.expand,
                                children: [
                                  Positioned.fill(
                                    child: RepaintBoundary(
                                      child: AnimatedBuilder(
                                        animation: _feedbackFade,
                                        builder: (_, __) =>
                                            ScanGuidePainterWidget(
                                          guideRect: rect,
                                          flashColor: _feedbackColor,
                                          flashStrength:
                                              1 - _feedbackFade.value,
                                          isActive: true,
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              );
                            },
                          ),
                        ),
                        if (_focusPoint != null)
                          AnimatedBuilder(
                            animation: _focusAnim,
                            builder: (_, __) {
                              final t = _focusAnim.value;
                              if (t >= 1.0) return const SizedBox.shrink();
                              final opacity = t < 0.7
                                  ? 1.0
                                  : ((1.0 - t) / 0.3).clamp(0.0, 1.0);
                              final scale = 1.22 -
                                  0.22 *
                                      Curves.easeOutCubic
                                          .transform(t.clamp(0.0, 0.45) / 0.45);
                              return Positioned(
                                left: _focusPoint!.dx - 24,
                                top: _focusPoint!.dy - 24,
                                child: IgnorePointer(
                                  child: Opacity(
                                    opacity: opacity,
                                    child: Transform.scale(
                                      scale: scale,
                                      child: Container(
                                        width: 48,
                                        height: 48,
                                        alignment: Alignment.center,
                                        decoration: BoxDecoration(
                                          shape: BoxShape.circle,
                                          color: Colors.white
                                              .withValues(alpha: 0.06),
                                          border: Border.all(
                                            color: Colors.white
                                                .withValues(alpha: 0.92),
                                            width: 1.5,
                                          ),
                                        ),
                                        child: Container(
                                          width: 4,
                                          height: 4,
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: Colors.white
                                                .withValues(alpha: 0.85),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              );
                            },
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),

            Positioned.fill(
              child: external != null
                  ? ValueListenableBuilder<ContinuousScannerState>(
                      valueListenable: external,
                      builder: (context, state, _) {
                        final isInward = state.scanMode == ScanMode.inward;
                        final scanned = state.stagingItems.firstOrNull;
                        final latestItem = isInward && scanned != null
                            ? state.inwardItem(scanned)
                            : scanned;
                        return SafeArea(
                          top: false,
                          bottom: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildTopBar(context, state, isInward),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: SingleChildScrollView(
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    child: _buildBottomPanel(
                                        context, state, latestItem),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    )
                  : BlocBuilder<ContinuousScannerCubit, ContinuousScannerState>(
                      builder: (context, state) {
                        final isInward = state.scanMode == ScanMode.inward;
                        final scanned = state.stagingItems.firstOrNull;
                        final latestItem = isInward && scanned != null
                            ? state.inwardItem(scanned)
                            : scanned;
                        return SafeArea(
                          top: false,
                          bottom: false,
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              _buildTopBar(context, state, isInward),
                              Expanded(
                                child: Align(
                                  alignment: Alignment.bottomCenter,
                                  child: SingleChildScrollView(
                                    physics:
                                        const NeverScrollableScrollPhysics(),
                                    child: _buildBottomPanel(
                                        context, state, latestItem),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
    if (external != null) return scaffold;
    return BlocListener<ContinuousScannerCubit, ContinuousScannerState>(
      listenWhen: (previous, next) {
        if (next.pendingFormatWarning != null &&
            previous.pendingFormatWarning != next.pendingFormatWarning) {
          return true;
        }
        if (next.lastAlert != null) {
          return previous.lastAlert != next.lastAlert;
        }
        final latest = next.stagingItems.firstOrNull;
        return latest?['status'] == 'VERIFYING' &&
            !previous.stagingItems.any((item) => identical(item, latest));
      },
      listener: (_, state) => _applyAlertFeedback(state),
      child: scaffold,
    );
  }

  // ─── Top Overlay Bar ──────────────────────────────────────────────────────
  Widget _buildTopBar(
          BuildContext context, ContinuousScannerState state, bool isInward) =>
      buildCameraTopBar(
        context: context,
        state: state,
        isInward: isInward,
        torchState: _nativeCamera?.torchState ?? _fallbackTorch,
        onToggleTorch: _nativeCamera != null
            ? () => unawaited(_nativeCamera!.toggleTorch())
            : () => _queue(_session.camera.toggleTorch),
        onSwitchCamera: _nativeCamera != null
            ? () => unawaited(_nativeCamera!.switchCamera())
            : () => _queue(_session.camera.switchCamera),
      );

  // ─── Bottom Thumb-Zone Controls ───────────────────────────────────────────
  Widget _buildBottomPanel(BuildContext context, ContinuousScannerState state,
          Map<String, dynamic>? latestItem) =>
      buildCameraBottomPanel(
        context: context,
        state: state,
        latestItem: latestItem,
        symbologyMode: _symbologyMode,
        guideOrientation: _guideOrientation,
        zoomScale: _zoomScale,
        ambiguousTarget: _ambiguousTarget,
        onSymbologyChanged: _applySymbologyMode,
        onToggleGuideOrientation: _toggleGuideOrientation,
        onCycleZoom: _cycleZoom,
        onOpenManualEntry: _openManualEntry,
        onEditSerial: _editSerial,
        onConfirmDelete: _confirmDelete,
      );

  Widget _buildCameraError(MobileScannerException error) =>
      buildCameraError(error: error, onRestartCamera: _syncCamera);
}
