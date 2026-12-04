import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

enum ScannerSymbologyMode { linear1D, qrCode }

enum GuideOrientation { vertical, horizontal }

Widget buildCameraTopBar({
  required BuildContext context,
  required ContinuousScannerState state,
  required bool isInward,
  required MobileScannerController camera,
  required void Function(Future<void> Function() work) onQueue,
  required ScannerSymbologyMode symbologyMode,
  required GuideOrientation guideOrientation,
  required double zoomScale,
  required ValueChanged<ScannerSymbologyMode> onSymbologyChanged,
  required VoidCallback onToggleGuideOrientation,
  required VoidCallback onCycleZoom,
}) {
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
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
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
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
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
          valueListenable: camera,
          builder: (_, camState, __) {
            final torchOn = camState.torchState == TorchState.on;
            return IconButton(
              style: IconButton.styleFrom(
                backgroundColor: torchOn
                    ? Colors.amber
                    : Colors.black.withValues(alpha: 0.5),
                foregroundColor: torchOn ? Colors.black : Colors.white,
                minimumSize: const Size(38, 38),
              ),
              icon: const Icon(LucideIcons.flashlight, size: 17),
              onPressed: camState.torchState == TorchState.unavailable
                  ? null
                  : () => onQueue(camera.toggleTorch),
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
          onPressed: () => onQueue(camera.switchCamera),
        ),
      ],
    ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Container(
                padding: const EdgeInsets.all(3),
                decoration: BoxDecoration(
                  color: Colors.black.withValues(alpha: 0.55),
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _SymbologyChip(
                        label: '1D Barcode',
                        selected:
                            symbologyMode == ScannerSymbologyMode.linear1D,
                        onTap: () =>
                            onSymbologyChanged(ScannerSymbologyMode.linear1D),
                      ),
                    ),
                    Expanded(
                      child: _SymbologyChip(
                        label: 'QR Code',
                        selected: symbologyMode == ScannerSymbologyMode.qrCode,
                        onTap: () =>
                            onSymbologyChanged(ScannerSymbologyMode.qrCode),
                      ),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 8),
            AnimatedOpacity(
              duration: const Duration(milliseconds: 140),
              opacity: symbologyMode == ScannerSymbologyMode.linear1D ? 1.0 : 0.35,
              child: IconButton(
                style: IconButton.styleFrom(
                  backgroundColor: Colors.black.withValues(alpha: 0.55),
                  foregroundColor: Colors.white,
                  disabledBackgroundColor: Colors.black.withValues(alpha: 0.35),
                  disabledForegroundColor: Colors.white54,
                  minimumSize: const Size(36, 36),
                  padding: EdgeInsets.zero,
                  side: BorderSide(
                    color: Colors.white.withValues(alpha: 0.18),
                  ),
                ),
                tooltip: symbologyMode == ScannerSymbologyMode.linear1D
                    ? (guideOrientation == GuideOrientation.vertical
                        ? 'Rotate guide to horizontal'
                        : 'Rotate guide to vertical')
                    : 'Square guide for QR',
                icon: Icon(
                  guideOrientation == GuideOrientation.vertical
                      ? LucideIcons.rotateCw
                      : LucideIcons.rotateCcw,
                  size: 16,
                ),
                onPressed: symbologyMode == ScannerSymbologyMode.linear1D
                    ? onToggleGuideOrientation
                    : null,
              ),
            ),
            const SizedBox(width: 6),
            SizedBox(
              width: 56,
              height: 36,
              child: TextButton(
                style: TextButton.styleFrom(
                  backgroundColor: zoomScale > 0.02
                      ? AppTheme.primaryGreen.withValues(alpha: 0.85)
                      : Colors.black.withValues(alpha: 0.55),
                  foregroundColor: Colors.white,
                  padding: EdgeInsets.zero,
                  minimumSize: Size.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(18),
                    side: BorderSide(
                      color: Colors.white.withValues(alpha: 0.18),
                    ),
                  ),
                ),
                onPressed: onCycleZoom,
                child: Text(
                  zoomScale >= 0.45
                      ? '2x'
                      : zoomScale >= 0.20
                          ? '1.5x'
                          : '1x',
                  style: const TextStyle(
                    fontSize: 12,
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

class _SymbologyChip extends StatelessWidget {
  const _SymbologyChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 140),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? AppTheme.primaryGreen : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color:
                  selected ? Colors.white : Colors.white.withValues(alpha: 0.78),
              fontSize: 12,
              fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
            ),
          ),
        ),
      ),
    );
  }
}

Widget buildCameraBottomPanel({
  required BuildContext context,
  required ContinuousScannerState state,
  required Map<String, dynamic>? latestItem,
  required ScannerSymbologyMode symbologyMode,
  required VoidCallback onOpenManualEntry,
  required void Function(Map<String, dynamic> item) onEditSerial,
  required void Function(Map<String, dynamic> item) onConfirmDelete,
}) {
  final bottomPadding = AppTheme.bottomBarClearance(context);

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
      bottomPadding,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Latest Item Card or Guidance
        if (latestItem != null) ...[
          buildLatestScannedCard(
            context: context,
            state: state,
            item: latestItem,
            onEditSerial: onEditSerial,
            onConfirmDelete: onConfirmDelete,
          ),
        ] else ...[
          buildEmptyGuidance(state, symbologyMode: symbologyMode),
        ],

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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: onOpenManualEntry,
                icon: const Icon(LucideIcons.keyboard, size: 18),
                label: const FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Manual',
                    maxLines: 1,
                    softWrap: false,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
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
                  padding: const EdgeInsets.symmetric(
                    horizontal: 12,
                    vertical: 13,
                  ),
                  minimumSize: const Size(0, 48),
                ),
                onPressed: () => Navigator.pop(context),
                icon: const Icon(LucideIcons.check, size: 18),
                label: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    'Done (${state.stagingItems.length})',
                    maxLines: 1,
                    softWrap: false,
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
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

Widget buildLatestScannedCard({
  required BuildContext context,
  required ContinuousScannerState state,
  required Map<String, dynamic> item,
  required void Function(Map<String, dynamic> item) onEditSerial,
  required void Function(Map<String, dynamic> item) onConfirmDelete,
}) {
  final serial = item['serialNormalized'] as String? ?? '';
  final brand = item['brand'] as String? ?? '';
  final watt = item['wattageOrCapacity'] as String? ?? '';
  final dcr = item['dcrType'] as String? ?? '';
  final isPanel = (item['itemType'] as String? ?? 'PANEL') == 'PANEL';
  final isProvisional = item['status'] == 'PROVISIONAL';
  final isVerifying = item['status'] == 'VERIFYING';

  final details = <String>[];
  if (brand.isNotEmpty) details.add(brand);
  if (watt.isNotEmpty) details.add(watt);
  if (isPanel && dcr.isNotEmpty) details.add('($dcr)');
  final subtitleText = isVerifying
      ? 'Verifying with inventory...'
      : isProvisional
          ? 'Provisional (offline scan)'
          : details.isEmpty
              ? (isPanel ? 'Panel' : 'Inverter')
              : details.join(' · ');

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
                subtitleText,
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
          onPressed: () => onEditSerial(item),
        ),
        // Delete Button (Min 44px target)
        IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.zero,
          icon: const Icon(LucideIcons.trash2, size: 17),
          color: AppTheme.warningRed,
          tooltip: 'Delete scan',
          onPressed: () => onConfirmDelete(item),
        ),
      ],
    ),
  );
}

Widget buildEmptyGuidance(
  ContinuousScannerState state, {
  ScannerSymbologyMode symbologyMode = ScannerSymbologyMode.linear1D,
}) {
  final prompt = symbologyMode == ScannerSymbologyMode.qrCode
      ? 'Point camera at QR code inside the guide'
      : 'Point camera at 1D barcode inside the guide';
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
            prompt,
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

  return Tooltip(
    message: cleanText,
    excludeFromSemantics: true,
    child: Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.85),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(icon, color: fg, size: 15),
          const SizedBox(width: 7),
          Expanded(
            child: Text(
              cleanText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                color: fg,
                fontSize: 11,
                fontWeight: FontWeight.w700,
                height: 1.25,
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

Widget buildCameraError({
  required MobileScannerException error,
  required VoidCallback onRestartCamera,
}) {
  final reason = AppLogger.errorCode(error);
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
                : 'Could not open the camera',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
            textAlign: TextAlign.center,
          ),
          if (reason != null &&
              error.errorCode != MobileScannerErrorCode.permissionDenied) ...[
            const SizedBox(height: 6),
            Text(
              reason,
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white70, fontSize: 12),
            ),
          ],
          const SizedBox(height: 14),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: onRestartCamera,
            icon: const Icon(LucideIcons.refreshCw, size: 16),
            label: const Text('Restart Camera'),
          ),
        ],
      ),
    ),
  );
}
