import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/services/admin_stock_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/admin_stock/stock_edit_dialogs.dart';
import 'package:sunvine_scanner/shared/widgets/ios_patterns.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

class SerialInspector extends StatefulWidget {
  final List<InventoryItemModel> allItems;
  final bool canEditStock;
  final Future<void> Function()? onStockMutated;

  const SerialInspector({
    super.key,
    required this.allItems,
    this.canEditStock = false,
    this.onStockMutated,
  });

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
    final colors = AppColors.of(context);
    final query = _searchCtrl.text.trim();
    final matches = _findMatches(query);

    return StockCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(LucideIcons.search, size: 16, color: colors.labelSecondary),
              const SizedBox(width: 8),
              Flexible(
                child: Text(
                  'Live Serial Inspector',
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.label,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _searchCtrl,
            onChanged: (_) => setState(() => _visibleCount = _pageSize),
            style: serialTextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: colors.label,
            ),
            decoration: InputDecoration(
              suffixIcon: const ScannerKeyboardButton(),
              suffixIconConstraints: const BoxConstraints(),
              hintText: 'Type part of a serial or scan it',
              hintStyle: TextStyle(
                fontFamily: 'sans-serif',
                fontSize: 13,
                color: colors.labelSecondary,
              ),
              prefixIcon: Icon(
                LucideIcons.search,
                size: 18,
                color: colors.labelSecondary,
              ),
              filled: true,
              fillColor: colors.bgSubtle,
              contentPadding: const EdgeInsets.symmetric(
                horizontal: 12,
                vertical: 13,
              ),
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
                borderSide: BorderSide(color: colors.accentFill, width: 1.5),
              ),
            ),
          ),
          if (query.isNotEmpty) ...[
            const SizedBox(height: 12),
            if (matches.isEmpty)
              const IosEmptyState(
                icon: LucideIcons.searchX,
                title: 'No Matching Serials',
                subtitle: 'Check the serial characters or scan again.',
              )
            else ...[
              if (matches.length > 1) ...[
                Text(
                  '${matches.length} matching stock records',
                  style: TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w500,
                    color: colors.labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 8),
              ],
              for (final (index, item)
                  in matches.take(_visibleCount).indexed) ...[
                if (index > 0) const SizedBox(height: 8),
                _buildFoundCard(context, item, colors),
              ],
              if (matches.length > _visibleCount)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton(
                    onPressed: () => setState(() => _visibleCount += _pageSize),
                    child: const Text('Show more matches'),
                  ),
                ),
            ],
          ],
        ],
      ),
    );
  }

  Widget _buildFoundCard(
    BuildContext context,
    InventoryItemModel item,
    AppColors colors,
  ) {
    final isDispatched = item.status == 'DISPATCHED';
    final (badgeBg, badgeFg, background, border, statusIcon) =
        switch (item.status) {
      'AVAILABLE' => (
          colors.accentFill,
          Colors.white,
          colors.accentTint,
          colors.accentBorder,
          LucideIcons.checkCircle2,
        ),
      'DISPATCHED' => (
          colors.danger,
          Colors.white,
          colors.dangerTint,
          colors.dangerBorder,
          LucideIcons.truck,
        ),
      _ => (
          colors.warning,
          Colors.white,
          colors.warningTint,
          colors.warningBorder,
          LucideIcons.alertTriangle,
        ),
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
        borderRadius: BorderRadius.circular(AppRadius.control),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                item.serialRaw,
                style: serialTextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: colors.label,
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: badgeBg,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(statusIcon, size: 12, color: badgeFg),
                    const SizedBox(width: 4),
                    Text(
                      item.status.isEmpty
                          ? 'UNKNOWN'
                          : item.status.replaceAll('_', ' '),
                      style: TextStyle(
                        color: badgeFg,
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            '${item.brand} · ${item.wattageOrCapacity} (${item.dcrType})',
            style: TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w600,
              color: colors.label,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'Inward date: $inwardDate · Supplier: $supplier',
            style: TextStyle(fontSize: 12, color: colors.labelSecondary),
          ),
          if (isDispatched && item.outwardParty != null) ...[
            const SizedBox(height: 6),
            Text(
              'Dispatched to: ${item.outwardParty}$dispatchDate',
              style: TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w700,
                color: colors.danger,
              ),
            ),
          ],
          const SizedBox(height: 8),
          Wrap(
            alignment: WrapAlignment.end,
            spacing: 4,
            children: [
              TextButton.icon(
                onPressed: () => _openHistorySheet(item),
                icon: const Icon(LucideIcons.history, size: 14),
                label: const Text('History'),
              ),
              if (widget.canEditStock &&
                  item.status == 'AVAILABLE' &&
                  item.id != null) ...[
                TextButton.icon(
                  onPressed: () async {
                    final service = AdminStockService(Supabase.instance.client);
                    if (await showItemEditSheet(
                      context: context,
                      service: service,
                      item: item,
                    )) {
                      await widget.onStockMutated?.call();
                    }
                  },
                  icon: const Icon(LucideIcons.pencil, size: 14),
                  label: const Text('Edit'),
                ),
                TextButton.icon(
                  onPressed: () async {
                    final service = AdminStockService(Supabase.instance.client);
                    if (await showSoftDeleteConfirmSheet(
                      context: context,
                      service: service,
                      title: 'Soft Delete Serial?',
                      summary:
                          'Serial ${item.serialRaw} will be marked DELETED.',
                      stockId: item.id,
                    )) {
                      await widget.onStockMutated?.call();
                    }
                  },
                  icon: Icon(LucideIcons.trash2,
                      size: 14, color: colors.danger),
                  label: Text('Soft Delete',
                      style: TextStyle(color: colors.danger)),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Future<void> _openHistorySheet(InventoryItemModel item) async {
    final colors = AppColors.of(context);
    final future = context.read<SupabaseService>().getSerialHistory(
      serialRaw: item.serialRaw,
      brand: item.brand,
    );
    await showModalBottomSheet<void>(
      context: context,
      backgroundColor: colors.bgCell,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (sheetContext) => SafeArea(
        child: DraggableScrollableSheet(
          expand: false,
          initialChildSize: 0.55,
          minChildSize: 0.35,
          maxChildSize: 0.85,
          builder: (_, scrollController) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  'Audit Trail · ${item.serialRaw}',
                  style: AppType.headline(color: colors.label),
                ),
                const SizedBox(height: 2),
                Text(
                  '${item.brand} · ${item.wattageOrCapacity} · Current: ${item.status}',
                  style: AppType.footnote(color: colors.labelSecondary),
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: FutureBuilder<List<Map<String, dynamic>>>(
                    future: future,
                    builder: (_, snapshot) {
                      if (snapshot.connectionState == ConnectionState.waiting) {
                        return const Center(
                          child: CircularProgressIndicator(),
                        );
                      }
                      if (snapshot.hasError) {
                        return Center(
                          child: Text(
                            'Could not load history. Check connection or migration 050.',
                            textAlign: TextAlign.center,
                            style: TextStyle(color: colors.danger),
                          ),
                        );
                      }
                      final events = snapshot.data ?? const [];
                      if (events.isEmpty) {
                        return Center(
                          child: Text(
                            'No history records found.',
                            style: TextStyle(color: colors.labelSecondary),
                          ),
                        );
                      }
                      return ListView.separated(
                        controller: scrollController,
                        itemCount: events.length,
                        separatorBuilder: (_, __) => Divider(
                          height: 1,
                          color: colors.separator,
                        ),
                        itemBuilder: (_, idx) {
                          final e = events[idx];
                          final type = (e['event_type'] ?? '').toString();
                          final ts = (e['timestamp'] ?? '').toString();
                          final party = (e['party'] ?? '').toString().trim();
                          final challan =
                              (e['challan'] ?? '').toString().trim();
                          final remarks =
                              (e['remarks'] ?? '').toString().trim();
                          final Color dotColor = switch (type) {
                            'INWARD' => colors.inwardText,
                            'OUTWARD' => colors.accentText,
                            'RETURN' => colors.warning,
                            'DAMAGED' => colors.danger,
                            _ => colors.labelSecondary,
                          };
                          return Padding(
                            padding: const EdgeInsets.symmetric(vertical: 10),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Container(
                                  margin: const EdgeInsets.only(top: 4),
                                  width: 10,
                                  height: 10,
                                  decoration: BoxDecoration(
                                    color: dotColor,
                                    shape: BoxShape.circle,
                                  ),
                                ),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Text(
                                            type,
                                            style: TextStyle(
                                              fontSize: 12.5,
                                              fontWeight: FontWeight.w800,
                                              color: dotColor,
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: Text(
                                              ts,
                                              textAlign: TextAlign.right,
                                              style: TextStyle(
                                                fontSize: 11.5,
                                                color: colors.labelSecondary,
                                                fontFeatures: const [
                                                  FontFeature.tabularFigures(),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (party.isNotEmpty ||
                                          challan.isNotEmpty)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 2),
                                          child: Text(
                                            [
                                              if (party.isNotEmpty) party,
                                              if (challan.isNotEmpty)
                                                'CH: $challan',
                                            ].join(' · '),
                                            style: TextStyle(
                                              fontSize: 12,
                                              color: colors.label,
                                            ),
                                          ),
                                        ),
                                      if (remarks.isNotEmpty)
                                        Padding(
                                          padding:
                                              const EdgeInsets.only(top: 2),
                                          child: Text(
                                            remarks,
                                            style: TextStyle(
                                              fontSize: 11.5,
                                              color: colors.labelSecondary,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                      );
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
