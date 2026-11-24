import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
    int totalPrevPanels = 0;
    int totalPrevInverters = 0;
    for (final s in existingSessions) {
      totalPrevPanels += s.totalPanels;
      totalPrevInverters += s.totalInverters;
    }

    return Dialog(
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      backgroundColor: Colors.white,
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(8),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.shade200),
                  ),
                  child: const Icon(LucideIcons.alertTriangle,
                      color: Colors.amber, size: 20),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Multiple Dispatches Today!',
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w800,
                          color: AppTheme.textDark,
                        ),
                      ),
                      Text(
                        'Party: $partyName',
                        style: const TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primaryGreen,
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
                color: AppTheme.surfaceLight,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: AppTheme.cardBorder),
              ),
              child: Column(
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      const Text('Previous Dispatches:',
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textMuted)),
                      Text('${existingSessions.length} sessions',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      const Text('Previously Dispatched:',
                          style: TextStyle(
                              fontSize: 11, color: AppTheme.textMuted)),
                      Text('$totalPrevPanels Panels, $totalPrevInverters Inv',
                          style: const TextStyle(
                              fontSize: 11, fontWeight: FontWeight.w700)),
                    ],
                  ),
                  const Divider(height: 12, color: AppTheme.cardBorder),
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 2,
                    children: [
                      const Text('Current Scanned Batch:',
                          style: TextStyle(
                              fontSize: 11,
                              color: AppTheme.primaryGreen,
                              fontWeight: FontWeight.w700)),
                      Text('+$newItemsCount Items',
                          style: const TextStyle(
                              fontSize: 11,
                              color: AppTheme.primaryGreen,
                              fontWeight: FontWeight.w900)),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Text(
              'Aap is customer ka data kaise record & export karna chahte hain?',
              style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: AppTheme.textDark),
            ),
            const SizedBox(height: 12),

            // Option A: Single Consolidated Sheet
            InkWell(
              onTap: onMergeSelected,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppTheme.primaryGreen.withValues(alpha: 0.06),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.primaryGreen, width: 1.5),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.layers,
                        size: 20, color: AppTheme.primaryGreen),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: const [
                          Text(
                            'Merge into Today\'s Master Sheet (Recommended)',
                            style: TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w800,
                                color: AppTheme.textDark),
                          ),
                          SizedBox(height: 2),
                          Text(
                            'Aaj ke pehle dispatches aur is naye scan ko ek hi final Excel me jod dega.',
                            style: TextStyle(
                                fontSize: 10, color: AppTheme.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 10),

            // Option B: Separate Excel Sheet
            InkWell(
              onTap: onSeparateSelected,
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppTheme.cardBorder),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.fileSpreadsheet,
                        size: 20, color: AppTheme.textMuted),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Create Separate Excel (Batch #${existingSessions.length + 1})',
                            style: const TextStyle(
                                fontSize: 12,
                                fontWeight: FontWeight.w700,
                                color: AppTheme.textDark),
                          ),
                          const SizedBox(height: 2),
                          const Text(
                            'Alag challan ya alag gaadi ke liye naya standalone Excel file banega.',
                            style: TextStyle(
                                fontSize: 10, color: AppTheme.textMuted),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ),

            const SizedBox(height: 12),
            Align(
              alignment: Alignment.centerRight,
              child: TextButton(
                onPressed: onDismiss,
                child: const Text('Cancel',
                    style: TextStyle(color: AppTheme.textMuted)),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
