import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_state.dart';
import 'package:sunvine_scanner/features/stock_explorer/models/stock_series_group.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

class StockExplorerScreen extends StatefulWidget {
  const StockExplorerScreen({super.key, this.dashboardCubit});

  final DashboardCubit? dashboardCubit;

  @override
  State<StockExplorerScreen> createState() => _StockExplorerScreenState();
}

class _StockExplorerScreenState extends State<StockExplorerScreen> {
  // Status Tab: 0 = Available, 1 = History (Dispatched)
  int _statusTab = 0;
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

  Widget _buildScaffold(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        elevation: 0,
        backgroundColor: Colors.white,
        foregroundColor: const Color(0xFF0F172A),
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
      body: BlocBuilder<DashboardCubit, DashboardState>(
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

          final allItems = (state as DashboardLoaded).allItems;
          final targetType = _itemTypeTab == 0 ? 'PANEL' : 'INVERTER';
          final targetStatus = _statusTab == 0 ? 'AVAILABLE' : 'DISPATCHED';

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
            if (item.status != targetStatus) return false;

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
                    // Row 1: Available / History Segment
                    _PillSegmentBar(
                      firstLabel: 'Available',
                      secondLabel: 'History',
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

                    const SizedBox(height: 12),

                    // Search Field
                    Container(
                      decoration: BoxDecoration(
                        color: const Color(0xFFF6F8F5),
                        borderRadius: BorderRadius.circular(14),
                      ),
                      child: TextField(
                        controller: _searchCtrl,
                        onChanged: (_) => setState(() {}),
                        decoration: InputDecoration(
                          hintText: 'Search serial, supplier or challan',
                          hintStyle: TextStyle(
                            fontSize: 14,
                            color: Colors.grey.shade500,
                            fontWeight: FontWeight.w400,
                          ),
                          prefixIcon: Icon(
                            LucideIcons.search,
                            size: 18,
                            color: Colors.grey.shade600,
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
                              ...availableWattages.map((w) => AppDropdownItem(value: w, label: '$w Wp')),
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
                child: Text(
                  '${batches.length} batches · ${filtered.length} serials',
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: Color(0xFF64748B),
                  ),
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
    );
  }
}

// -------------------------------------------------------------
// Two-Tone Pill Segment Bar (Sunvine Brand Theme)
// -------------------------------------------------------------
class _PillSegmentBar extends StatelessWidget {
  final String firstLabel;
  final String secondLabel;
  final int selectedIndex;
  final ValueChanged<int> onChanged;

  const _PillSegmentBar({
    required this.firstLabel,
    required this.secondLabel,
    required this.selectedIndex,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 44,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: const Color(0xFFF1F5F9),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE2E8F0)),
      ),
      child: Row(
        children: [
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(0),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                decoration: BoxDecoration(
                  color: selectedIndex == 0
                      ? AppTheme.primaryGreen
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: selectedIndex == 0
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
                  firstLabel,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selectedIndex == 0
                        ? Colors.white
                        : AppTheme.textMuted,
                  ),
                ),
              ),
            ),
          ),
          Expanded(
            child: GestureDetector(
              onTap: () => onChanged(1),
              behavior: HitTestBehavior.opaque,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 180),
                decoration: BoxDecoration(
                  color: selectedIndex == 1
                      ? AppTheme.primaryGreen
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(11),
                  boxShadow: selectedIndex == 1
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
                  secondLabel,
                  style: TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w700,
                    color: selectedIndex == 1
                        ? Colors.white
                        : AppTheme.textMuted,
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
// Refined Batch Card with 2-Column Serials Grid
// -------------------------------------------------------------
class _RefinedBatchCard extends StatelessWidget {
  final StockSeriesGroup batch;
  const _RefinedBatchCard({required this.batch});

  @override
  Widget build(BuildContext context) {
    final unit = batch.itemType == 'PANEL' ? 'panels' : 'inverters';
    final serials = batch.serials;
    final rowCount = (serials.length / 2).ceil();

    final supplier = batch.inwardSupplier?.isNotEmpty == true ? batch.inwardSupplier! : 'Direct Inward';
    final challan = batch.inwardChallan?.isNotEmpty == true ? 'Challan ${batch.inwardChallan}' : 'Challan not recorded';
    final inwardSubtext = '$supplier · ${batch.inwardDate} · $challan';

    return Container(
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFE2E8F0), width: 1.2),
      ),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header Pill Area (Clean Sunvine surfaceLight)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
            decoration: const BoxDecoration(
              color: Color(0xFFF8FAFC),
              borderRadius: BorderRadius.vertical(top: Radius.circular(15)),
            ),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        '${batch.brand} · ${batch.wattageOrCapacity} · ${batch.dcrType == 'DCR' ? 'DCR' : 'Non-DCR'} · ${batch.count} $unit',
                        style: const TextStyle(
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                          color: Color(0xFF1E293B),
                        ),
                      ),
                      const SizedBox(height: 3),
                      Text(
                        inwardSubtext,
                        style: const TextStyle(
                          fontSize: 12,
                          color: Color(0xFF64748B),
                        ),
                      ),
                      if (batch.outwardParty != null && batch.outwardParty!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          'Dispatched to: ${batch.outwardParty!} (${batch.outwardDate ?? ''})',
                          style: const TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFFD97706),
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'Copy all ${batch.count} serials',
                  icon: const Icon(LucideIcons.copy, size: 16, color: Color(0xFF64748B)),
                  onPressed: () {
                    Clipboard.setData(ClipboardData(text: serials.join('\n')));
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text('Copied ${serials.length} serials to clipboard.'),
                        duration: const Duration(seconds: 1),
                      ),
                    );
                  },
                ),
              ],
            ),
          ),

          // 2-Column Serials Grid
          ListView.separated(
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            padding: const EdgeInsets.symmetric(vertical: 6),
            itemCount: rowCount,
            separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFFF1F5F9)),
            itemBuilder: (context, rowIndex) {
              final leftIndex = rowIndex * 2;
              final rightIndex = leftIndex + 1;

              final leftSerial = serials[leftIndex];
              final rightSerial = rightIndex < serials.length ? serials[rightIndex] : null;

              return Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                child: Row(
                  children: [
                    // Left Serial
                    Expanded(
                      child: InkWell(
                        onTap: () {
                          Clipboard.setData(ClipboardData(text: leftSerial));
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Copied $leftSerial'),
                              duration: const Duration(seconds: 1),
                            ),
                          );
                        },
                        child: Text(
                          leftSerial,
                          style: const TextStyle(
                            fontFamily: 'monospace',
                            fontSize: 13,
                            fontWeight: FontWeight.w600,
                            color: Color(0xFF334155),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    // Right Serial (if exists)
                    Expanded(
                      child: rightSerial != null
                          ? InkWell(
                              onTap: () {
                                Clipboard.setData(ClipboardData(text: rightSerial));
                                ScaffoldMessenger.of(context).showSnackBar(
                                  SnackBar(
                                    content: Text('Copied $rightSerial'),
                                    duration: const Duration(seconds: 1),
                                  ),
                                );
                              },
                              child: Text(
                                rightSerial,
                                style: const TextStyle(
                                  fontFamily: 'monospace',
                                  fontSize: 13,
                                  fontWeight: FontWeight.w600,
                                  color: Color(0xFF334155),
                                ),
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ),
              );
            },
          ),
        ],
      ),
    );
  }
}
