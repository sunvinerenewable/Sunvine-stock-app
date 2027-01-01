import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/data/services/excel_export_service.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_state.dart';
import 'package:sunvine_scanner/features/stock_explorer/models/stock_series_group.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/app_toast.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class StockExplorerScreen extends StatefulWidget {
  const StockExplorerScreen({
    super.key,
    this.dashboardCubit,
    this.initialStatusTab = 0,
  });

  final DashboardCubit? dashboardCubit;
  final int initialStatusTab;

  @override
  State<StockExplorerScreen> createState() => _StockExplorerScreenState();
}

class _StockExplorerScreenState extends State<StockExplorerScreen> {
  // Status Tab: 0 = Available, 1 = Returned (Quarantined/Damaged), 2 = History (Dispatched)
  late int _statusTab = widget.initialStatusTab;
  // Return sub-filter: 'ALL', 'QUARANTINED', 'DAMAGED'
  String _returnFilter = 'ALL';
  bool _exportingReturns = false;
  // Item Type Tab: 0 = Panels, 1 = Inverters
  int _itemTypeTab = 0;

  String? _selectedBrand;
  String? _selectedWattage;
  String? _selectedDcr; // 'ALL', 'DCR', 'NON_DCR'

  final TextEditingController _searchCtrl = TextEditingController();

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.dashboardCubit != null) {
      return BlocProvider<DashboardCubit>.value(
        value: widget.dashboardCubit!,
        child: Builder(builder: (ctx) => _buildScaffold(ctx)),
      );
    }
    return _buildScaffold(context);
  }

  Future<void> _exportReturns(List<InventoryItemModel> items) async {
    if (_exportingReturns || items.isEmpty) return;
    setState(() => _exportingReturns = true);
    try {
      final typeLabel = _itemTypeTab == 0 ? 'Panels' : 'Inverters';
      final filterLabel = '$typeLabel - $_returnFilter';
      final file = await ExcelExportService.generateReturnsExcel(
        items: items,
        filterLabel: filterLabel,
      );
      if (mounted) {
        await ExcelExportService.shareExcelFile(
          file,
          'Sunvine Returns ($filterLabel) · ${items.length} unit(s)',
        );
      }
    } catch (_) {
      if (mounted) {
        AppToast.error(context, 'Could not export returns Excel.');
      }
    } finally {
      if (mounted) {
        setState(() => _exportingReturns = false);
      }
    }
  }

  Widget _buildScaffold(BuildContext context) {
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.bgGrouped,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: colors.bgCell,
        foregroundColor: colors.label,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: const Text(
          'Stock Explorer',
          style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18),
        ),
        actions: [
          IconButton(
            tooltip: 'Refresh',
            icon: const Icon(LucideIcons.refreshCw, size: 18),
            onPressed: () {
              context.read<DashboardCubit>().loadStockSummary();
            },
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        top: false,
        child: BlocBuilder<DashboardCubit, DashboardState>(
        builder: (context, state) {
          if (state is DashboardLoading || state is DashboardInitial) {
            return const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryGreen),
            );
          }

          if (state is DashboardError) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(LucideIcons.alertTriangle, size: 40, color: Colors.amber),
                    const SizedBox(height: 12),
                    Text(
                      state.message,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 16),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryGreen,
                        foregroundColor: Colors.white,
                      ),
                      onPressed: () => context.read<DashboardCubit>().loadStockSummary(),
                      child: const Text('Retry Connection'),
                    ),
                  ],
                ),
              ),
            );
          }

          if (state is! DashboardLoaded) return const SizedBox.shrink();
          final allItems = state.allItems;
          final targetType = _itemTypeTab == 0 ? 'PANEL' : 'INVERTER';
          final bool Function(String status) matchesStatus = switch (_statusTab) {
            1 => (status) => switch (_returnFilter) {
                'QUARANTINED' => status == 'QUARANTINED',
                'DAMAGED' => status == 'DAMAGED',
                _ => status == 'QUARANTINED' || status == 'DAMAGED',
              },
            2 => (status) => status == 'DISPATCHED',
            _ => (status) => status == 'AVAILABLE',
          };

          final returnedBaseCount = allItems
              .where((i) =>
                  i.itemType == targetType &&
                  (i.status == 'QUARANTINED' || i.status == 'DAMAGED'))
              .length;
          final quarantinedTypeCount = allItems
              .where(
                  (i) => i.itemType == targetType && i.status == 'QUARANTINED')
              .length;
          final damagedTypeCount = allItems
              .where((i) => i.itemType == targetType && i.status == 'DAMAGED')
              .length;

          // Available filter dropdown options
          final availableBrands = allItems
              .where((i) => i.itemType == targetType)
              .map((i) => i.brand)
              .toSet()
              .toList()
            ..sort();

          final availableWattages = allItems
              .where((i) => i.itemType == targetType)
              .map((i) => i.wattageOrCapacity)
              .toSet()
              .toList()
            ..sort();

          // Filter items
          final filtered = allItems.where((item) {
            if (item.itemType != targetType) return false;
            if (!matchesStatus(item.status)) return false;

            if (_selectedBrand != null && item.brand != _selectedBrand) {
              return false;
            }

            if (_selectedWattage != null && item.wattageOrCapacity != _selectedWattage) {
              return false;
            }

            if (_itemTypeTab == 0 && _selectedDcr != null) {
              if (item.dcrType != _selectedDcr) return false;
            }

            final q = _searchCtrl.text.trim().toLowerCase();
            if (q.isNotEmpty) {
              final serial = item.serialRaw.toLowerCase();
              final brand = item.brand.toLowerCase();
              final supplier = (item.inwardSupplier ?? '').toLowerCase();
              final challan = (item.inwardChallan ?? '').toLowerCase();
              final party = (item.outwardParty ?? '').toLowerCase();

              if (!serial.contains(q) &&
                  !brand.contains(q) &&
                  !supplier.contains(q) &&
                  !challan.contains(q) &&
                  !party.contains(q)) {
                return false;
              }
            }

            return true;
          }).toList();

          // Group by Inward Lot / Delivery
          final batches = StockSeriesGroup.buildLotGroups(filtered);

          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              // Top Controls Area
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 6, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    // Row 1: Available / Returned / History Segment
                    _PillSegmentBar(
                      firstLabel: 'Available',
                      secondLabel: 'Returned',
                      thirdLabel: 'History',
                      selectedIndex: _statusTab,
                      onChanged: (i) => setState(() => _statusTab = i),
                    ),

                    const SizedBox(height: 10),

                    // Row 2: Panels / Inverters Segment
                    _PillSegmentBar(
                      firstLabel: 'Panels',
                      secondLabel: 'Inverters',
                      selectedIndex: _itemTypeTab,
                      onChanged: (i) => setState(() {
                        _itemTypeTab = i;
                        _selectedBrand = null;
                        _selectedWattage = null;
                      }),
                    ),

                    if (_statusTab == 1) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          ChoiceChip(
                            label: Text('All ($returnedBaseCount)'),
                            selected: _returnFilter == 'ALL',
                            onSelected: (_) =>
                                setState(() => _returnFilter = 'ALL'),
                          ),
                          ChoiceChip(
                            label:
                                Text('Quarantined ($quarantinedTypeCount)'),
                            selected: _returnFilter == 'QUARANTINED',
                            selectedColor: colors.warningTint,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.warning,
                            ),
                            onSelected: (_) =>
                                setState(() => _returnFilter = 'QUARANTINED'),
                          ),
                          ChoiceChip(
                            label: Text('Damaged ($damagedTypeCount)'),
                            selected: _returnFilter == 'DAMAGED',
                            selectedColor: colors.dangerTint,
                            labelStyle: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: colors.danger,
                            ),
                            onSelected: (_) =>
                                setState(() => _returnFilter = 'DAMAGED'),
                          ),
                          OutlinedButton.icon(
                            onPressed: _exportingReturns || filtered.isEmpty
                                ? null
                                : () => _exportReturns(filtered),
                            icon: _exportingReturns
                                ? const SizedBox(
                                    width: 14,
                                    height: 14,
                                    child: CircularProgressIndicator(
                                      strokeWidth: 2,
                                    ),
                                  )
                                : const Icon(Icons.download_outlined, size: 16),
                            label: const Text('Export Returns XLS'),
                            style: OutlinedButton.styleFrom(
                              visualDensity: VisualDensity.compact,
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],

                    const SizedBox(height: 12),

                    // Search Field
                    Container(
                      decoration: BoxDecoration(
                        color: colors.bgSubtle,
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: colors.separator),
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(color: colors.label, fontSize: 14),
                        decoration: InputDecoration(
                          filled: false,
                          hintText: 'Search serial, supplier or challan',
                          hintStyle: TextStyle(
                            fontSize: 14,
                            color: colors.labelSecondary,
                            fontWeight: FontWeight.w400,
                          ),
                          prefixIcon: Icon(
                            LucideIcons.search,
                            size: 18,
                            color: colors.labelSecondary,
                          ),
                          suffixIcon: _searchCtrl.text.isNotEmpty
                              ? IconButton(
                                  icon: const Icon(Icons.clear, size: 16),
                                  onPressed: () {
                                    _searchCtrl.clear();
                                    setState(() {});
                                  },
                                )
                              : const ScannerKeyboardButton(),
                          border: InputBorder.none,
                          contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                        ),
                      ),
                    ),

                    const SizedBox(height: 12),

                    // Filter Dropdowns Row (React / Framer Motion styling via AppDropdown)
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          // Brand Filter
                          AppDropdown<String>(
                            value: _selectedBrand,
                            hint: 'Brand',
                            height: 36,
                            allowClear: true,
                            items: [
                              const AppDropdownItem(value: '', label: 'All Brands'),
                              ...availableBrands.map((b) => AppDropdownItem(value: b, label: b)),
                            ],
                            onChanged: (v) => setState(
                                () => _selectedBrand = (v == null || v.isEmpty) ? null : v),
                          ),
                          const SizedBox(width: 8),

                          // Wattage Filter
                          AppDropdown<String>(
                            value: _selectedWattage,
                            hint: 'Wattage (Wp)',
                            height: 36,
                            allowClear: true,
                            items: [
                              const AppDropdownItem(value: '', label: 'All Wattages'),
                              ...availableWattages.map((w) => AppDropdownItem(value: w, label: w)),
                            ],
                            onChanged: (v) => setState(
                                () => _selectedWattage = (v == null || v.isEmpty) ? null : v),
                          ),
                          const SizedBox(width: 8),

                          // DCR / Non-DCR Filter (Panels only)
                          if (_itemTypeTab == 0) ...[
                            AppDropdown<String>(
                              value: _selectedDcr,
                              hint: 'DCR / Non-DCR',
                              height: 36,
                              allowClear: true,
                              items: const [
                                AppDropdownItem(value: '', label: 'All DCR Types'),
                                AppDropdownItem(value: 'DCR', label: 'DCR Subsidy', hint: 'Govt'),
                                AppDropdownItem(value: 'NON_DCR', label: 'Non-DCR', hint: 'Commercial'),
                              ],
                              onChanged: (v) => setState(
                                  () => _selectedDcr = (v == null || v.isEmpty) ? null : v),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              // Batches Count Summary
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 6),
                child: Row(
                  children: [
                    const Icon(LucideIcons.layers,
                        size: 13, color: Color(0xFF64748B)),
                    const SizedBox(width: 4),
                    Text(
                      '${batches.length} batches',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(horizontal: 6),
                      child: Text('·',
                          style: TextStyle(
                              color: Color(0xFF94A3B8),
                              fontWeight: FontWeight.bold)),
                    ),
                    const Icon(LucideIcons.barcode,
                        size: 13, color: Color(0xFF64748B)),
                    const SizedBox(width: 4),
                    Text(
                      '${filtered.length} serials',
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w600,
                        color: Color(0xFF64748B),
                      ),
                    ),
                  ],
                ),
              ),

              // Batches List
              Expanded(
                child: filtered.isEmpty
                    ? Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Icon(LucideIcons.searchX, size: 40, color: Colors.grey.shade300),
                            const SizedBox(height: 10),
                            Text(
                              'No matching stock found',
                              style: TextStyle(
                                fontSize: 14,
                                fontWeight: FontWeight.w600,
                                color: Colors.grey.shade500,
                              ),
                            ),
                          ],
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: batches.length,
                        separatorBuilder: (_, __) => const SizedBox(height: 14),
                        itemBuilder: (context, i) => _RefinedBatchCard(batch: batches[i]),
                      ),
              ),
            ],
          );
        },
      ),
      ),
    );
  }
}

// -------------------------------------------------------------
// Two-Tone Pill Segment Bar (Sunvine Brand Theme)
// -------------------------------------------------------------
class _PillSegmentBar extends StatelessWidget {
  final String firstLabel;
  final String secondLabel;
  final String? thirdLabel;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _PillSegmentBar({
    required this.firstLabel,
    required this.secondLabel,
    this.thirdLabel,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final labels = <String>[
      firstLabel,
      secondLabel,
      if (thirdLabel != null) thirdLabel!,
    ];
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: colors.bgSubtle,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: colors.separator),
      ),
      child: Row(
        children: [
          for (var i = 0; i < labels.length; i++)
            Expanded(
              child: GestureDetector(
                onTap: () => onChanged(i),
                behavior: HitTestBehavior.opaque,
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 180),
                  decoration: BoxDecoration(
                    color: selectedIndex == i
                        ? AppTheme.primaryGreen
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(11),
                    boxShadow: selectedIndex == i
                        ? [
                            BoxShadow(
                              color: AppTheme.primaryGreen
                                  .withValues(alpha: 0.28),
                              blurRadius: 8,
                              offset: const Offset(0, 2),
                            ),
                          ]
                        : null,
                  ),
                  alignment: Alignment.center,
                  child: Text(
                    labels[i],
                    style: TextStyle(
                      fontSize: 13.5,
                      fontWeight: FontWeight.w700,
                      color: selectedIndex == i
                          ? Colors.white
                          : colors.labelSecondary,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

// -------------------------------------------------------------
// Refined Batch Card with Responsive Serials List & Rich Icons
// -------------------------------------------------------------
class _RefinedBatchCard extends StatelessWidget {
  final StockSeriesGroup batch;
  const _RefinedBatchCard({required this.batch});

  @override
  Widget build(BuildContext context) {
    final isPanel = batch.itemType == 'PANEL';
    final unit = isPanel ? 'panels' : 'inverters';
    final serials = batch.serials;

    final supplier = batch.inwardSupplier?.isNotEmpty == true
        ? batch.inwardSupplier!
        : 'Direct Inward';
    final challan = batch.inwardChallan?.isNotEmpty == true
        ? batch.inwardChallan!
        : 'No Challan';

    final colors = AppColors.of(context);
    return Container(
      decoration: BoxDecoration(
        color: colors.bgCell,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: colors.separator, width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Area (Visual badge + Brand + Specs + Icons)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: colors.bgSubtle,
              border: Border(bottom: BorderSide(color: colors.separator)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Top row: Leading icon + Brand & Specs + Copy button
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    // Product Icon Badge
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: isPanel
                            ? colors.accentTint
                            : colors.warningTint,
                        borderRadius: BorderRadius.circular(10),
                        border: Border.all(
                          color: isPanel
                              ? colors.accentBorder
                              : colors.warningBorder,
                          width: 0.8,
                        ),
                      ),
                      child: Icon(
                        isPanel ? LucideIcons.sun : LucideIcons.zap,
                        size: 19,
                        color: isPanel
                            ? AppTheme.primaryGreen
                            : const Color(0xFFD97706),
                      ),
                    ),
                    const SizedBox(width: 10),
                    // Brand & Specs Badges
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Flexible(
                                child: Text(
                                  batch.brand,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(
                                    fontSize: 14.5,
                                    fontWeight: FontWeight.w800,
                                    color: colors.label,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 6),
                              // Wattage badge
                              Container(
                                padding: const EdgeInsets.symmetric(
                                    horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: colors.bgCell,
                                  borderRadius: BorderRadius.circular(6),
                                  border: Border.all(color: colors.separator),
                                ),
                                child: Text(
                                  batch.wattageOrCapacity,
                                  style: TextStyle(
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    color: colors.label,
                                  ),
                                ),
                              ),
                              const SizedBox(width: 4),
                              // DCR Badge
                              if (isPanel)
                                Container(
                                  padding: const EdgeInsets.symmetric(
                                      horizontal: 6, vertical: 2),
                                  decoration: BoxDecoration(
                                    color: batch.dcrType == 'DCR'
                                        ? const Color(0xFFE8F5E9)
                                        : const Color(0xFFF1F5F9),
                                    borderRadius: BorderRadius.circular(6),
                                    border: Border.all(
                                      color: batch.dcrType == 'DCR'
                                          ? const Color(0xFFA7F3D0)
                                          : const Color(0xFFE2E8F0),
                                    ),
                                  ),
                                  child: Text(
                                    batch.dcrType == 'DCR'
                                        ? 'DCR'
                                        : 'Non-DCR',
                                    style: TextStyle(
                                      fontSize: 10.5,
                                      fontWeight: FontWeight.w700,
                                      color: batch.dcrType == 'DCR'
                                          ? AppTheme.primaryGreen
                                          : const Color(0xFF64748B),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          const SizedBox(height: 3),
                          // Count badge with icon
                          Row(
                            children: [
                              const Icon(LucideIcons.boxes,
                                  size: 12, color: Color(0xFF64748B)),
                              const SizedBox(width: 4),
                              Text(
                                '${batch.count} $unit',
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF475569),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                    // Copy button
                    Material(
                      color: Colors.transparent,
                      child: InkWell(
                        borderRadius: BorderRadius.circular(8),
                        onTap: () {
                          Clipboard.setData(
                              ClipboardData(text: serials.join('\n')));
                          AppToast.success(context,
                              'Copied ${serials.length} serials to clipboard');
                        },
                        child: Container(
                          padding: const EdgeInsets.all(7),
                          decoration: BoxDecoration(
                            color: colors.bgCell,
                            borderRadius: BorderRadius.circular(8),
                            border: Border.all(color: colors.separator),
                          ),
                          child: Icon(LucideIcons.copy,
                              size: 15, color: colors.labelSecondary),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Metadata row with icons (Supplier, Date, Challan)
                Wrap(
                  spacing: 12,
                  runSpacing: 4,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    // Supplier Icon + Text
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.truck,
                            size: 12, color: Color(0xFF64748B)),
                        const SizedBox(width: 4),
                        Text(
                          supplier,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    // Inward Date Icon + Text
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.calendar,
                            size: 12, color: Color(0xFF64748B)),
                        const SizedBox(width: 4),
                        Text(
                          batch.inwardDate,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                    // Challan Icon + Text
                    Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Icon(LucideIcons.fileText,
                            size: 12, color: Color(0xFF64748B)),
                        const SizedBox(width: 4),
                        Text(
                          challan,
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
                // Dispatched Info (if Outward)
                if (batch.outwardParty != null &&
                    batch.outwardParty!.isNotEmpty) ...[
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      const Icon(LucideIcons.send,
                          size: 12, color: Color(0xFFD97706)),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          'Dispatched to: ${batch.outwardParty!} (${batch.outwardDate ?? ''})',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w700,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),

          // Responsive Serials List: 1 Column on mobile so serials NEVER cut off!
          LayoutBuilder(
            builder: (context, constraints) {
              final isWide = constraints.maxWidth >= 540;
              final columnCount = isWide ? 2 : 1;
              final rowCount = (serials.length / columnCount).ceil();

              Widget serialCell(String serial) {
                return Material(
                  color: Colors.transparent,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () {
                      Clipboard.setData(ClipboardData(text: serial));
                      AppToast.success(context, 'Copied $serial');
                    },
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                          horizontal: 8, vertical: 6),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(4),
                            decoration: BoxDecoration(
                              color: colors.bgSubtle,
                              borderRadius: BorderRadius.circular(6),
                            ),
                            child: Icon(LucideIcons.barcode,
                                size: 14, color: colors.labelSecondary),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              serial,
                              style: TextStyle(
                                fontFamily: 'monospace',
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                                letterSpacing: 0.3,
                                color: colors.label,
                              ),
                            ),
                          ),
                          Icon(LucideIcons.copy,
                              size: 13, color: colors.labelSecondary),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return ListView.separated(
                shrinkWrap: true,
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.symmetric(vertical: 4),
                itemCount: rowCount,
                separatorBuilder: (_, __) =>
                    Divider(height: 1, color: colors.separator),
                itemBuilder: (context, rowIndex) {
                  final leftIndex = rowIndex * columnCount;
                  final rightIndex = leftIndex + 1;

                  final leftSerial = serials[leftIndex];
                  final rightSerial = isWide && rightIndex < serials.length
                      ? serials[rightIndex]
                      : null;

                  return Padding(
                    padding: const EdgeInsets.symmetric(
                        horizontal: 10, vertical: 2),
                    child: isWide
                        ? Row(
                            children: [
                              Expanded(child: serialCell(leftSerial)),
                              const SizedBox(width: 12),
                              Expanded(
                                child: rightSerial != null
                                    ? serialCell(rightSerial)
                                    : const SizedBox.shrink(),
                              ),
                            ],
                          )
                        : serialCell(leftSerial),
                  );
                },
              );
            },
          ),
        ],
      ),
    );
  }
}
