import 'dart:async';
import 'dart:math' as math;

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

  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage>
    with WidgetsBindingObserver, SingleTickerProviderStateMixin {
  late final MobileScannerController _camera = MobileScannerController(
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 100,
    facing: CameraFacing.back,
    torchEnabled: false,
    autoStart: false,
  );

  final _cameraOperation = AppLogger.operation();
  final _diagnostics = AppLogger.verbose;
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
    WakelockPlus.enable();
    _session = CameraSession(
      camera: _camera,
      cameraOperation: _cameraOperation,
      diagnostics: _diagnostics,
      isMounted: () => mounted,
      isDialogOpen: () => _dialogOpen,
      onSubmitBarcode: (candidate) async {
        final cubit = context.read<ContinuousScannerCubit>();
        await cubit.processBarcode(candidate);
      },
    );
    AppLogger.record(
        LogEvent.cameraRoute, LogCategory.camera, LogOutcome.started,
        operation: _cameraOperation);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncCamera();
    });
  }

  void _queue(Future<void> Function() work) => _session.queue(work);

  void _syncCamera() => _session.syncCamera();

  Future<void> _onDetect(
    BarcodeCapture capture, {
    Rect? guideRect,
    Size? widgetSize,
  }) =>
      _session.onDetect(
        capture,
        guideRect: guideRect,
        widgetSize: widgetSize,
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
    _feedbackFade.dispose();
    AppLogger.record(
        LogEvent.cameraDispose, LogCategory.camera, LogOutcome.queued,
        operation: _cameraOperation);
    WakelockPlus.disable();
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
                backgroundColor: AppTheme.primaryGreen,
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
                backgroundColor: AppTheme.warningRed,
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
                backgroundColor: AppTheme.primaryGreen,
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
          AlertType.success => AppTheme.primaryGreen,
          AlertType.error => AppTheme.warningRed,
          AlertType.warning => Colors.amber,
          _ => Colors.white,
        };
        _feedbackFade.forward(from: 0);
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
                // Android filters out decoded bounds that cross the guide.
                final guideSide =
                    math.min(size.width * 0.82, size.height * 0.50);
                final guideRect = Rect.fromCenter(
                  center: Offset(size.width / 2, size.height * 0.40),
                  width: guideSide,
                  height: guideSide,
                );

                return Stack(
                  fit: StackFit.expand,
                  children: [
                    MobileScanner(
                      controller: _camera,
                      fit: BoxFit.cover,
                      scanWindow: guideRect,
                      onDetect: (capture) => _onDetect(
                        capture,
                        guideRect: guideRect,
                        widgetSize: size,
                      ),
                      errorBuilder: (_, error, __) => _buildCameraError(error),
                    ),
                    // Scan Guide overlay with Dim Mask + Corner Brackets
                    Positioned.fill(
                      child: RepaintBoundary(
                        child: AnimatedBuilder(
                          animation: _feedbackFade,
                          builder: (_, __) => ScanGuidePainterWidget(
                            guideRect: guideRect,
                            flashColor: _feedbackColor,
                            flashStrength: 1 - _feedbackFade.value,
                            isActive: true,
                          ),
                        ),
                      ),
                    ),
                  ],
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
        camera: _camera,
        onQueue: _queue,
      );

  // ─── Bottom Frosted Panel ─────────────────────────────────────────────────
  Widget _buildBottomPanel(BuildContext context, ContinuousScannerState state,
          Map<String, dynamic>? latestItem) =>
      buildCameraBottomPanel(
        context: context,
        state: state,
        latestItem: latestItem,
        onOpenManualEntry: _openManualEntry,
        onEditSerial: _editSerial,
        onConfirmDelete: _confirmDelete,
      );

  Widget _buildCameraError(MobileScannerException error) =>
      buildCameraError(error: error, onRestartCamera: _syncCamera);
}
