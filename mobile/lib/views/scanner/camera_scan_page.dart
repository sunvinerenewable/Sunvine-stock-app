import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../../../config/theme.dart';
import '../../../blocs/scanner/continuous_scanner_cubit.dart';
import '../../../blocs/scanner/continuous_scanner_state.dart';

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
    detectionTimeoutMs: 250,
  );

  static Future<void> _cameraWork = Future.value();
  bool _userPaused = false;
  bool _idlePaused = false;
  bool _dialogOpen = false;
  final Map<String, int> _recentDetections = {};

  bool get _isPaused => _userPaused || _idlePaused;

  bool get _shouldScan =>
      !_userPaused &&
      !_idlePaused &&
      !_dialogOpen &&
      mounted &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed &&
      ModalRoute.of(context)?.isCurrent == true;

  Color? _flashBorderColor;
  Timer? _flashTimer;
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _syncCamera();
    });
  }

  void _queue(Future<void> Function() work) {
    _cameraWork = _cameraWork.then((_) => work()).catchError((Object err) {
      debugPrint('Scanner camera work error: $err');
    });
  }

  void _syncCamera() => _queue(() async {
        if (!mounted) return;
        if (_shouldScan) {
          if (!_camera.value.isRunning) {
            await _camera.start();
          }
          _resetIdleTimer();
        } else {
          if (_camera.value.isRunning) {
            await _camera.stop();
          }
        }
      });

  void _togglePause() {
    _idleTimer?.cancel();
    setState(() {
      _userPaused = !_userPaused;
      _idlePaused = false;
    });
    _syncCamera();
  }

  void _resumeFromPause() {
    _idleTimer?.cancel();
    setState(() {
      _userPaused = false;
      _idlePaused = false;
    });
    _syncCamera();
  }

  // Auto-pause after 60 seconds of no scan activity to conserve battery
  void _resetIdleTimer() {
    _idleTimer?.cancel();
    if (_isPaused) return;
    _idleTimer = Timer(const Duration(seconds: 60), () {
      if (mounted && !_userPaused) {
        setState(() => _idlePaused = true);
        _syncCamera();
      }
    });
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Clean lifecycle recovery: stops on background, restarts on foreground if not user paused
    _syncCamera();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _idleTimer?.cancel();
    _flashTimer?.cancel();
    _queue(() => _camera.dispose());
    super.dispose();
  }

  void _triggerFlash(Color color) {
    _flashTimer?.cancel();
    setState(() => _flashBorderColor = color);
    _flashTimer = Timer(const Duration(milliseconds: 350), () {
      if (mounted) setState(() => _flashBorderColor = null);
    });
  }

  void _onDetect(BarcodeCapture capture) {
    if (!_shouldScan) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    _recentDetections.removeWhere((_, time) => now - time >= 1200);

    for (final barcode in capture.barcodes) {
      final raw = barcode.rawValue;
      if (raw == null || raw.trim().isEmpty) continue;
      final clean = raw.trim();

      // Non-blocking local debounce per distinct barcode content
      final last = _recentDetections[clean] ?? 0;
      if (now - last < 1200) continue;
      _recentDetections[clean] = now;

      _resetIdleTimer();
      // Decoupled intake: send directly to cubit without freezing the viewfinder for other distinct labels
      context.read<ContinuousScannerCubit>().processBarcode(clean);
      break;
    }
  }

  Future<void> _editSerial(Map<String, dynamic> item) async {
    final serial = item['rawSerial'] as String? ?? '';
    final id = item['id'] as String? ?? serial;
    _dialogOpen = true;
    _syncCamera();

    try {
      final editCtrl = TextEditingController(text: serial);
      final newSerial = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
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
      _syncCamera();
    }
  }

  Future<void> _confirmDelete(Map<String, dynamic> item) async {
    final serial = item['serialNormalized'] as String? ?? '';
    final id = item['id'] as String? ?? serial;
    _dialogOpen = true;
    _syncCamera();

    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          shape:
              RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
          title: const Text('Delete scan?',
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
      _syncCamera();
    }
  }

  Future<void> _openManualEntry() async {
    _dialogOpen = true;
    _syncCamera();

    try {
      final ctrl = TextEditingController();
      final result = await showDialog<String>(
        context: context,
        builder: (ctx) => AlertDialog(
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
      _syncCamera();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<ContinuousScannerCubit, ContinuousScannerState>(
      listenWhen: (prev, next) => prev.lastAlert != next.lastAlert,
      listener: (_, state) {
        if (state.lastAlert != null) {
          final isSuccess = state.lastAlert!.type == AlertType.success;
          _triggerFlash(isSuccess ? AppTheme.primaryGreen : AppTheme.warningRed);
        }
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
                          isActive: !_isPaused,
                        ),
                      ),
                    ],
                  );
                },
              ),

              // 2. Top Navigation Bar Overlay
              Positioned(
                top: 0,
                left: 0,
                right: 0,
                child: _buildTopBar(context, state, isInward),
              ),

              // 3. Paused Overlay / Resume Banner
              if (_isPaused)
                Positioned(
                  top: MediaQuery.of(context).size.height * 0.36,
                  left: 24,
                  right: 24,
                  child: Center(
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 18, vertical: 12),
                      decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.82),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(
                            color: AppTheme.accentLime.withValues(alpha: 0.6)),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(
                            _idlePaused
                                ? LucideIcons.clock
                                : LucideIcons.pauseCircle,
                            color: Colors.amber,
                            size: 20,
                          ),
                          const SizedBox(width: 8),
                          Text(
                            _idlePaused
                                ? 'Paused (Idle timeout)'
                                : 'Scanner Paused',
                            style: const TextStyle(
                              color: Colors.white,
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 14),
                          ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 14, vertical: 6),
                              visualDensity: VisualDensity.compact,
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(14),
                              ),
                            ),
                            onPressed: _resumeFromPause,
                            child: const Text('Resume',
                                style: TextStyle(
                                    fontSize: 12, fontWeight: FontWeight.bold)),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),

              // 4. Frosted Bottom Panel with Latest Serial & Controls
              Positioned(
                bottom: 0,
                left: 0,
                right: 0,
                child: _buildBottomPanel(context, state, latestItem),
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
          const SizedBox(width: 8),
          // Mode pill
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: isInward ? Colors.blue.shade700 : AppTheme.primaryGreen,
              borderRadius: BorderRadius.circular(20),
            ),
            child: Text(
              isInward ? '↙ INWARD' : '↗ OUTWARD',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 11,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.5,
              ),
            ),
          ),
          const SizedBox(width: 8),
          // Batch Count
          Text(
            '${state.stagingItems.length} scanned',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.9),
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
          const Spacer(),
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
                  minimumSize: const Size(40, 40),
                ),
                icon: const Icon(LucideIcons.flashlight, size: 18),
                onPressed: camera.torchState == TorchState.unavailable
                    ? null
                    : () => _queue(_camera.toggleTorch),
              );
            },
          ),
          const SizedBox(width: 6),
          // Flip camera
          IconButton(
            style: IconButton.styleFrom(
              backgroundColor: Colors.black.withValues(alpha: 0.5),
              foregroundColor: Colors.white,
              minimumSize: const Size(40, 40),
            ),
            icon: const Icon(LucideIcons.refreshCw, size: 18),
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

          // Action Strip (Torch status, Pause/Resume, Manual Entry, Done)
          Row(
            children: [
              // Pause / Resume toggle
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(
                      color: !_isPaused
                          ? Colors.white.withValues(alpha: 0.25)
                          : AppTheme.accentLime,
                    ),
                    foregroundColor:
                        !_isPaused ? Colors.white70 : AppTheme.accentLime,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: _togglePause,
                  icon: Icon(
                    !_isPaused ? LucideIcons.pause : LucideIcons.play,
                    size: 16,
                  ),
                  label: Text(
                    !_isPaused ? 'Pause' : 'Resume',
                    style: const TextStyle(
                        fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Manual keyboard input
              Expanded(
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(
                    side: BorderSide(color: Colors.white.withValues(alpha: 0.25)),
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    padding: const EdgeInsets.symmetric(vertical: 10),
                  ),
                  onPressed: _openManualEntry,
                  icon: const Icon(LucideIcons.keyboard, size: 16),
                  label: const Text(
                    'Manual',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              // Done review
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                  padding:
                      const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                ),
                onPressed: () => Navigator.pop(context),
                child: Text(
                  'Done (${state.stagingItems.length})',
                  style: const TextStyle(
                      fontSize: 12, fontWeight: FontWeight.w800),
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
          // Success check avatar
          Container(
            padding: const EdgeInsets.all(6),
            decoration: BoxDecoration(
              color: isProvisional
                  ? Colors.amber.withValues(alpha: 0.2)
                  : AppTheme.primaryGreen.withValues(alpha: 0.2),
              shape: BoxShape.circle,
            ),
            child: Icon(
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
                  isProvisional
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
          Text(
            'Point camera at barcode inside the guide',
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.75),
              fontSize: 12,
              fontWeight: FontWeight.w600,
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
