import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/scanner/state/serial_format_validator.dart';

/// Prompts the operator to rescan or keep an inward serial that looks cropped,
/// collides with a staged prefix, or deviates from the expected brand format.
class SerialFormatWarningDialog extends StatelessWidget {
  final SerialFormatWarning warning;
  final VoidCallback onRescan;
  final VoidCallback onKeepAnyway;

  const SerialFormatWarningDialog({
    super.key,
    required this.warning,
    required this.onRescan,
    required this.onKeepAnyway,
  });

  static Future<bool> show(
    BuildContext context,
    SerialFormatWarning warning,
  ) async {
    final keep = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => PopScope(
        canPop: true,
        child: SerialFormatWarningDialog(
          warning: warning,
          onRescan: () => Navigator.of(dialogContext).pop(false),
          onKeepAnyway: () => Navigator.of(dialogContext).pop(true),
        ),
      ),
    );
    return keep == true;
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final serialText = warning.isMultiple
        ? '${warning.primarySerial} (+${warning.flaggedSerials.length - 1} more)'
        : warning.primarySerial;

    return Dialog(
      backgroundColor: colors.bgCell,
      surfaceTintColor: Colors.transparent,
      insetPadding: const EdgeInsets.symmetric(
        horizontal: AppSpace.lg,
        vertical: AppSpace.xl,
      ),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sheet),
        side: BorderSide(color: colors.separator),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(AppSpace.lg),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: colors.warningTint,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                    ),
                    child: Icon(
                      LucideIcons.alertTriangle,
                      size: 20,
                      color: colors.warning,
                    ),
                  ),
                  const SizedBox(width: AppSpace.sm),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          warning.title,
                          style: AppType.headline(color: colors.label),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          warning.shortBadge,
                          style: AppType.caption1(color: colors.warning)
                              .copyWith(fontWeight: FontWeight.w600),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpace.md),
              Text(
                warning.reason,
                style: AppType.subhead(color: colors.labelSecondary),
              ),
              const SizedBox(height: AppSpace.md),
              Container(
                padding: const EdgeInsets.all(AppSpace.sm),
                decoration: BoxDecoration(
                  color: isDark ? colors.bgSubtle : colors.bgGrouped,
                  borderRadius: BorderRadius.circular(AppRadius.card),
                  border: Border.all(color: colors.separator),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text(
                      'Scanned serial',
                      style: AppType.caption1(color: colors.labelSecondary),
                    ),
                    const SizedBox(height: AppSpace.xxs),
                    SelectableText(
                      serialText,
                      style: serialTextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w700,
                        color: colors.label,
                      ),
                    ),
                    const SizedBox(height: AppSpace.sm),
                    Divider(height: 1, color: colors.separator),
                    const SizedBox(height: AppSpace.sm),
                    _ComparisonRow(
                      label: 'Scanned',
                      value: warning.scannedLabel,
                      valueColor: colors.warning,
                    ),
                    const SizedBox(height: AppSpace.xs),
                    _ComparisonRow(
                      label: 'Expected',
                      value: warning.expectedLabel,
                      valueColor: colors.label,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: AppSpace.lg),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: colors.accentFill,
                  foregroundColor: Colors.white,
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                ),
                onPressed: onRescan,
                child: Text(
                  'Rescan',
                  style: AppType.headline(color: Colors.white),
                ),
              ),
              const SizedBox(height: AppSpace.xs),
              OutlinedButton(
                style: OutlinedButton.styleFrom(
                  foregroundColor: colors.label,
                  side: BorderSide(color: colors.separator),
                  minimumSize: const Size.fromHeight(48),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(AppRadius.control),
                  ),
                ),
                onPressed: onKeepAnyway,
                child: Text(
                  'Keep anyway',
                  style: AppType.subhead(color: colors.label)
                      .copyWith(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ComparisonRow extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;

  const _ComparisonRow({
    required this.label,
    required this.value,
    required this.valueColor,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 72,
          child: Text(
            label,
            style: AppType.caption1(color: colors.labelSecondary),
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Expanded(
          child: Text(
            value,
            style: AppType.footnote(color: valueColor).copyWith(
              fontWeight: FontWeight.w600,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
      ],
    );
  }
}
