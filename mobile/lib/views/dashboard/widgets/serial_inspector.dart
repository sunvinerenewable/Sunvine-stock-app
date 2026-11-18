import 'package:flutter/material.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../config/theme.dart';
import '../../../models/inventory_item_model.dart';

class SerialInspector extends StatefulWidget {
  final List<InventoryItemModel> allItems;

  const SerialInspector({super.key, required this.allItems});

  @override
  State<SerialInspector> createState() => _SerialInspectorState();
}

class _SerialInspectorState extends State<SerialInspector> {
  final TextEditingController _searchCtrl = TextEditingController();
  InventoryItemModel? _foundItem;
  bool _searched = false;

  void _onSearch(String query) {
    final clean = query.trim().toUpperCase().replaceAll(RegExp(r'[\s\-_]'), '');
    if (clean.isEmpty) {
      setState(() {
        _foundItem = null;
        _searched = false;
      });
      return;
    }

    final match = widget.allItems.cast<InventoryItemModel?>().firstWhere(
          (item) => item!.serialNormalized.contains(clean),
          orElse: () => null,
        );

    setState(() {
      _foundItem = match;
      _searched = true;
    });
  }

  @override
  Widget build(BuildContext context) {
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
              Text(
                'LIVE SERIAL INSPECTOR',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.8,
                  color: AppTheme.textDark,
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: _onSearch,
            style: const TextStyle(
              fontSize: 13,
              fontFamily: 'monospace',
              fontWeight: FontWeight.w600,
            ),
            decoration: InputDecoration(
              hintText: 'Type or scan serial (e.g. SNV-2026-9901)...',
              hintStyle: const TextStyle(fontSize: 12, color: AppTheme.textMuted),
              prefixIcon: const Icon(LucideIcons.search, size: 18, color: AppTheme.textMuted),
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
                borderSide: const BorderSide(color: AppTheme.primaryGreen, width: 1.5),
              ),
            ),
          ),
          if (_searched) ...[
            const SizedBox(height: 12),
            if (_foundItem != null)
              _buildFoundCard(_foundItem!)
            else
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: Colors.amber.shade50,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.amber.shade200),
                ),
                child: Row(
                  children: [
                    const Icon(LucideIcons.alertCircle, size: 16, color: Colors.amber),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Serial "${_searchCtrl.text}" not found in database.',
                        style: TextStyle(fontSize: 11, color: Colors.amber.shade900),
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

  Widget _buildFoundCard(InventoryItemModel item) {
    final isAvail = item.status == 'AVAILABLE';
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: isAvail ? const Color(0xFFF0FDF4) : const Color(0xFFFFF1F2),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: isAvail ? const Color(0xFFBBF7D0) : const Color(0xFFFECDD3),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                item.serialNormalized,
                style: const TextStyle(
                  fontSize: 13,
                  fontWeight: FontWeight.w800,
                  fontFamily: 'monospace',
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: isAvail ? AppTheme.primaryGreen : AppTheme.warningRed,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Text(
                  isAvail ? 'IN WAREHOUSE' : 'DISPATCHED / SOLD',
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
            'Inward Date: ${item.inwardDate} | Supplier: ${item.inwardSupplier ?? "Surat Central"}',
            style: const TextStyle(fontSize: 10, color: AppTheme.textMuted),
          ),
          if (!isAvail && item.outwardParty != null) ...[
            const SizedBox(height: 6),
            Text(
              'Dispatched To: ${item.outwardParty} on ${item.outwardDate}',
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
