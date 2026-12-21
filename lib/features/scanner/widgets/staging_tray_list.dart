import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

class StagingTrayList extends StatelessWidget {
  final List<Map<String, dynamic>> items;
  final ValueChanged<String> onRemoveItem;
  final VoidCallback onClearAll;

  const StagingTrayList({
    super.key,
    required this.items,
    required this.onRemoveItem,
    required this.onClearAll,
  });

  Future<bool> _confirmDeleteDialog(
      BuildContext context, String serial) async {
    final colors = AppColors.of(context);
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Delete scan?'),
        content: Text(
          'Remove "$serial" from this batch?',
          style: AppType.subhead(color: colors.labelSecondary),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            style: TextButton.styleFrom(foregroundColor: colors.danger),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return confirmed == true;
  }

  Future<void> _confirmDelete(
      BuildContext context, String id, String serial) async {
    if (await _confirmDeleteDialog(context, serial)) {
      onRemoveItem(id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);

    return StockCard(
      width: double.infinity,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    Text(
                      'Scanned Staging Tray',
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: colors.label,
                      ),
                    ),
                    Container(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 3),
                      decoration: BoxDecoration(
                        color: colors.accentTint,
                        borderRadius: BorderRadius.circular(AppRadius.chip),
                        border: Border.all(color: colors.accentBorder),
                      ),
                      child: Text(
                        '${items.length} scanned',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: colors.accentText,
                          fontFeatures: const [FontFeature.tabularFigures()],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              if (items.isNotEmpty)
                TextButton(
                  style: TextButton.styleFrom(
                    foregroundColor: colors.danger,
                    minimumSize: const Size(44, 44),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  onPressed: onClearAll,
                  child: const Text(
                    'Clear Tray',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                  ),
                ),
            ],
          ),

          const SizedBox(height: 10),
          Divider(height: 1, color: colors.separator),

          if (items.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 4),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    LucideIcons.scanLine,
                    size: 18,
                    color: colors.labelSecondary,
                  ),
                  const SizedBox(width: 10),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'No Scanned Items',
                          style: AppType.subhead(color: colors.label)
                              .copyWith(fontWeight: FontWeight.w600),
                        ),
                        Text(
                          'Use camera or handheld gun to scan.',
                          style: AppType.caption1(color: colors.labelSecondary),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              padding: EdgeInsets.zero,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  Divider(height: 1, color: colors.separator),
              itemBuilder: (context, idx) {
                final item = items[idx];
                final serial = item['serialNormalized'] as String;
                final id = item['id'] as String? ?? serial;
                final isVerifying = item['status'] == 'VERIFYING';
                final provisional = item['status'] == 'PROVISIONAL';
                final formatWarning = item['formatWarning'] as String?;
                final hasFormatWarning =
                    !isVerifying && !provisional && formatWarning != null;
                final brand = item['brand'] as String? ?? '';
                final watt = item['wattageOrCapacity'] as String? ?? '';
                final dcr = item['dcrType'] as String? ?? 'DCR';
                final isPanel =
                    (item['itemType'] as String? ?? 'PANEL') == 'PANEL';

                final details = <String>[];
                if (brand.isNotEmpty) details.add(brand);
                if (watt.isNotEmpty) details.add(watt);
                if (isPanel && dcr.isNotEmpty) details.add('($dcr)');
                final subtitleText = isVerifying
                    ? 'Verifying stock…'
                    : provisional
                        ? 'Provisional · verify online'
                        : details.isEmpty
                            ? (isPanel ? 'Panel' : 'Inverter')
                            : details.join(' · ');

                return Dismissible(
                  key: ValueKey(id),
                  direction: DismissDirection.endToStart,
                  confirmDismiss: (_) => _confirmDeleteDialog(context, serial),
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    color: colors.dangerTint,
                    child: Icon(LucideIcons.trash2,
                        color: colors.danger, size: 18),
                  ),
                  onDismissed: (_) => onRemoveItem(id),
                  child: ListTile(
                    contentPadding: const EdgeInsets.symmetric(
                      horizontal: 2,
                      vertical: 2,
                    ),
                    leading: CircleAvatar(
                      radius: 14,
                      backgroundColor: isVerifying
                          ? colors.inwardTint
                          : (provisional || hasFormatWarning)
                              ? colors.warningTint
                              : colors.bgSubtle,
                      child: isVerifying
                          ? SizedBox(
                              width: 12,
                              height: 12,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.8,
                                color: colors.inwardText,
                              ),
                            )
                          : (provisional || hasFormatWarning)
                              ? Icon(LucideIcons.alertTriangle,
                                  size: 13, color: colors.warning)
                              : Text(
                                  '${items.length - idx}',
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: colors.labelSecondary,
                                    fontFeatures: const [
                                      FontFeature.tabularFigures(),
                                    ],
                                  ),
                                ),
                    ),
                    title: Text(
                      serial,
                      style: serialTextStyle(
                        fontSize: 13.5,
                        fontWeight: FontWeight.w700,
                        color: colors.label,
                      ),
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          subtitleText,
                          style: TextStyle(
                            fontSize: 12,
                            color: isVerifying
                                ? colors.inwardText
                                : provisional
                                    ? colors.warning
                                    : colors.labelSecondary,
                          ),
                        ),
                        if (hasFormatWarning) ...[
                          const SizedBox(height: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(
                              horizontal: 6,
                              vertical: 2,
                            ),
                            decoration: BoxDecoration(
                              color: colors.warningTint,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.chip),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  LucideIcons.alertTriangle,
                                  size: 11,
                                  color: colors.warning,
                                ),
                                const SizedBox(width: 4),
                                Text(
                                  formatWarning,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w600,
                                    color: colors.warning,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ],
                    ),
                    trailing: IconButton(
                      tooltip: 'Remove scan',
                      constraints:
                          const BoxConstraints(minWidth: 44, minHeight: 44),
                      icon: const Icon(LucideIcons.trash2, size: 18),
                      color: colors.danger,
                      onPressed: () => _confirmDelete(context, id, serial),
                    ),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
