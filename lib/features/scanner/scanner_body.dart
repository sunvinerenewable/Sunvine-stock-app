import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/scanner/scanner_mode_controls.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'package:sunvine_scanner/features/scanner/widgets/staging_tray_list.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

Widget buildAlertBanner(ContinuousScannerCubit cubit, ScanAlert alert) {
  Color bg = const Color(0xFFF0FDF4);
  Color border = const Color(0xFFBBF7D0);
  Color textCol = const Color(0xFF14532D);
  IconData icon = LucideIcons.checkCircle2;

  if (alert.type == AlertType.warning) {
    bg = Colors.amber.shade50;
    border = Colors.amber.shade200;
    textCol = Colors.amber.shade900;
    icon = LucideIcons.alertTriangle;
  } else if (alert.type == AlertType.error) {
    bg = const Color(0xFFFFF1F2);
    border = const Color(0xFFFECDD3);
    textCol = const Color(0xFF881337);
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
    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    decoration: BoxDecoration(
      color: bg,
      borderRadius: BorderRadius.circular(10),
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
              padding: const EdgeInsets.only(top: 1),
              child: Icon(icon, size: 16, color: textCol),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    mainText,
                    style: TextStyle(
                      fontSize: 11.5,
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
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                        color: textCol.withValues(alpha: 0.8),
                      ),
                    ),
                  ],
                ],
              ),
            ),
            const SizedBox(width: 6),
            InkWell(
              onTap: cubit.clearAlert,
              borderRadius: BorderRadius.circular(12),
              child: Padding(
                padding: const EdgeInsets.all(2),
                child: Icon(
                  LucideIcons.x,
                  size: 14,
                  color: textCol.withValues(alpha: 0.7),
                ),
              ),
            ),
          ],
        ),
        if (isTraySwitchBlock) ...[
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  side: BorderSide(color: Colors.red.shade300),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
                  ),
                  backgroundColor: Colors.white,
                ),
                onPressed: () {
                  cubit.clearStaging();
                },
                child: Text(
                  'Clear Tray',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                    color: Colors.red.shade700,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  visualDensity: VisualDensity.compact,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                  backgroundColor: AppTheme.primaryGreen,
                  foregroundColor: Colors.white,
                  elevation: 0,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(8),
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
                    fontSize: 11,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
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
  final batchLocked = state.isSaving || state.showMergeDialog;
  final confirmationPending = state.scanMode == ScanMode.outward &&
      cubit.hasPendingOutwardDispatch;

  return SingleChildScrollView(
    padding: const EdgeInsets.only(
      top: 12,
      left: 16,
      right: 16,
      bottom: 16,
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // Mode Switcher (Inward vs Outward)
        LayoutBuilder(
          builder: (context, constraints) {
            final isCompact = constraints.maxWidth < 390;
            final inwardLabel =
                isCompact ? 'Inward Stock' : 'Inward (Purchase Stock)';
            final outwardLabel =
                isCompact ? 'Outward Sale' : 'Outward (Party Sale)';
            final isOutward = state.scanMode == ScanMode.outward;

            return Container(
              constraints: const BoxConstraints(minHeight: 46),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(34),
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.12),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.08),
                    blurRadius: 20,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.05),
                    blurRadius: 10,
                    offset: const Offset(0, 3),
                  ),
                ],
              ),
              child: LayoutBuilder(
                builder: (context, innerConstraints) {
                  final totalWidth = innerConstraints.maxWidth;
                  final pillWidth = totalWidth / 2;
                  return Stack(
                    children: [
                      // Smooth sliding active pill matching SlidingTabs
                      AnimatedPositioned(
                        left: isOutward ? pillWidth : 0,
                        top: 0,
                        bottom: 0,
                        width: pillWidth,
                        duration: const Duration(milliseconds: 250),
                        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.primaryGreen,
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: AppTheme.darkGreen,
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryGreen
                                    .withValues(alpha: 0.38),
                                blurRadius: 10,
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Foreground mode buttons
                      Row(
                        children: [
                          Expanded(
                            child: ModeSwitchButton(
                              label: inwardLabel,
                              icon: LucideIcons.arrowDownLeft,
                              isSelected: !isOutward,
                              onTap: () =>
                                  cubit.setScanMode(ScanMode.inward),
                            ),
                          ),
                          Expanded(
                            child: ModeSwitchButton(
                              label: outwardLabel,
                              icon: LucideIcons.arrowUpRight,
                              isSelected: isOutward,
                              onTap: () =>
                                  cubit.setScanMode(ScanMode.outward),
                            ),
                          ),
                        ],
                      ),
                    ],
                  );
                },
              ),
            );
          },
        ),

        const SizedBox(height: 14),

        // Configuration Card with smooth animated transition
        AnimatedSwitcher(
          duration: const Duration(milliseconds: 220),
          switchInCurve: Curves.easeOutCubic,
          switchOutCurve: Curves.easeInCubic,
          transitionBuilder: (child, animation) {
            return FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, 0.04),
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
          buildAlertBanner(cubit, state.lastAlert!),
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
                style: const TextStyle(
                  fontFamily: 'monospace',
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
                textCapitalization: TextCapitalization.characters,
                decoration: InputDecoration(
                  suffixIcon: const ScannerKeyboardButton(),
                  suffixIconConstraints: const BoxConstraints(),
                  hintText: 'Manual serial or Bluetooth Gun scan...',
                  hintStyle: const TextStyle(fontSize: 11),
                  filled: true,
                  fillColor: Colors.white,
                  contentPadding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 12),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide:
                        const BorderSide(color: AppTheme.cardBorder),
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
            ElevatedButton(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.textDark,
                foregroundColor: Colors.white,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(14),
                ),
                padding: const EdgeInsets.symmetric(
                    horizontal: 16, vertical: 14),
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
              child: const Icon(LucideIcons.plus, size: 18),
            ),
          ],
        ),

        const SizedBox(height: 14),

        // Live Staging Tray Badges
        Container(
          width: double.infinity,
          padding:
              const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppTheme.cardBorder),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final textScale =
                  MediaQuery.textScalerOf(context).scale(11) / 11;
              final isCompact = constraints.maxWidth < 280 * textScale;

              final totalSummary = Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: (state.scanMode == ScanMode.inward
                              ? Colors.blue.shade700
                              : AppTheme.primaryGreen)
                          .withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: Icon(
                      LucideIcons.boxes,
                      size: 15,
                      color: state.scanMode == ScanMode.inward
                          ? Colors.blue.shade700
                          : AppTheme.primaryGreen,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        '${state.stagingItems.length}',
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textDark,
                          height: 1.1,
                        ),
                      ),
                      Text(
                        state.scanMode == ScanMode.inward
                            ? 'Total Inward'
                            : 'Total Outward',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 9.5,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              );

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
                    color: Colors.amber.shade800,
                  ),
                  buildCountPill(
                    label: 'Inverters',
                    count: state.inverterCount,
                    icon: LucideIcons.zap,
                    color: Colors.deepPurple.shade700,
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
          items: state.scanMode == ScanMode.inward ? state.inwardItems : state.stagingItems,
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
          child: ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: state.scanMode == ScanMode.inward
                  ? Colors.blue.shade700
                  : AppTheme.primaryGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
              elevation: 3,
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
                  ? 'Save Inward Batch (${state.stagingItems.length} Items) to Supabase'
                  : 'Save & Complete Dispatch (${state.stagingItems.length} Items)',
              style: const TextStyle(
                  fontSize: 13, fontWeight: FontWeight.w800),
            ),
          ),
        ),
      ],
    ),
  );
}
