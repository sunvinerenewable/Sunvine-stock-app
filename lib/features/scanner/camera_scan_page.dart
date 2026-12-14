import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;

import 'package:lucide_icons_flutter/lucide_icons.dart';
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
import 'package:sunvine_scanner/features/scanner/scan_guide.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class CameraScanPage extends StatefulWidget {
  const CameraScanPage({super.key});

  @visibleForTesting
  static void resetPreferencesForTest() {
    _CameraScanPageState._cachedSymbologyMode = null;
    _CameraScanPageState._cachedGuideOrientation = null;
  }

  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  static const _linear1DFormats = <BarcodeFormat>[
    BarcodeFormat.code128,
    BarcodeFormat.code39,
    BarcodeFormat.code93,
    BarcodeFormat.codabar,
    BarcodeFormat.ean13,
    BarcodeFormat.ean8,
    BarcodeFormat.itf,
    BarcodeFormat.upcA,
    BarcodeFormat.upcE,
  ];
  static const _allSupportedFormats = <BarcodeFormat>[
    BarcodeFormat.qrCode,
    ..._linear1DFormats,
  ];
  static final Set<BarcodeFormat> _linear1DFormatSet =
      _linear1DFormats.toSet();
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
  Color _feedbackColor = Colors.white;

  late final CameraSession _session;

  @override
  void initState() {
    super.initState();
    unawaited(WakelockPlus.enable().catchError((_) {}));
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
        if (mounted) setState(() {});
      },
      onCameraStarted: () {
        if (_zoomScale > 0.01) {
          unawaited(_session.camera.setZoomScale(_zoomScale).catchError((_) {}));
        }
      },
      onSubmitBarcode: (candidate) async {
        final cubit = context.read<ContinuousScannerCubit>();
        await cubit.processBarcode(candidate);
      },
    );
    AppLogger.record(
        LogEvent.cameraRoute, LogCategory.camera, LogOutcome.started,
        operation: _cameraOperation);
    WidgetsBinding.instance.addObserver(this);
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
  }

  Future<void> _setZoomScale(double nextZoom) async {
    final clamped = nextZoom.clamp(0.0, 1.0);
    if ((clamped - _zoomScale).abs() < 0.01) return;
    setState(() => _zoomScale = clamped);
    try {
      await _session.camera.setZoomScale(clamped);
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
    if (_preferencesReady) _session.syncCamera();
  }

  Future<void> _onDetect(
    BarcodeCapture capture, {
    Rect? guideRect,
    Size? widgetSize,
    required MobileScannerController sourceController,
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
      _session.stopCamera();
    }
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _session.dispose();
    _ambiguousTarget.dispose();
    _feedbackFade.dispose();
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

    try {
      final editCtrl = TextEditingController(text: serial);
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
        await context
            .read<ContinuousScannerCubit>()
            .processBarcode(newSerial, replaceId: id);
      }
    } finally {
      _dialogOpen = false;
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
        context.read<ContinuousScannerCubit>().removeItem(id);
      }
    } finally {
      _dialogOpen = false;
    }
  }

  Future<void> _openManualEntry() async {
    _dialogOpen = true;

    try {
      final ctrl = TextEditingController();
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
        await context.read<ContinuousScannerCubit>().processBarcode(result);
      }
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<ContinuousScannerCubit, ContinuousScannerState>(
      listenWhen: (previous, next) {
        if (next.lastAlert != null) {
          return previous.lastAlert != next.lastAlert;
        }
        final latest = next.stagingItems.firstOrNull;
        return latest?['status'] == 'VERIFYING' &&
            !previous.stagingItems.any((item) => identical(item, latest));
      },
      listener: (_, state) {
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
      },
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
                final bottomSafe =
                    AppTheme.bottomBarClearance(context) + 172.0;
                final availH =
                    math.max(180.0, size.height - topSafe - bottomSafe);
                final centerY = topSafe + availH / 2;
                final Rect guideRect;
                if (_symbologyMode == ScannerSymbologyMode.qrCode) {
                  final guideSide =
                      math.min(size.width * 0.78, availH * 0.84);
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

                return GestureDetector(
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
                        errorBuilder: (_, error, __) => _buildCameraError(error),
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
                                      builder: (_, __) => ScanGuidePainterWidget(
                                        guideRect: rect,
                                        flashColor: _feedbackColor,
                                        flashStrength: 1 - _feedbackFade.value,
                                        isActive: true,
                                      ),
                                    ),
                                  ),
                                ),
                                Positioned(
                                  top: rect.bottom + 12,
                                  left: 24,
                                  right: 24,
                                  child: ValueListenableBuilder<bool>(
                                    valueListenable: _ambiguousTarget,
                                    builder: (_, ambiguous, __) {
                                      if (!ambiguous) {
                                        return const SizedBox.shrink();
                                      }
                                      return Center(
                                        child: Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 14,
                                            vertical: 8,
                                          ),
                                          decoration: BoxDecoration(
                                            color: Colors.amber.shade900
                                                .withValues(alpha: 0.92),
                                            borderRadius:
                                                BorderRadius.circular(20),
                                            border: Border.all(
                                              color: Colors.amber.shade300
                                                  .withValues(alpha: 0.6),
                                            ),
                                          ),
                                          child: const Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              Icon(LucideIcons.scanLine,
                                                  color: Colors.white, size: 15),
                                              SizedBox(width: 6),
                                              Text(
                                                'Center one barcode',
                                                style: TextStyle(
                                                  color: Colors.white,
                                                  fontSize: 12,
                                                  fontWeight: FontWeight.w700,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                                ),
                              ],
                            );
                          },
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),

            Positioned.fill(
              child:
                  BlocBuilder<ContinuousScannerCubit, ContinuousScannerState>(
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
                              child:
                                  _buildBottomPanel(context, state, latestItem),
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
  }

  // ─── Top Overlay Bar ──────────────────────────────────────────────────────
  Widget _buildTopBar(
          BuildContext context, ContinuousScannerState state, bool isInward) =>
      buildCameraTopBar(
        context: context,
        state: state,
        isInward: isInward,
        camera: _session.camera,
        onQueue: _queue,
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
