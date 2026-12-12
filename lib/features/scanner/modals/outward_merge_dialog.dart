import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';

class OutwardMergeDialog extends StatelessWidget {
  final String partyName;
  final List<DispatchSessionModel> existingSessions;
  final int newItemsCount;
  final VoidCallback onMergeSelected;
  final VoidCallback onSeparateSelected;
  final VoidCallback onDismiss;

  const OutwardMergeDialog({
    super.key,
    required this.partyName,
    required this.existingSessions,
    required this.newItemsCount,
    required this.onMergeSelected,
    required this.onSeparateSelected,
    required this.onDismiss,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    int totalPrevPanels = 0;
    int totalPrevInverters = 0;
    for (final s in existingSessions) {
      totalPrevPanels += s.totalPanels;
      totalPrevInverters += s.totalInverters;
    }

    return Dialog(
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(AppRadius.sheet),
        side: BorderSide(color: colors.separator),
      ),
      backgroundColor: colors.bgCell,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(9),
                  decoration: BoxDecoration(
                    color: colors.warningTint,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: colors.warningBorder),
                  ),
                  child: Icon(LucideIcons.alertTriangle,
                      color: colors.warning, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Multiple Dispatches Today',
                        style: TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          color: colors.label,
                        ),
                      ),
                      Text(
                        'Party: $partyName',
                        style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.accentText,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: colors.bgSubtle,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: colors.separator),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text('Previous dispatches:',
                          style: TextStyle(
                              fontSize: 12, color: colors.labelSecondary)),
                      Text('${existingSessions.length} sessions',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.label,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text('Previously dispatched:',
                          style: TextStyle(
                              fontSize: 12, color: colors.labelSecondary)),
                      Text('$totalPrevPanels Panels, $totalPrevInverters Inv',
                          style: TextStyle(
                            fontSize: 12,
                            fontWeight: FontWeight.w700,
                            color: colors.label,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ],
                  ),
                  Divider(height: 14, color: colors.separator),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      Text('Current scanned batch:',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.accentText,
                            fontWeight: FontWeight.w700,
                          )),
                      Text('+$newItemsCount items',
                          style: TextStyle(
                            fontSize: 12,
                            color: colors.accentText,
                            fontWeight: FontWeight.w700,
                            fontFeatures: const [FontFeature.tabularFigures()],
                          )),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 14),
            Text(
              'How should this dispatch be recorded and exported?',
              style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w600,
                color: colors.label,
              ),
            ),
            const SizedBox(height: 12),

            // Option A: Single Consolidated Sheet
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onMergeSelected,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.accentTint,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.accentFill, width: 1.5),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.layers,
                          size: 20, color: colors.accentText),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Merge into Today\'s Master Sheet',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w700,
                                color: colors.label,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Recommended · Combines today\'s earlier dispatches and this scan into one Excel file.',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Option B: Separate Excel Sheet
            Material(
              color: Colors.transparent,
              child: InkWell(
                onTap: onSeparateSelected,
                borderRadius: BorderRadius.circular(14),
                child: Container(
                  padding: const EdgeInsets.all(14),
                  decoration: BoxDecoration(
                    color: colors.bgCell,
                    borderRadius: BorderRadius.circular(14),
                    border: Border.all(color: colors.separator),
                  ),
                  child: Row(
                    children: [
                      Icon(LucideIcons.fileSpreadsheet,
                          size: 20, color: colors.labelSecondary),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Create Separate Excel (Batch #${existingSessions.length + 1})',
                              style: TextStyle(
                                fontSize: 13.5,
                                fontWeight: FontWeight.w600,
                                color: colors.label,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'Exports a standalone Excel file for a separate challan or vehicle.',
                              style: TextStyle(
                                fontSize: 12,
                                color: colors.labelSecondary,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),

            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onDismiss,
                style: TextButton.styleFrom(
                    foregroundColor: colors.labelSecondary),
                child: const Text('Cancel'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
