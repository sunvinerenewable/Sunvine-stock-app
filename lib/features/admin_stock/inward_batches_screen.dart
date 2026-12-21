import 'package:intl/intl.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/models/inward_batch_summary_model.dart';
import 'package:sunvine_scanner/data/models/stock_audit_log_model.dart';
import 'package:sunvine_scanner/data/services/admin_stock_service.dart';
import 'package:sunvine_scanner/features/admin_stock/stock_edit_dialogs.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';

class InwardBatchesScreen extends StatefulWidget {
  const InwardBatchesScreen({
    super.key,
    required this.dashboardCubit,
    SupabaseClient? client,
  }) : _client = client;

  final DashboardCubit dashboardCubit;
  final SupabaseClient? _client;

  @override
  State<InwardBatchesScreen> createState() => _InwardBatchesScreenState();
}

class _InwardBatchesScreenState extends State<InwardBatchesScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabs = TabController(length: 3, vsync: this);
  late final AdminStockService _service =
      AdminStockService(widget._client ?? Supabase.instance.client);

  bool _loading = true;
  String? _error;
  List<InwardBatchSummaryModel> _batches = const [];
  List<StockAuditLogModel> _auditLogs = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _tabs.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (!mounted) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final results = await Future.wait([
        _service.fetchInwardBatches(includeDeleted: true),
        _service.fetchAuditLogs(limit: 120),
      ]);
      if (!mounted) return;
      setState(() {
        _batches = results[0] as List<InwardBatchSummaryModel>;
        _auditLogs = results[1] as List<StockAuditLogModel>;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = e.toString();
        _loading = false;
      });
    }
  }

  Future<void> _reloadAll() async {
    await _load();
    await widget.dashboardCubit.loadStockSummary(afterWrite: true);
  }

  Future<void> _openBatchDetail(InwardBatchSummaryModel batch) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (ctx) => _BatchItemsSheet(
        service: _service,
        batch: batch,
        onMutated: _reloadAll,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final activeBatches = _batches
        .where((b) =>
            !b.isDeleted &&
            (b.availableCount > 0 || b.dispatchedCount > 0))
        .toList();
    final deletedBatches =
        _batches.where((b) => b.isDeleted || b.deletedCount > 0).toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Inward Batches & Audit'),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            onPressed: _load,
            icon: const Icon(LucideIcons.refreshCw, size: 18),
          ),
        ],
        bottom: TabBar(
          controller: _tabs,
          tabs: [
            Tab(text: 'Active (${activeBatches.length})'),
            Tab(text: 'Deleted (${deletedBatches.length})'),
            Tab(text: 'Audit (${_auditLogs.length})'),
          ],
        ),
      ),
      body: SafeArea(
        top: false,
        child: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(_error!,
                            style: TextStyle(color: colors.danger)),
                        const SizedBox(height: 12),
                        FilledButton(
                            onPressed: _load, child: const Text('Retry')),
                      ],
                    ),
                  ),
                )
              : TabBarView(
                  controller: _tabs,
                  children: [
                    _BatchList(
                      batches: activeBatches,
                      emptyText: 'No active inward batches.',
                      onTap: _openBatchDetail,
                      onEdit: (b) async {
                        if (await showBatchEditSheet(
                            context: context, service: _service, batch: b)) {
                          await _reloadAll();
                        }
                      },
                      onDelete: (b) async {
                        if (await showSoftDeleteConfirmSheet(
                          context: context,
                          service: _service,
                          title: 'Soft Delete Batch?',
                          summary:
                              '${b.availableCount} available item(s) will be soft-deleted (${b.dispatchedCount} dispatched skipped).',
                          batchId: b.batchId,
                        )) {
                          await _reloadAll();
                        }
                      },
                      onRestore: null,
                    ),
                    _BatchList(
                      batches: deletedBatches,
                      emptyText: 'No soft-deleted batches.',
                      onTap: _openBatchDetail,
                      onEdit: null,
                      onDelete: null,
                      onRestore: (b) async {
                        try {
                          await _service.restoreStock(
                            batchId: b.batchId,
                            reason: 'Restored from Deleted tab',
                          );
                          await _reloadAll();
                        } catch (e) {
                          if (!context.mounted) return;
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text('Could not restore batch: $e')),
                          );
                        }
                      },
                    ),
                    _AuditLogList(logs: _auditLogs),
                  ],
                ),
      ),
    );
  }
}

class _BatchList extends StatelessWidget {
  const _BatchList({
    required this.batches,
    required this.emptyText,
    required this.onTap,
    required this.onEdit,
    required this.onDelete,
    required this.onRestore,
  });

  final List<InwardBatchSummaryModel> batches;
  final String emptyText;
  final ValueChanged<InwardBatchSummaryModel> onTap;
  final ValueChanged<InwardBatchSummaryModel>? onEdit;
  final ValueChanged<InwardBatchSummaryModel>? onDelete;
  final ValueChanged<InwardBatchSummaryModel>? onRestore;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (batches.isEmpty) {
      return Center(
        child: Text(emptyText, style: TextStyle(color: colors.labelSecondary)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: batches.length,
      separatorBuilder: (_, __) => const SizedBox(height: 10),
      itemBuilder: (context, index) {
        final b = batches[index];
        return Card(
          child: InkWell(
            borderRadius: BorderRadius.circular(AppRadius.card),
            onTap: () => onTap(b),
            child: Padding(
              padding: const EdgeInsets.all(14),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${b.brand} · ${b.wattageOrCapacity} (${b.dcrType})',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: colors.label,
                          ),
                        ),
                      ),
                      if (b.editCount > 0)
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.accentTint,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Text(
                            'Edited ${b.editCount}x',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.accentText,
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    '${b.supplierName} · ${b.batchDate}'
                    '${b.challanNo != null && b.challanNo!.isNotEmpty ? ' · Challan ${b.challanNo}' : ''}',
                    style:
                        TextStyle(fontSize: 13, color: colors.labelSecondary),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'Available: ${b.availableCount}  •  Dispatched: ${b.dispatchedCount}  •  Deleted: ${b.deletedCount}',
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      color: colors.label,
                    ),
                  ),
                  if (b.lastEditedAt != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      'Last edit: ${DateFormat('dd MMM, hh:mm a').format(b.lastEditedAt!.toLocal())}'
                      '${b.lastEditedByEmail != null ? ' by ${b.lastEditedByEmail}' : ''}',
                      style: TextStyle(
                          fontSize: 11, color: colors.labelSecondary),
                    ),
                  ],
                  const SizedBox(height: 8),
                  Row(
                    mainAxisAlignment: MainAxisAlignment.end,
                    children: [
                      if (onEdit != null && b.availableCount > 0)
                        TextButton.icon(
                          onPressed: () => onEdit!(b),
                          icon: const Icon(LucideIcons.pencil, size: 15),
                          label: const Text('Edit Batch'),
                        ),
                      if (onDelete != null && b.availableCount > 0)
                        TextButton.icon(
                          onPressed: () => onDelete!(b),
                          icon: Icon(LucideIcons.trash2,
                              size: 15, color: colors.danger),
                          label: Text('Soft Delete',
                              style: TextStyle(color: colors.danger)),
                        ),
                      if (onRestore != null && b.deletedCount > 0)
                        TextButton.icon(
                          onPressed: () => onRestore!(b),
                          icon: const Icon(LucideIcons.rotateCcw, size: 15),
                          label: const Text('Restore'),
                        ),
                    ],
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

class _BatchItemsSheet extends StatefulWidget {
  const _BatchItemsSheet({
    required this.service,
    required this.batch,
    required this.onMutated,
  });

  final AdminStockService service;
  final InwardBatchSummaryModel batch;
  final Future<void> Function() onMutated;

  @override
  State<_BatchItemsSheet> createState() => _BatchItemsSheetState();
}

class _BatchItemsSheetState extends State<_BatchItemsSheet> {
  bool _loading = true;
  List<InventoryItemModel> _items = const [];

  @override
  void initState() {
    super.initState();
    _loadItems();
  }

  Future<void> _loadItems() async {
    if (!mounted) return;
    setState(() => _loading = true);
    try {
      final items = await widget.service.fetchBatchItems(widget.batch.batchId);
      if (!mounted) return;
      setState(() {
        _items = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _loading = false);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not load batch items: $e')),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.78,
      maxChildSize: 0.95,
      builder: (ctx, scrollCtrl) => Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Batch Serials (${_items.length})',
                    style: TextStyle(
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      color: colors.label,
                    ),
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(ctx).pop(),
                  icon: const Icon(Icons.close),
                ),
              ],
            ),
          ),
          const Divider(height: 1),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : ListView.separated(
                    controller: scrollCtrl,
                    padding: const EdgeInsets.all(12),
                    itemCount: _items.length,
                    separatorBuilder: (_, __) => const Divider(height: 1),
                    itemBuilder: (_, i) {
                      final item = _items[i];
                      final isAvail = item.status == 'AVAILABLE';
                      final isDeleted = item.status == 'DELETED';
                      return ListTile(
                        title: Text(
                          item.serialRaw,
                          style: serialTextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w700,
                            color: colors.label,
                          ),
                        ),
                        subtitle: Text(
                          '${item.brand} · ${item.wattageOrCapacity} (${item.dcrType}) · ${item.status}',
                          style: TextStyle(
                              fontSize: 12, color: colors.labelSecondary),
                        ),
                        trailing: isAvail
                            ? Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  IconButton(
                                    tooltip: 'Edit item',
                                    icon: const Icon(LucideIcons.pencil,
                                        size: 16),
                                    onPressed: () async {
                                      if (await showItemEditSheet(
                                        context: context,
                                        service: widget.service,
                                        item: item,
                                      )) {
                                        await _loadItems();
                                        await widget.onMutated();
                                      }
                                    },
                                  ),
                                  IconButton(
                                    tooltip: 'Soft delete item',
                                    icon: Icon(LucideIcons.trash2,
                                        size: 16, color: colors.danger),
                                    onPressed: () async {
                                      if (await showSoftDeleteConfirmSheet(
                                        context: context,
                                        service: widget.service,
                                        title: 'Soft Delete Serial?',
                                        summary:
                                            'Serial ${item.serialRaw} will be marked DELETED.',
                                        stockId: item.id,
                                      )) {
                                        await _loadItems();
                                        await widget.onMutated();
                                      }
                                    },
                                  ),
                                ],
                              )
                            : isDeleted && item.id != null
                                ? TextButton(
                                    onPressed: () async {
                                      try {
                                        await widget.service.restoreStock(
                                          stockId: item.id,
                                          reason: 'Restored single item',
                                        );
                                        await _loadItems();
                                        await widget.onMutated();
                                      } catch (e) {
                                        if (!context.mounted) return;
                                        ScaffoldMessenger.of(context)
                                            .showSnackBar(
                                          SnackBar(
                                            content: Text(
                                                'Could not restore item: $e'),
                                          ),
                                        );
                                      }
                                    },
                                    child: const Text('Restore'),
                                  )
                                : null,
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _AuditLogList extends StatelessWidget {
  const _AuditLogList({required this.logs});

  final List<StockAuditLogModel> logs;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    if (logs.isEmpty) {
      return Center(
        child: Text('No edits or soft deletes recorded yet.',
            style: TextStyle(color: colors.labelSecondary)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.all(14),
      itemCount: logs.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (_, index) {
        final log = logs[index];
        final when = log.createdAt != null
            ? DateFormat('dd MMM yyyy, hh:mm a')
                .format(log.createdAt!.toLocal())
            : '';
        return Card(
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Text(
                      log.action,
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        fontSize: 13,
                        color: colors.accentText,
                      ),
                    ),
                    const Spacer(),
                    Text(
                      '${log.affectedCount} item(s)',
                      style: TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                          color: colors.label),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                Text(
                  '$when · ${log.actorEmail ?? 'Admin'}'
                  '${log.serialRaw != null ? ' · ${log.serialRaw}' : ''}',
                  style: TextStyle(fontSize: 12, color: colors.labelSecondary),
                ),
                if (log.reason != null && log.reason!.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text('Reason: ${log.reason}',
                      style: TextStyle(fontSize: 12, color: colors.label)),
                ],
                if (_formatAuditChanges(log.oldValues, log.newValues)
                    case final changes?) ...[
                  const SizedBox(height: 6),
                  Text(
                    changes,
                    style: TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w500,
                      color: colors.label,
                    ),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
  }
}

String? _formatAuditChanges(
  Map<String, dynamic>? oldValues,
  Map<String, dynamic>? newValues,
) {
  if (newValues == null || newValues.isEmpty) return null;
  const labels = {
    'serial_raw': 'Serial',
    'brand': 'Brand',
    'item_type': 'Type',
    'wattage_or_capacity': 'Wattage',
    'dcr_type': 'DCR',
    'supplier_name': 'Supplier',
    'inward_supplier': 'Supplier',
    'challan_no': 'Challan',
    'inward_challan': 'Challan',
    'vehicle_no': 'Vehicle',
    'remarks': 'Remarks',
  };

  final diffs = <String>[];
  for (final entry in newValues.entries) {
    final next = entry.value?.toString().trim();
    final prev = oldValues?[entry.key]?.toString().trim();
    if (prev == next) continue;
    if ((prev == null || prev.isEmpty) && (next == null || next.isEmpty)) {
      continue;
    }
    final label = labels[entry.key] ?? entry.key;
    final fromStr = (prev == null || prev.isEmpty) ? '—' : prev;
    final toStr = (next == null || next.isEmpty) ? '—' : next;
    diffs.add('$label: $fromStr → $toStr');
  }
  if (diffs.isNotEmpty) return diffs.join(' · ');

  final nonEmpty = <String>[];
  for (final entry in newValues.entries) {
    final next = entry.value?.toString().trim();
    if (next == null || next.isEmpty) continue;
    final label = labels[entry.key] ?? entry.key;
    nonEmpty.add('$label: $next');
  }
  return nonEmpty.isEmpty ? null : nonEmpty.join(' · ');
}
