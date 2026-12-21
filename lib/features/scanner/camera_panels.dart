import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

enum ScannerSymbologyMode { linear1D, qrCode }

enum GuideOrientation { vertical, horizontal }

Widget _buildGlassCircle({
  required BuildContext context,
  required Widget child,
  Color? fillColor,
  BorderSide? borderSide,
}) {
  final highContrast = MediaQuery.highContrastOf(context);
  final bg = fillColor ??
      (highContrast
          ? const Color(0xFF1C1C1E)
          : Colors.black.withValues(alpha: 0.42));
  final border = borderSide ??
      BorderSide(
        color: Colors.white.withValues(alpha: highContrast ? 0.35 : 0.16),
      );
  return ClipOval(
    child: BackdropFilter(
      enabled: !highContrast,
      filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
      child: Container(
        decoration: BoxDecoration(
          color: bg,
          shape: BoxShape.circle,
          border: Border.fromBorderSide(border),
        ),
        child: child,
      ),
    ),
  );
}

Widget _buildGlassCapsule({
  required BuildContext context,
  required Widget child,
  EdgeInsetsGeometry? padding,
  Color? fillColor,
  double radius = 24,
}) {
  final highContrast = MediaQuery.highContrastOf(context);
  final borderRadius = BorderRadius.circular(radius);
  return ClipRRect(
    borderRadius: borderRadius,
    child: BackdropFilter(
      enabled: !highContrast,
      filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
      child: Container(
        padding: padding,
        decoration: BoxDecoration(
          color: fillColor ??
              (highContrast
                  ? const Color(0xFF1C1C1E)
                  : Colors.black.withValues(alpha: 0.42)),
          borderRadius: borderRadius,
          border: Border.all(
            color: Colors.white.withValues(alpha: highContrast ? 0.35 : 0.16),
          ),
        ),
        child: child,
      ),
    ),
  );
}

Widget buildCameraTopBar({
  required BuildContext context,
  required ContinuousScannerState state,
  required bool isInward,
  required ValueListenable<TorchState> torchState,
  required VoidCallback onToggleTorch,
  required VoidCallback onSwitchCamera,
}) {
  final modeAccent =
      isInward ? AppColors.dark.inwardText : AppColors.dark.accentText;

  return Container(
    padding: EdgeInsets.only(
      top: MediaQuery.paddingOf(context).top + 8,
      left: 14,
      right: 14,
      bottom: 16,
    ),
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        colors: [
          Colors.black.withValues(alpha: 0.65),
          Colors.black.withValues(alpha: 0.25),
          Colors.transparent,
        ],
      ),
    ),
    child: Row(
      children: [
        // Close camera button (44x44 frosted circle)
        _buildGlassCircle(
          context: context,
          child: IconButton(
            tooltip: 'Close camera',
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(44, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(LucideIcons.x, size: 20),
            onPressed: () => Navigator.pop(context),
          ),
        ),
        const SizedBox(width: 8),

        // Unified floating status pill (mode dot + label + count)
        Expanded(
          child: Center(
            child: _buildGlassCapsule(
              context: context,
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 8,
                      height: 8,
                      decoration: BoxDecoration(
                        color: modeAccent,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 7),
                    Icon(
                      isInward
                          ? LucideIcons.arrowDownLeft
                          : LucideIcons.arrowUpRight,
                      size: 13,
                      color: modeAccent,
                    ),
                    const SizedBox(width: 3),
                    Text(
                      isInward ? 'Inward' : 'Outward',
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 8),
                      child: Container(
                        width: 1,
                        height: 12,
                        color: Colors.white.withValues(alpha: 0.22),
                      ),
                    ),
                    Text(
                      '${state.stagingItems.length} scanned',
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.90),
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        fontFeatures: const [FontFeature.tabularFigures()],
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),

        const SizedBox(width: 8),

        // Torch toggle
        ValueListenableBuilder<TorchState>(
          valueListenable: torchState,
          builder: (_, torch, __) {
            final torchOn = torch == TorchState.on;
            return _buildGlassCircle(
              context: context,
              fillColor: torchOn ? const Color(0xFFFBBF24) : null,
              borderSide: torchOn
                  ? const BorderSide(color: Color(0xFFFDE68A))
                  : null,
              child: IconButton(
                tooltip: torchOn ? 'Turn off flashlight' : 'Turn on flashlight',
                style: IconButton.styleFrom(
                  foregroundColor:
                      torchOn ? const Color(0xFF0F172A) : Colors.white,
                  disabledForegroundColor: Colors.white38,
                  minimumSize: const Size(44, 44),
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                ),
                icon: const Icon(LucideIcons.flashlight, size: 18),
                onPressed:
                    torch == TorchState.unavailable ? null : onToggleTorch,
              ),
            );
          },
        ),
        const SizedBox(width: 8),

        // Flip camera
        _buildGlassCircle(
          context: context,
          child: IconButton(
            tooltip: 'Switch camera',
            style: IconButton.styleFrom(
              foregroundColor: Colors.white,
              minimumSize: const Size(44, 44),
              tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            ),
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            onPressed: onSwitchCamera,
          ),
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
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return GestureDetector(
      onTap: onTap,
      behavior: HitTestBehavior.opaque,
      child: AnimatedContainer(
        duration: reduceMotion
            ? Duration.zero
            : const Duration(milliseconds: 160),
        curve: Curves.easeOutCubic,
        constraints: const BoxConstraints(minHeight: 38),
        alignment: Alignment.center,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: selected ? Colors.white : Colors.transparent,
          borderRadius: BorderRadius.circular(20),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            label,
            maxLines: 1,
            style: TextStyle(
              color: selected
                  ? const Color(0xFF0F172A)
                  : Colors.white.withValues(alpha: 0.85),
              fontSize: 13,
              fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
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
  required GuideOrientation guideOrientation,
  required double zoomScale,
  required ValueListenable<bool> ambiguousTarget,
  required ValueChanged<ScannerSymbologyMode> onSymbologyChanged,
  required VoidCallback onToggleGuideOrientation,
  required VoidCallback onCycleZoom,
  required VoidCallback onOpenManualEntry,
  required void Function(Map<String, dynamic> item) onEditSerial,
  required void Function(Map<String, dynamic> item) onConfirmDelete,
}) {
  final bottomPadding = AppTheme.bottomBarClearance(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final isLinear1D = symbologyMode == ScannerSymbologyMode.linear1D;
  final zoomActive = zoomScale > 0.02;

  return Container(
    decoration: BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topCenter,
        end: Alignment.bottomCenter,
        stops: const [0.0, 0.38, 1.0],
        colors: [
          Colors.transparent,
          Colors.black.withValues(alpha: 0.62),
          Colors.black.withValues(alpha: 0.88),
        ],
      ),
    ),
    padding: EdgeInsets.fromLTRB(
      16,
      28,
      16,
      bottomPadding,
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // 1. Thumb-zone floating mode & viewfinder controls
        Row(
          children: [
            Expanded(
              child: _buildGlassCapsule(
                context: context,
                padding: const EdgeInsets.all(3),
                child: Row(
                  children: [
                    Expanded(
                      child: _SymbologyChip(
                        label: '1D Barcode',
                        selected: isLinear1D,
                        onTap: () =>
                            onSymbologyChanged(ScannerSymbologyMode.linear1D),
                      ),
                    ),
                    Expanded(
                      child: _SymbologyChip(
                        label: 'QR Code',
                        selected: !isLinear1D,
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
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 140),
              opacity: isLinear1D ? 1.0 : 0.38,
              child: _buildGlassCircle(
                context: context,
                child: IconButton(
                  style: IconButton.styleFrom(
                    foregroundColor: Colors.white,
                    disabledForegroundColor: Colors.white54,
                    minimumSize: const Size(44, 44),
                    padding: EdgeInsets.zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  tooltip: isLinear1D
                      ? (guideOrientation == GuideOrientation.vertical
                          ? 'Rotate guide to horizontal'
                          : 'Rotate guide to vertical')
                      : 'Square guide for QR',
                  icon: Icon(
                    guideOrientation == GuideOrientation.vertical
                        ? LucideIcons.rotateCw
                        : LucideIcons.rotateCcw,
                    size: 17,
                  ),
                  onPressed: isLinear1D ? onToggleGuideOrientation : null,
                ),
              ),
            ),
            const SizedBox(width: 8),
            _buildGlassCapsule(
              context: context,
              fillColor: zoomActive ? Colors.white : null,
              radius: 22,
              child: SizedBox(
                width: 52,
                height: 44,
                child: TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor:
                        zoomActive ? const Color(0xFF0F172A) : Colors.white,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(44, 44),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onCycleZoom,
                  child: Text(
                    zoomScale >= 0.45
                        ? '2x'
                        : zoomScale >= 0.20
                            ? '1.5x'
                            : '1x',
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
                    ),
                  ),
                ),
              ),
            ),
          ],
        ),

        const SizedBox(height: 12),

        // 2. Latest scanned glass card OR bare guidance line (no box-in-box)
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

        ValueListenableBuilder<bool>(
          valueListenable: ambiguousTarget,
          builder: (_, ambiguous, __) {
            if (ambiguous) {
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _buildAlertStrip(
                  const ScanAlert(
                    type: AlertType.warning,
                    message: 'Center one barcode inside the guide',
                  ),
                ),
              );
            }
            if (state.lastAlert != null) {
              return Padding(
                padding: const EdgeInsets.only(top: 10),
                child: _buildAlertStrip(state.lastAlert!),
              );
            }
            return const SizedBox.shrink();
          },
        ),

        const SizedBox(height: 12),

        // 3. Bottom action row: Frosted Manual + crisp Done capsule
        Row(
          children: [
            Expanded(
              flex: 2,
              child: _buildGlassCapsule(
                context: context,
                radius: 16,
                child: TextButton.icon(
                  style: TextButton.styleFrom(
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 12,
                    ),
                    minimumSize: const Size(0, 48),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: onOpenManualEntry,
                  icon: const Icon(LucideIcons.keyboard, size: 18),
                  label: const FittedBox(
                    fit: BoxFit.scaleDown,
                    child: Text(
                      'Manual',
                      maxLines: 1,
                      softWrap: false,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              flex: 3,
              child: FilledButton.icon(
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.dark.accentFill,
                  foregroundColor: Colors.white,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 12,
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
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                      fontFeatures: [FontFeature.tabularFigures()],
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
  final formatWarning = item['formatWarning'] as String?;
  final hasFormatWarning =
      !isVerifying && !isProvisional && formatWarning != null;

  final details = <String>[];
  if (brand.isNotEmpty) details.add(brand);
  if (watt.isNotEmpty) details.add(watt);
  if (isPanel && dcr.isNotEmpty) details.add(dcr);
  final subtitleText = isVerifying
      ? 'Verifying with inventory...'
      : isProvisional
          ? 'Provisional (offline scan)'
          : details.isEmpty
              ? (isPanel ? 'Panel' : 'Inverter')
              : details.join(' · ');

  final statusColor = isVerifying
      ? AppColors.dark.inwardText
      : (isProvisional || hasFormatWarning)
          ? AppColors.dark.warning
          : AppColors.dark.accentText;

  return _buildGlassCapsule(
    context: context,
    radius: 16,
    fillColor: MediaQuery.highContrastOf(context)
        ? const Color(0xFF1C1C1E)
        : const Color(0xFF1C1C1E).withValues(alpha: 0.78),
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Container(
          width: 30,
          height: 30,
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: statusColor.withValues(alpha: 0.18),
            shape: BoxShape.circle,
          ),
          child: isVerifying
              ? SizedBox(
                  width: 15,
                  height: 15,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: statusColor,
                  ),
                )
              : Icon(
                  (isProvisional || hasFormatWarning)
                      ? LucideIcons.alertTriangle
                      : LucideIcons.check,
                  color: statusColor,
                  size: 16,
                ),
        ),
        const SizedBox(width: 10),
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
                  fontWeight: FontWeight.w700,
                  fontFeatures: [FontFeature.tabularFigures()],
                ),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
              const SizedBox(height: 2),
              Text(
                subtitleText,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 12,
                  fontWeight: FontWeight.w500,
                ),
              ),
              if (hasFormatWarning) ...[
                const SizedBox(height: 3),
                Text(
                  formatWarning,
                  style: TextStyle(
                    color: AppColors.dark.warning,
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ],
          ),
        ),
        IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.zero,
          icon: const Icon(LucideIcons.pencil, size: 17),
          color: Colors.white70,
          tooltip: 'Edit serial',
          onPressed: () => onEditSerial(item),
        ),
        IconButton(
          constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
          padding: EdgeInsets.zero,
          icon: const Icon(LucideIcons.trash2, size: 17),
          color: AppColors.dark.danger,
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
  return Padding(
    padding: const EdgeInsets.symmetric(vertical: 4, horizontal: 8),
    child: Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(
          LucideIcons.scanLine,
          color: Colors.white.withValues(alpha: 0.72),
          size: 16,
        ),
        const SizedBox(width: 7),
        Flexible(
          child: Text(
            prompt,
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Colors.white.withValues(alpha: 0.82),
              fontSize: 12,
              fontWeight: FontWeight.w500,
            ),
          ),
        ),
      ],
    ),
  );
}

Widget _buildAlertStrip(ScanAlert alert) {
  Color bg = const Color(0xFF14532D);
  const Color fg = Colors.white;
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
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg.withValues(alpha: 0.88),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        children: [
          Icon(icon, color: fg, size: 15),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              cleanText,
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(
                color: fg,
                fontSize: 12,
                fontWeight: FontWeight.w600,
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
        color: const Color(0xFF1C1C1E).withValues(alpha: 0.92),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: Colors.white24),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(LucideIcons.cameraOff, color: AppColors.dark.warning, size: 36),
          const SizedBox(height: 12),
          Text(
            error.errorCode == MobileScannerErrorCode.permissionDenied
                ? 'Camera permission required'
                : 'Could not open the camera',
            style: const TextStyle(
              color: Colors.white,
              fontSize: 15,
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
          const SizedBox(height: 16),
          FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.dark.accentFill,
              foregroundColor: Colors.white,
              minimumSize: const Size(0, 48),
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
