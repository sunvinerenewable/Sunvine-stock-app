import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';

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

  Future<void> _confirmDelete(
      BuildContext context, String id, String serial) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (_) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Delete scan?',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Text(
          'Remove "$serial" from this batch?',
          style: const TextStyle(fontSize: 13),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.of(context).pop(true),
            style: TextButton.styleFrom(foregroundColor: AppTheme.warningRed),
            child: const Text('Delete',
                style: TextStyle(fontWeight: FontWeight.w800)),
          ),
        ],
      ),
    );
    if (confirmed == true) onRemoveItem(id);
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      const Flexible(
                        child: Text(
                          'SCANNED STAGING TRAY',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: FontWeight.w800,
                            letterSpacing: 0.8,
                            color: AppTheme.textDark,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 6, vertical: 2),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Text(
                          '${items.length} Scanned',
                          style: const TextStyle(
                            fontSize: 10,
                            fontWeight: FontWeight.w800,
                            color: AppTheme.darkGreen,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                if (items.isNotEmpty) ...[
                  const SizedBox(width: 8),
                  InkWell(
                    onTap: onClearAll,
                    borderRadius: BorderRadius.circular(8),
                    child: const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                      child: Text(
                        'Clear Tray',
                        style: TextStyle(
                          fontSize: 11,
                          fontWeight: FontWeight.w700,
                          color: AppTheme.warningRed,
                        ),
                      ),
                    ),
                  ),
                ],
              ],
            ),
          ),

          const Divider(height: 1, color: AppTheme.cardBorder),

          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No items in staging tray.\nTap "Start Camera" above to scan.',
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
              ),
            )
          else
            ListView.separated(
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              itemCount: items.length,
              separatorBuilder: (_, __) =>
                  const Divider(height: 1, color: AppTheme.cardBorder),
              itemBuilder: (context, idx) {
                final item = items[idx];
                final serial = item['serialNormalized'] as String;
                final id = item['id'] as String? ?? serial;
                final isVerifying = item['status'] == 'VERIFYING';
                final provisional = item['status'] == 'PROVISIONAL';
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
                    ? 'Verifying stock...'
                    : provisional
                        ? 'Provisional · verify online'
                        : details.isEmpty
                            ? (isPanel ? 'Panel' : 'Inverter')
                            : details.join(' · ');

                return Dismissible(
                  key: ValueKey(id),
                  direction: DismissDirection.endToStart,
                  background: Container(
                    alignment: Alignment.centerRight,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    color: AppTheme.warningRed.withValues(alpha: 0.15),
                    child: const Icon(LucideIcons.trash2,
                        color: AppTheme.warningRed, size: 18),
                  ),
                  onDismissed: (_) => onRemoveItem(id),
                  child: ListTile(
                    dense: true,
                    visualDensity: VisualDensity.compact,
                    leading: CircleAvatar(
                      radius: 12,
                      backgroundColor: isVerifying
                          ? Colors.blue.shade50
                          : provisional
                              ? Colors.amber.shade50
                              : AppTheme.surfaceLight,
                      child: isVerifying
                          ? SizedBox(
                              width: 10,
                              height: 10,
                              child: CircularProgressIndicator(
                                strokeWidth: 1.5,
                                color: Colors.blue.shade700,
                              ),
                            )
                          : Text(
                              '${items.length - idx}',
                              style: TextStyle(
                                fontSize: 10,
                                fontWeight: FontWeight.w700,
                                color: provisional
                                    ? Colors.amber.shade800
                                    : AppTheme.textMuted,
                              ),
                            ),
                    ),
                    title: Text(
                      serial,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                        fontFamily: 'monospace',
                      ),
                    ),
                    subtitle: Text(
                      subtitleText,
                      style: TextStyle(
                        fontSize: 10,
                        color: isVerifying
                            ? Colors.blue.shade700
                            : provisional
                                ? Colors.amber.shade700
                                : AppTheme.textMuted,
                      ),
                    ),
                    trailing: IconButton(
                      icon: const Icon(LucideIcons.trash2, size: 16),
                      color: AppTheme.warningRed,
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
