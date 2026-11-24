import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

/// Full-screen camera scanner page (Concept B).
/// Immersive viewfinder with zero-shift overlay for the latest scanned item,
/// corner-mark scan guide, instant feedback, and one-handed controls.
class CameraScanPage extends StatefulWidget {
  const CameraScanPage({super.key});

  @override
  State<CameraScanPage> createState() => _CameraScanPageState();
}

class _CameraScanPageState extends State<CameraScanPage>
    with WidgetsBindingObserver {
  late final MobileScannerController _camera = MobileScannerController(
    autoStart: false,
    detectionSpeed: DetectionSpeed.normal,
    detectionTimeoutMs: 100,
  );

  static Future<void> _cameraWork = Future.value();
  final _cameraOperation = AppLogger.operation();
  final _diagnostics = AppLogger.verbose;
  LogOperation? _firstCandidate;
  int _suppressionWindow = 0;
  int _suppressedHeld = 0;
  int _suppressedBusy = 0;
  int _suppressedCooldown = 0;
  bool _dialogOpen = false;
  static const _scanGapMs = 1500;
  static const _labelAbsentMs = 750;
  final Stopwatch _scanClock = Stopwatch()..start();
  final Map<String, int> _lastSeenSubmittedLabels = {};
  int _nextScanAt = 0;
  bool _submittingScan = false;

  Color? _flashBorderColor;
  Timer? _flashTimer;

  @override
  void initState() {
    super.initState();
    AppLogger.record(LogEvent.cameraRoute, LogCategory.camera,
        LogOutcome.started, operation: _cameraOperation);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncCamera();
    });
  }

  void _queue(Future<void> Function() work) {
    _cameraWork = _cameraWork.then((_) => work()).catchError((Object err) {
      AppLogger.record(LogEvent.cameraError, LogCategory.camera,
          LogOutcome.failed, level: LogLevel.error,
          operation: _cameraOperation, error: err);
    });
  }

  void _syncCamera() => _queue(() async {
        if (!mounted) return;
        final lifecycle = WidgetsBinding.instance.lifecycleState;
        final isResumed =
            lifecycle == null || lifecycle == AppLifecycleState.resumed;
        if (isResumed) {
          if (!_camera.value.isRunning) {
            final start = AppLogger.operation(parent: _cameraOperation);
            await _camera.start();
            final error = _camera.value.error;
            AppLogger.record(LogEvent.cameraStart, LogCategory.camera,
                _camera.value.isRunning ? LogOutcome.success : LogOutcome.failed,
                level: _camera.value.isRunning ? LogLevel.info : LogLevel.error,
                operation: start, timed: true, error: error);
            if (_camera.value.isRunning) {
              AppLogger.record(LogEvent.cameraRoute, LogCategory.performance,
                  LogOutcome.success, operation: _cameraOperation, timed: true);
            }
            _firstCandidate = _diagnostics && _camera.value.isRunning
                ? AppLogger.operation(parent: _cameraOperation)
                : null;
          }
        } else {
          if (_camera.value.isRunning) {
            await _camera.stop();
            AppLogger.record(LogEvent.cameraStop, LogCategory.camera,
                LogOutcome.success, operation: _cameraOperation);
          }
        }
      });

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    AppLogger.record(LogEvent.cameraLifecycle, LogCategory.lifecycle,
        state == AppLifecycleState.resumed ? LogOutcome.started : LogOutcome.ignored,
        operation: _cameraOperation);
    // Release camera on background, automatically recover on foreground
    if (state == AppLifecycleState.resumed) {
      _syncCamera();
    } else if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.inactive ||
        state == AppLifecycleState.hidden) {
      _queue(() async {
        if (_camera.value.isRunning) {
          await _camera.stop();
          AppLogger.record(LogEvent.cameraStop, LogCategory.camera,
              LogOutcome.success, operation: _cameraOperation);
        }
      });
    }
  }

  @override
  void dispose() {
    _flushSuppression();
    WidgetsBinding.instance.removeObserver(this);
    _flashTimer?.cancel();
    _queue(() => _camera.dispose());
    AppLogger.record(LogEvent.cameraDispose, LogCategory.camera,
        LogOutcome.queued, operation: _cameraOperation);
    super.dispose();
  }

  void _flushSuppression() {
    if (_suppressedHeld + _suppressedBusy + _suppressedCooldown == 0) return;
    AppLogger.record(LogEvent.scanSuppression, LogCategory.scanner,
        LogOutcome.ignored, operation: _cameraOperation,
        cooldown: _suppressedCooldown, busy: _suppressedBusy,
        held: _suppressedHeld);
    _suppressedHeld = _suppressedBusy = _suppressedCooldown = 0;
  }

  void _triggerFlash(Color color) {
    _flashTimer?.cancel();
    setState(() => _flashBorderColor = color);
    _flashTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _flashBorderColor = null);
    });
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_dialogOpen) return;
    final lifecycle = WidgetsBinding.instance.lifecycleState;
    if (!mounted || (lifecycle != null && lifecycle != AppLifecycleState.resumed)) {
      return;
    }
    final now = _scanClock.elapsedMilliseconds;
    _lastSeenSubmittedLabels.removeWhere(
      (_, lastSeen) => now - lastSeen >= _labelAbsentMs,
    );
    String? candidate;
    var heldLabel = false;

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final clean = raw.trim();

      if (_lastSeenSubmittedLabels.containsKey(clean)) {
        _lastSeenSubmittedLabels[clean] = now;
        heldLabel = true;
      } else {
        candidate ??= clean;
      }
    }

    if (_diagnostics) {
      if (now - _suppressionWindow >= 2000) {
        _flushSuppression();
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
    final scan = AppLogger.operation(parent: _cameraOperation);
    AppLogger.record(LogEvent.scanCandidate, LogCategory.scanner,
        LogOutcome.started, operation: scan);
    _lastSeenSubmittedLabels[candidate] = now;
    _submittingScan = true;
    try {
      final cubit = context.read<ContinuousScannerCubit>();
      await scan.run(() => cubit.processBarcode(candidate!));
    } finally {
      _nextScanAt = _scanClock.elapsedMilliseconds + _scanGapMs;
      _submittingScan = false;
    }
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
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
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
        await context
            .read<ContinuousScannerCubit>()
            .processBarcode(result);
      }
    } finally {
      _dialogOpen = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ContinuousScannerCubit, ContinuousScannerState>(
      listenWhen: (prev, next) => prev.lastAlert != next.lastAlert,
      listener: (_, state) {
        final type = state.lastAlert?.type;
        if (type == AlertType.success) _triggerFlash(AppTheme.primaryGreen);
        if (type == AlertType.error) _triggerFlash(AppTheme.warningRed);
      },
      builder: (context, state) {
        final isInward = state.scanMode == ScanMode.inward;
        final latestItem = state.stagingItems.firstOrNull;

        return Scaffold(
          backgroundColor: Colors.black,
          body: Stack(
            fit: StackFit.expand,
            children: [
              // 1. Full-screen Camera Viewport
              LayoutBuilder(
                builder: (context, constraints) {
                  final size = constraints.biggest;
                  final guideRect = Rect.fromCenter(
                    center: Offset(size.width / 2, size.height * 0.40),
                    width: size.width * 0.82,
                    height: size.height * 0.28,
                  );

                  return Stack(
                    fit: StackFit.expand,
                    children: [
                      MobileScanner(
                        controller: _camera,
                        fit: BoxFit.cover,
                        scanWindow: guideRect,
                        onDetect: _onDetect,
                        errorBuilder: (_, error, __) =>
                            _buildCameraError(error),
                      ),
                      // Scan Guide overlay with Dim Mask + Corner Brackets
                      Positioned.fill(
                        child: _ScanGuidePainterWidget(
                          guideRect: guideRect,
                          flashColor: _flashBorderColor,
                          isActive: true,
                        ),
                      ),
                    ],
                  );
                },
              ),

              Positioned.fill(
                child: SafeArea(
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
                            child: _buildBottomPanel(context, state, latestItem),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  // ─── Top Overlay Bar ──────────────────────────────────────────────────────
  Widget _buildTopBar(
      BuildContext context, ContinuousScannerState state, bool isInward) {
    return Container(
      padding: EdgeInsets.only(
        top: MediaQuery.of(context).padding.top + 6,
        left: 12,
        right: 12,
        bottom: 12,
      ),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            Colors.black.withValues(alpha: 0.75),
            Colors.black.withValues(alpha: 0.35),
            Colors.transparent,
          ],
        ),
      ),
      child: Row(
        children: [
          // Exit button
          IconButton(
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.5),
              foregroundColor: Colors.white,
              minimumSize: const Size(40, 40),
            ),
            icon: const Icon(LucideIcons.x, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
          const SizedBox(width: 6),
          // Mode pill & count (Flex-friendly for narrow screens)
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              runSpacing: 2,
              children: [
                Container(
                  padding:
                      const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color:
                        isInward ? Colors.blue.shade700 : AppTheme.primaryGreen,
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    isInward ? '↙ INWARD' : '↗ OUTWARD',
                    style: const TextStyle(
                      color: Colors.white,
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                ),
                Text(
                  '${state.stagingItems.length} scanned',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.9),
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
          const SizedBox(width: 6),
          // Torch button
          ValueListenableBuilder<MobileScannerState>(
            valueListenable: _camera,
            builder: (_, camera, __) {
              final torchOn = camera.torchState == TorchState.on;
              return IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: torchOn
                      ? Colors.amber
                      : Colors.black.withValues(alpha: 0.5),
                  foregroundColor: torchOn ? Colors.black : Colors.white,
                  minimumSize: const Size(38, 38),
                ),
                icon: const Icon(LucideIcons.flashlight, size: 17),
                onPressed: camera.torchState == TorchState.unavailable
                    ? null
                    : () => _queue(_camera.toggleTorch),
              );
            },
          ),
          const SizedBox(width: 4),
          // Flip camera
          IconButton(
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.5),
              foregroundColor: Colors.white,
              minimumSize: const Size(38, 38),
            ),
            icon: const Icon(LucideIcons.refreshCw, size: 17),
            onPressed: () => _queue(_camera.switchCamera),
          ),
        ],
      ),
    );
  }

  // ─── Bottom Frosted Panel ─────────────────────────────────────────────────
  Widget _buildBottomPanel(BuildContext context, ContinuousScannerState state,
      Map<String, dynamic>? latestItem) {
    return Container(
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A).withValues(alpha: 0.92),
        borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
        border: Border(
          top: BorderSide(
            color: Colors.white.withValues(alpha: 0.15),
            width: 1.2,
          ),
        ),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.4),
            blurRadius: 20,
            offset: const Offset(0, -6),
          ),
        ],
      ),
      padding: EdgeInsets.fromLTRB(
        16,
        14,
        16,
        MediaQuery.of(context).padding.bottom + 10,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Latest Item Card or Guidance
          if (latestItem != null) ...[
            _buildLatestScannedCard(context, state, latestItem),
          ] else ...[
            _buildEmptyGuidance(state),
          ],

          // Alert banner if present (Duplicate, not in stock, etc.)
          if (state.lastAlert != null) ...[
            const SizedBox(height: 10),
            _buildAlertStrip(state.lastAlert!),
          ],

          const SizedBox(height: 12),

          // Action Strip (Manual Entry, Done)
          Row(
            children: [
              // Manual keyboard input
              Expanded(
                flex: 2,
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.3),
                    ),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: _openManualEntry,
                  icon: const Icon(LucideIcons.keyboard, size: 18),
                  label: const Text(
                    'Manual',
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              // Done review (Primary action)
              Expanded(
                flex: 3,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 13),
                    minimumSize: const Size(0, 48),
                  ),
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(LucideIcons.check, size: 18),
                  label: Text(
                    'Done (${state.stagingItems.length})',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildLatestScannedCard(BuildContext context,
      ContinuousScannerState state, Map<String, dynamic> item) {
    final serial = item['serialNormalized'] as String? ?? '';
    final brand = item['brand'] as String? ?? '';
    final watt = item['wattageOrCapacity'] as String? ?? '';
    final dcr = item['dcrType'] as String? ?? '';
    final isProvisional = item['status'] == 'PROVISIONAL';
    final isVerifying = item['status'] == 'VERIFYING';

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: Colors.white.withValues(alpha: 0.12),
        ),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Status indicator avatar
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: isVerifying
                  ? Colors.blue.withValues(alpha: 0.2)
                  : isProvisional
                      ? Colors.amber.withValues(alpha: 0.2)
                      : AppTheme.primaryGreen.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: isVerifying
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.lightBlueAccent,
                    ),
                  )
                : Icon(
                    isProvisional ? LucideIcons.alertTriangle : LucideIcons.check,
                    color: isProvisional ? Colors.amber : AppTheme.accentLime,
                    size: 16,
                  ),
          ),
          const SizedBox(width: 10),
          // Serial text + Subtitle
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  serial,
                  style: const TextStyle(
                    color: Colors.white,
                    fontFamily: 'monospace',
                    fontSize: 13,
                    fontWeight: FontWeight.w800,
                  ),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
                const SizedBox(height: 3),
                Text(
                  isVerifying
                      ? 'Verifying with inventory...'
                      : isProvisional
                          ? 'Provisional (offline scan)'
                          : '$brand · $watt ($dcr)',
                  style: TextStyle(
                    color: Colors.white.withValues(alpha: 0.7),
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          // Edit Button (Min 44px target)
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(LucideIcons.pencil, size: 17),
            color: Colors.white70,
            tooltip: 'Edit serial',
            onPressed: () => _editSerial(item),
          ),
          // Delete Button (Min 44px target)
          IconButton(
            constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
            padding: EdgeInsets.zero,
            icon: const Icon(LucideIcons.trash2, size: 17),
            color: AppTheme.warningRed,
            tooltip: 'Delete scan',
            onPressed: () => _confirmDelete(item),
          ),
        ],
      ),
    );
  }

  Widget _buildEmptyGuidance(ContinuousScannerState state) {
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Icon(LucideIcons.scanLine,
              color: Colors.white.withValues(alpha: 0.6), size: 18),
          const SizedBox(width: 8),
          Flexible(
            child: Text(
              'Point camera at barcode inside the guide',
              textAlign: TextAlign.center,
              style: TextStyle(
                color: Colors.white.withValues(alpha: 0.75),
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildAlertStrip(ScanAlert alert) {
    Color bg = const Color(0xFF14532D);
    Color fg = Colors.white;
    IconData icon = LucideIcons.checkCircle;

    if (alert.type == AlertType.warning) {
      bg = Colors.amber.shade900;
      icon = LucideIcons.alertTriangle;
    } else if (alert.type == AlertType.error) {
      bg = const Color(0xFF991B1B);
      icon = LucideIcons.alertCircle;
    }

    String cleanText = alert.message;
    if (cleanText.startsWith('✓ ') ||
        cleanText.startsWith('⚠️ ') ||
        cleanText.startsWith('🎉 ')) {
      cleanText = cleanText.substring(2).trim();
    }

    final parenIdx = cleanText.indexOf('(');
    String mainText = cleanText;
    String? subText;
    if (parenIdx > 0 && cleanText.endsWith(')')) {
      mainText = cleanText.substring(0, parenIdx).trim();
      subText = cleanText.substring(parenIdx + 1, cleanText.length - 1).trim();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(top: 1),
            child: Icon(icon, color: fg, size: 15),
          ),
          const SizedBox(width: 7),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  mainText,
                  style: TextStyle(
                    color: fg,
                    fontSize: 11,
                    fontWeight: FontWeight.w700,
                    height: 1.25,
                  ),
                ),
                if (subText != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    subText,
                    style: TextStyle(
                      color: fg.withValues(alpha: 0.8),
                      fontSize: 10,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCameraError(MobileScannerException error) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 24),
        padding: const EdgeInsets.all(20),
        decoration: BoxDecoration(
          color: Colors.black.withValues(alpha: 0.85),
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: Colors.white24),
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(LucideIcons.cameraOff, color: Colors.amber, size: 36),
            const SizedBox(height: 12),
            Text(
              error.errorCode == MobileScannerErrorCode.permissionDenied
                  ? 'Camera permission required'
                  : 'Camera paused (${error.errorCode.name})',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 14,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.primaryGreen,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
              ),
              onPressed: _syncCamera,
              icon: const Icon(LucideIcons.refreshCw, size: 16),
              label: const Text('Restart Camera'),
            ),
          ],
        ),
      ),
    );
  }
}

// ─────────────────────────────────────────────────────────────────────────────
// Scan Guide Custom Painter with Dim Mask + Corner Brackets
// ─────────────────────────────────────────────────────────────────────────────
class _ScanGuidePainterWidget extends StatelessWidget {
  final Rect guideRect;
  final Color? flashColor;
  final bool isActive;

  const _ScanGuidePainterWidget({
    required this.guideRect,
    required this.flashColor,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _GuideOverlayPainter(
        guideRect: guideRect,
        flashColor: flashColor,
        isActive: isActive,
      ),
    );
  }
}

class _GuideOverlayPainter extends CustomPainter {
  final Rect guideRect;
  final Color? flashColor;
  final bool isActive;

  _GuideOverlayPainter({
    required this.guideRect,
    required this.flashColor,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Semi-transparent dark mask outside guide rect
    final screenPath = Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final holePath = Path()
      ..addRRect(RRect.fromRectAndRadius(guideRect, const Radius.circular(16)));
    final maskPath = Path.combine(PathOperation.difference, screenPath, holePath);

    final dimPaint = Paint()..color = Colors.black.withValues(alpha: 0.52);
    canvas.drawPath(maskPath, dimPaint);

    // 2. Corner Brackets (L-shaped)
    final cornerColor = flashColor ??
        (isActive
            ? AppTheme.primaryGreen
            : Colors.white.withValues(alpha: 0.45));

    final cornerPaint = Paint()
      ..color = cornerColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final left = guideRect.left;
    final top = guideRect.top;
    final right = guideRect.right;
    final bottom = guideRect.bottom;
    const arm = 26.0;

    // Top-left
    canvas.drawLine(Offset(left, top + arm), Offset(left, top), cornerPaint);
    canvas.drawLine(Offset(left, top), Offset(left + arm, top), cornerPaint);

    // Top-right
    canvas.drawLine(Offset(right - arm, top), Offset(right, top), cornerPaint);
    canvas.drawLine(Offset(right, top), Offset(right, top + arm), cornerPaint);

    // Bottom-left
    canvas.drawLine(
        Offset(left, bottom - arm), Offset(left, bottom), cornerPaint);
    canvas.drawLine(
        Offset(left, bottom), Offset(left + arm, bottom), cornerPaint);

    // Bottom-right
    canvas.drawLine(
        Offset(right - arm, bottom), Offset(right, bottom), cornerPaint);
    canvas.drawLine(
        Offset(right, bottom), Offset(right, bottom - arm), cornerPaint);

    // 3. Flash glow inside guide on scan
    if (flashColor != null) {
      final glowPaint = Paint()
        ..color = flashColor!.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(guideRect, const Radius.circular(16)),
        glowPaint,
      );
    }
  }

  @override
  bool shouldRepaint(_GuideOverlayPainter old) =>
      old.guideRect != guideRect ||
      old.flashColor != flashColor ||
      old.isActive != isActive;
}
