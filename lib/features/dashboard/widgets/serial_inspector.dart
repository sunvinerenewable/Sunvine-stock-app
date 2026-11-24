import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class SerialInspector extends StatefulWidget {
  final List<InventoryItemModel> allItems;

  const SerialInspector({super.key, required this.allItems});

  @override
  State<SerialInspector> createState() => _SerialInspectorState();
}

class _SerialInspectorState extends State<SerialInspector> {
  static const _pageSize = 20;
  final TextEditingController _searchCtrl = TextEditingController();
  int _visibleCount = _pageSize;

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<InventoryItemModel> _findMatches(String query) {
    if (query.isEmpty) return const [];
    final search = query.toLowerCase();
    final exact = <InventoryItemModel>[];
    final partial = <InventoryItemModel>[];
    for (final item in widget.allItems) {
      final raw = item.serialRaw.trim().toLowerCase();
      final normalized = item.serialNormalized.toLowerCase();
      if (raw == search || normalized == search) {
        exact.add(item);
      } else if (raw.contains(search) || normalized.contains(search)) {
        partial.add(item);
      }
    }
    return exact..addAll(partial);
  }

  @override
  Widget build(BuildContext context) {
    final query = _searchCtrl.text.trim();
    final matches = _findMatches(query);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: const [
              Icon(LucideIcons.search, size: 14, color: AppTheme.textMuted),
              SizedBox(width: 6),
              Flexible(
                child: Text(
                  'LIVE SERIAL INSPECTOR',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.8,
                    color: AppTheme.textDark,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() => _visibleCount = _pageSize),
            style: const TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              suffixIcon: const ScannerKeyboardButton(),
              suffixIconConstraints: const BoxConstraints(),
              hintText: 'Type part of a serial or scan it',
              hintStyle:
                  const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              prefixIcon: const Icon(LucideIcons.search,
                  size: 18, color: AppTheme.textMuted),
              filled: true,
              fillColor: AppTheme.surfaceLight,
              contentPadding: const EdgeInsets.symmetric(vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppTheme.cardBorder),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: const BorderSide(color: AppTheme.cardBorder),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide:
                    const BorderSide(color: AppTheme.primaryGreen, width: 1.5),
              ),
            ),
          ),
          if (query.isNotEmpty) ...[
            const SizedBox(height: 12),
            if (matches.isEmpty)
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.alertCircle,
                        size: 16, color: Colors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'No stock records match this search.',
                        style: TextStyle(
                            fontSize: 11, color: Colors.amber.shade900),
                      ),
                    ),
                  ],
                ),
              )
            else ...[
              if (matches.length > 1) ...[
                Text(
                  '${matches.length} matching stock records',
                  style:
                      const TextStyle(fontSize: 11, color: AppTheme.textMuted),
                ),
                const SizedBox(height: 8),
              ],
              for (final (index, item)
                  in matches.take(_visibleCount).indexed) ...[
                if (index > 0) const SizedBox(height: 8),
                _buildFoundCard(item),
              ],
              if (matches.length > _visibleCount)
                TextButton(
                  onPressed: () => setState(() => _visibleCount += _pageSize),
                  child: const Text('Show more matches'),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildFoundCard(InventoryItemModel item) {
    final isDispatched = item.status == 'DISPATCHED';
    final (statusColor, background, border) = switch (item.status) {
      'AVAILABLE' => (
          AppTheme.darkGreen,
          const Color(0xFFF0FDF4),
          const Color(0xFFBBF7D0),
        ),
      'DISPATCHED' => (
          AppTheme.warningRed,
          const Color(0xFFFFF1F2),
          const Color(0xFFFECDD3),
        ),
      _ => (Colors.amber.shade900, Colors.amber.shade50, Colors.amber.shade200),
    };
    final inwardDate =
        item.inwardDate.isEmpty ? 'Unavailable' : item.inwardDate;
    final supplier = item.inwardSupplier ?? 'Unavailable';
    final dispatchDate =
        item.outwardDate == null ? '' : ' on ${item.outwardDate}';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                item.serialRaw,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'monospace',
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: statusColor,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  item.status.isEmpty
                      ? 'STATUS UNKNOWN'
                      : item.status.replaceAll('_', ' '),
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${item.brand} • ${item.wattageOrCapacity} (${item.dcrType})',
            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 4),
          Text(
            'Inward date: $inwardDate | Supplier: $supplier',
            style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
          ),
          if (isDispatched && item.outwardParty != null) ...[
            const SizedBox(height: 6),
            Text(
              'Dispatched to: ${item.outwardParty}$dispatchDate',
              style: const TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: AppTheme.warningRed,
              ),
            ),
          ],
        ],
      ),
    );
  }
}
