import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../config/theme.dart';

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

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        children: [
          // Header
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    const Text(
                      'SCANNED STAGING TRAY',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.8,
                        color: AppTheme.textDark,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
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
                if (items.isNotEmpty)
                  GestureDetector(
                    onTap: onClearAll,
                    child: const Text(
                      'Clear Tray',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.warningRed,
                      ),
                    ),
                  ),
              ],
            ),
          ),

          const Divider(height: 1, color: AppTheme.cardBorder),

          if (items.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 28),
              child: Center(
                child: Text(
                  'No items in staging tray.\nPoint camera at barcodes above to scan continuously.',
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
                final provisional = item['status'] == 'PROVISIONAL';
                final brand = item['brand'] as String? ?? 'Sunvine';
                final watt = item['wattageOrCapacity'] as String? ?? '550W';
                final dcr = item['dcrType'] as String? ?? 'DCR';

                return ListTile(
                  dense: true,
                  visualDensity: VisualDensity.compact,
                  leading: CircleAvatar(
                    radius: 12,
                    backgroundColor: AppTheme.surfaceLight,
                    child: Text(
                      '${items.length - idx}',
                      style: const TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w700,
                        color: AppTheme.textMuted,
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
                    provisional ? 'Provisional · verify online' : '$brand · $watt ($dcr)',
                    style: const TextStyle(
                      fontSize: 10,
                      color: AppTheme.textMuted,
                    ),
                  ),
                  trailing: IconButton(
                    icon: const Icon(LucideIcons.trash2, size: 16),
                    color: AppTheme.warningRed,
                    onPressed: () => onRemoveItem(item['id']),
                  ),
                );
              },
            ),
        ],
      ),
    );
  }
}
