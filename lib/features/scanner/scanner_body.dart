import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/scanner/scanner_mode_controls.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/scanner/widgets/staging_tray_list.dart';
import 'package:sunvine_scanner/shared/widgets/ios_patterns.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

Widget buildAlertBanner(
  BuildContext context,
  ContinuousScannerCubit cubit,
  ScanAlert alert,
) {
  final colors = AppColors.of(context);
  Color bg = colors.accentTint;
  Color border = colors.accentBorder;
  Color textCol = colors.accentText;
  IconData icon = LucideIcons.checkCircle2;

  if (alert.type == AlertType.warning) {
    bg = colors.warningTint;
    border = colors.warningBorder;
    textCol = colors.warning;
    icon = LucideIcons.alertTriangle;
  } else if (alert.type == AlertType.error) {
    bg = colors.dangerTint;
    border = colors.dangerBorder;
    textCol = colors.danger;
    icon = LucideIcons.alertCircle;
  }

  final isTraySwitchBlock =
      alert.message.contains('in tray! Save batch or clear tray');

  // Clean duplicate leading icons
  String cleanText = alert.message;
  if (cleanText.startsWith('✓ ') ||
      cleanText.startsWith('⚠️ ') ||
      cleanText.startsWith('🎉 ')) {
    cleanText = cleanText.substring(2).trim();
  }

  // Split "(Sunvine Solar 550W)" into a neat secondary line so it doesn't wrap awkwardly
  final parenIdx = cleanText.indexOf('(');
  String mainText = cleanText;
  String? subText;
  if (parenIdx > 0 && cleanText.endsWith(')')) {
    mainText = cleanText.substring(0, parenIdx).trim();
    subText = cleanText.substring(parenIdx + 1, cleanText.length - 1).trim();
  }

  return Container(
    padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(AppRadius.control),
      border: Border.all(color: border),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Icon(icon, size: 17, color: textCol),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      mainText,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        color: textCol,
                        height: 1.25,
                      ),
                    ),
                    if (subText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subText,
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: textCol,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            IconButton(
              tooltip: 'Dismiss alert',
              constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
              onPressed: cubit.clearAlert,
              icon: Icon(LucideIcons.x, size: 16, color: textCol),
            ),
          ],
        ),
        if (isTraySwitchBlock) ...[
          const SizedBox(height: 6),
          Padding(
            padding: const EdgeInsets.only(right: 8, bottom: 2),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                    side: BorderSide(color: colors.dangerBorder),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                    backgroundColor: colors.bgCell,
                    foregroundColor: colors.danger,
                  ),
                  onPressed: cubit.clearStaging,
                  child: const Text(
                    'Clear Tray',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
                const SizedBox(width: 8),
                FilledButton(
                  style: FilledButton.styleFrom(
                    minimumSize: const Size(0, 40),
                    padding:
                        const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                    backgroundColor: colors.accentFill,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                  onPressed: () {
                    if (cubit.state.scanMode == ScanMode.inward) {
                      cubit.openInwardSummaryModal();
                    } else {
                      cubit.beginOutwardSave();
                    }
                  },
                  child: Text(
                    cubit.state.scanMode == ScanMode.inward
                        ? 'Save Batch'
                        : 'Confirm Outward',
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ],
    ),
  );
}

Widget buildScannerBody({
  required BuildContext context,
  required ContinuousScannerState state,
  required ContinuousScannerCubit cubit,
  required TextEditingController manualInputCtrl,
  required FocusNode manualFocusNode,
  required VoidCallback onRefocusManualInput,
  required Widget cameraLauncher,
  required Widget inwardConfig,
  required Widget outwardConfig,
}) {
  final colors = AppColors.of(context);
  final reduceMotion = MediaQuery.disableAnimationsOf(context);
  final batchLocked = state.isSaving || state.showMergeDialog;
  final confirmationPending = state.scanMode == ScanMode.outward &&
      cubit.hasPendingOutwardDispatch;

  return SingleChildScrollView(
    padding: EdgeInsets.only(
      top: AppSpace.sm,
      left: AppSpace.md,
      right: AppSpace.md,
      bottom: AppTheme.floatingDockClearance(context),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(
            left: AppSpace.xxs,
            bottom: AppSpace.sm,
          ),
          child: Text(
            'Scanner',
            style: AppType.largeTitle(color: colors.label),
          ),
        ),
        // iOS Sliding Segmented Control (Inward vs Outward)
        LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 390;
            return IosSlidingSegmentedControl<ScanMode>(
              selectedValue: state.scanMode,
              onChanged: cubit.setScanMode,
              minHeight: 46,
              segments: [
                IosSegment(
                  value: ScanMode.inward,
                  label: isCompact ? 'Inward' : 'Inward Stock',
                  icon: LucideIcons.arrowDownLeft,
                ),
                IosSegment(
                  value: ScanMode.outward,
                  label: isCompact ? 'Outward' : 'Outward Sale',
                  icon: LucideIcons.arrowUpRight,
                ),
              ],
            );
          },
        ),

        const SizedBox(height: 14),

        // Configuration Card with smooth animated transition
        AnimatedSwitcher(
          duration:
              reduceMotion ? Duration.zero : const Duration(milliseconds: 200),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            if (reduceMotion) return child;
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.03),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            );
          },
          child: KeyedSubtree(
            key: ValueKey(state.scanMode),
            child: state.scanMode == ScanMode.inward
                ? inwardConfig
                : outwardConfig,
          ),
        ),

        const SizedBox(height: 14),

        // Camera Launcher
        cameraLauncher,

        const SizedBox(height: 12),

        // Instant Alert Toast
        if (state.lastAlert != null) ...[
          buildAlertBanner(context, cubit, state.lastAlert!),
          const SizedBox(height: 10),
        ],

        // Manual Input Box (or Gun Barcode Field)
        Row(
          children: [
            Expanded(
              child: TextField(
                controller: manualInputCtrl,
                focusNode: manualFocusNode,
                enabled: !batchLocked,
                textInputAction: TextInputAction.none,
                style: serialTextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w600,
                  color: colors.label,
                ),
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  suffixIcon: const ScannerKeyboardButton(),
                  suffixIconConstraints: const BoxConstraints(),
                  hintText: 'Manual serial or Bluetooth Gun scan...',
                  hintStyle: TextStyle(
                    fontFamily: 'sans-serif',
                    fontSize: 13,
                    color: colors.labelSecondary,
                  ),
                  filled: true,
                  fillColor: colors.bgCell,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 13),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    borderSide: BorderSide(color: colors.separator),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    borderSide: BorderSide(color: colors.separator),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                    borderSide:
                        BorderSide(color: colors.accentFill, width: 1.5),
                  ),
                ),
                onSubmitted: (val) {
                  final text = val.trim();
                  if (text.isNotEmpty) {
                    cubit.processBarcode(text);
                    manualInputCtrl.clear();
                  }
                  onRefocusManualInput();
                },
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              width: 48,
              height: 48,
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.label,
                  foregroundColor: colors.bgCell,
                  padding: EdgeInsets.zero,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                ),
                onPressed: batchLocked
                    ? null
                    : () {
                        final val = manualInputCtrl.text.trim();
                        if (val.isNotEmpty) {
                          cubit.processBarcode(val);
                          manualInputCtrl.clear();
                        }
                        onRefocusManualInput();
                      },
                child: const Icon(LucideIcons.plus, size: 20),
              ),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Live Staging Tray Badges
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          decoration: BoxDecoration(
            color: colors.bgCell,
            borderRadius: BorderRadius.circular(AppRadius.control),
            border: Border.all(color: colors.separator),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale =
                  MediaQuery.textScalerOf(context).scale(11) / 11;
              final isCompact = constraints.maxWidth < 280 * textScale;
              final modeColor = state.scanMode == ScanMode.inward
                  ? colors.inwardText
                  : colors.accentText;
              final modeTint = state.scanMode == ScanMode.inward
                  ? colors.inwardTint
                  : colors.accentTint;

              final totalSummary = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: modeTint,
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      LucideIcons.boxes,
                      size: 16,
                      color: modeColor,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '${state.stagingItems.length}',
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w700,
                            color: colors.label,
                            height: 1.1,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          ),
                        ),
                        Text(
                          state.scanMode == ScanMode.inward
                              ? 'Total Inward'
                              : 'Total Outward',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w500,
                            color: colors.labelSecondary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              );

              final isDark = Theme.of(context).brightness == Brightness.dark;
              final pills = Wrap(
                alignment:
                    isCompact ? WrapAlignment.start : WrapAlignment.end,
                crossAxisAlignment: WrapCrossAlignment.center,
                spacing: 6,
                runSpacing: 4,
                children: [
                  buildCountPill(
                    label: 'Panels',
                    count: state.panelCount,
                    icon: LucideIcons.sunMedium,
                    color: colors.warning,
                  ),
                  buildCountPill(
                    label: 'Inverters',
                    count: state.inverterCount,
                    icon: LucideIcons.zap,
                    color: isDark
                        ? const Color(0xFFC084FC)
                        : const Color(0xFF6B21A8),
                  ),
                ],
              );

              if (isCompact) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    totalSummary,
                    const SizedBox(height: 8),
                    pills,
                  ],
                );
              }

              return Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  totalSummary,
                  const SizedBox(width: 8),
                  Flexible(child: pills),
                ],
              );
            },
          ),
        ),

        const SizedBox(height: 14),

        // Staging Tray List
        StagingTrayList(
          items: state.scanMode == ScanMode.inward
              ? state.inwardItems
              : state.stagingItems,
          onRemoveItem: cubit.removeItem,
          onClearAll: cubit.clearStaging,
        ),

        const SizedBox(height: 16),

        // Save Action Button
        ConstrainedBox(
          constraints: const BoxConstraints(
            minWidth: double.infinity,
            minHeight: 52,
          ),
          child: FilledButton.icon(
            style: FilledButton.styleFrom(
              backgroundColor: colors.accentFill,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(AppRadius.control),
              ),
            ),
            onPressed: batchLocked ||
                    state.isReading ||
                    (state.stagingItems.isEmpty && !confirmationPending)
                ? null
                : state.scanMode == ScanMode.inward
                    ? cubit.saveInwardBatch
                    : cubit.beginOutwardSave,
            icon: state.isSaving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(
                        color: Colors.white, strokeWidth: 2),
                  )
                : const Icon(LucideIcons.save, size: 20),
            label: Text(
              confirmationPending
                  ? 'Retry dispatch confirmation'
                  : state.scanMode == ScanMode.inward
                      ? 'Save Inward Batch (${state.stagingItems.length})'
                      : 'Save & Complete Dispatch (${state.stagingItems.length})',
              style: const TextStyle(
                  fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ],
    ),
  );
}
