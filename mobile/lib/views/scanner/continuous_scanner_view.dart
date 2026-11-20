import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import '../../../config/theme.dart';
import '../../../blocs/scanner/continuous_scanner_cubit.dart';
import '../../../blocs/scanner/continuous_scanner_state.dart';
import '../../../blocs/party/party_cubit.dart';
import '../../../blocs/party/party_state.dart';
import '../../../models/party_model.dart';
import '../../../services/supabase_service.dart';
import '../../../services/brand_service.dart';
import '../../../models/brand_model.dart';
import 'camera_scan_page.dart';
import 'widgets/staging_tray_list.dart';
import 'modals/outward_merge_dialog.dart';
import 'modals/inward_batch_summary_sheet.dart';
import 'modals/outward_dispatch_summary_sheet.dart';
import '../widgets/physical_keyboard_fallback.dart';

class ContinuousScannerView extends StatefulWidget {
  const ContinuousScannerView({super.key, required this.active});

  final bool active;

  @override
  State<ContinuousScannerView> createState() => _ContinuousScannerViewState();
}

class _ContinuousScannerViewState extends State<ContinuousScannerView>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  // Camera controller removed — camera lives in CameraScanPage now.

  final TextEditingController _manualInputCtrl = TextEditingController();
  final _challanCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  final _customerCtrl = TextEditingController();
  Future<List<PartyModel>>? _suppliers;
  Future<List<BrandModel>>? _brandsFuture;

  @override
  void didUpdateWidget(ContinuousScannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) {
      context.read<ContinuousScannerCubit>().clearAlert();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {}

  @override
  void initState() {
    super.initState();
    final draft = context.read<ContinuousScannerCubit>().state;
    _challanCtrl.text = draft.challanNo;
    _vehicleCtrl.text = draft.vehicleNo;
    _customerCtrl.text = draft.customerName;
    WidgetsBinding.instance.addObserver(this);
    if (draft.scanMode == ScanMode.outward) _loadCustomers();
  }

  void _loadCustomers() {
    final parties = context.read<PartyCubit>();
    if (parties.state is PartyLoaded || parties.state is PartyLoading) return;
    parties.loadParties('CUSTOMER');
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _manualInputCtrl.dispose();
    _challanCtrl.dispose();
    _vehicleCtrl.dispose();
    _customerCtrl.dispose();
    super.dispose();
  }

  void _openCamera(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider.value(
          value: context.read<ContinuousScannerCubit>(),
          child: const CameraScanPage(),
        ),
        fullscreenDialog: true,
      ),
    );
  }

  @override
  bool get wantKeepAlive => true;

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return BlocConsumer<ContinuousScannerCubit, ContinuousScannerState>(
      buildWhen: (previous, next) =>
          previous.scanMode != next.scanMode ||
          previous.inwardSubBatch != next.inwardSubBatch ||
          previous.brand != next.brand ||
          previous.wattageOrCap != next.wattageOrCap ||
          previous.supplierName != next.supplierName ||
          previous.customerName != next.customerName ||
          previous.palletCapacity != next.palletCapacity ||
          !identical(previous.stagingItems, next.stagingItems) ||
          previous.lastAlert != next.lastAlert ||
          previous.isSaving != next.isSaving ||
          previous.isReading != next.isReading ||
          previous.showMergeDialog != next.showMergeDialog,
      listenWhen: (previous, next) =>
          (previous.scanMode != next.scanMode &&
              next.scanMode == ScanMode.outward) ||
          (!previous.showMergeDialog && next.showMergeDialog) ||
          (!previous.showInwardSummaryModal && next.showInwardSummaryModal) ||
          (!previous.showOutwardSummaryModal && next.showOutwardSummaryModal) ||
          (previous.lastAlert != next.lastAlert && next.lastAlert != null) ||
          (previous.challanNo.isNotEmpty && next.challanNo.isEmpty) ||
          (previous.vehicleNo.isNotEmpty && next.vehicleNo.isEmpty) ||
          (previous.customerName.isNotEmpty && next.customerName.isEmpty),
      listener: (context, state) async {
        if (state.scanMode == ScanMode.outward) _loadCustomers();
        if (state.challanNo.isEmpty) _challanCtrl.clear();
        if (state.vehicleNo.isEmpty) _vehicleCtrl.clear();
        if (state.customerName.isEmpty) _customerCtrl.clear();

        if (state.showMergeDialog) {
          final cubit = context.read<ContinuousScannerCubit>();
          final merge = await showDialog<bool>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => OutwardMergeDialog(
              partyName: state.customerName,
              existingSessions: state.existingTodayDispatches,
              newItemsCount: state.stagingItems.length,
              onMergeSelected: () => Navigator.of(dialogContext).pop(true),
              onSeparateSelected: () => Navigator.of(dialogContext).pop(false),
              onDismiss: () => Navigator.of(dialogContext).pop(),
            ),
          );
          if (cubit.isClosed) return;
          if (merge == null) {
            cubit.dismissMergeDialog();
          } else {
            await cubit.executeOutwardSave(mergeWithPrevious: merge);
          }
          return;
        }

        if (state.showInwardSummaryModal) {
          final cubit = context.read<ContinuousScannerCubit>();
          final panels = state.stagingItems
              .where((i) => (i['itemType'] ?? 'PANEL') == 'PANEL')
              .length;
          final inverters = state.stagingItems
              .where((i) => (i['itemType'] ?? 'PANEL') == 'INVERTER')
              .length;

          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => InwardBatchSummarySheet(
              batchCode: state.inwardBatchCode,
              supplierName: state.supplierName,
              brand: state.brand,
              productType: state.productType,
              dcrType: state.dcrType,
              challanNo: state.challanNo,
              vehicleNo: state.vehicleNo,
              totalCount: state.stagingItems.length,
              panelCount: panels,
              inverterCount: inverters,
              isSaving: state.isSaving,
              onConfirm: (
                  {required bool exportExcel, required String remarks}) async {
                Navigator.of(dialogContext).pop();
                await cubit.confirmAndSaveInwardBatch(
                  exportExcel: exportExcel,
                  remarks: remarks,
                );
              },
              onDismiss: () {
                Navigator.of(dialogContext).pop();
                cubit.closeInwardSummaryModal();
              },
            ),
          );
        }

        if (state.showOutwardSummaryModal) {
          final cubit = context.read<ContinuousScannerCubit>();
          await showDialog<void>(
            context: context,
            barrierDismissible: false,
            builder: (dialogContext) => OutwardDispatchSummarySheet(
              dispatchCode: state.outwardDispatchCode,
              customerName: state.customerName,
              challanNo: state.challanNo,
              vehicleNo: state.vehicleNo,
              totalCount: state.stagingItems.length,
              panelCount: state.panelCount,
              inverterCount: state.inverterCount,
              existingTodayDispatches: state.existingTodayDispatches,
              isSaving: state.isSaving,
              onConfirm: ({
                required String customerName,
                required bool exportExcel,
                required bool mergeWithPrevious,
                required String remarks,
              }) async {
                Navigator.of(dialogContext).pop();
                await cubit.confirmAndExecuteOutwardDispatch(
                  customerName: customerName,
                  exportExcel: exportExcel,
                  mergeWithPrevious: mergeWithPrevious,
                  remarks: remarks,
                );
              },
              onDismiss: () {
                Navigator.of(dialogContext).pop();
                cubit.closeOutwardSummaryModal();
              },
            ),
          );
        }
      },
      builder: (context, state) {
        final cubit = context.read<ContinuousScannerCubit>();
        final batchLocked = state.isSaving || state.showMergeDialog;

        return SingleChildScrollView(
          padding: const EdgeInsets.only(
            top: 12,
            left: 16,
            right: 16,
            bottom: 110,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Mode Switcher (Inward vs Outward) - styled identically to BottomNavDock with sliding pill
              LayoutBuilder(
                builder: (context, constraints) {
                  final isCompact = constraints.maxWidth < 390;
                  final inwardLabel =
                      isCompact ? 'Inward Stock' : 'Inward (Purchase Stock)';
                  final outwardLabel =
                      isCompact ? 'Outward Sale' : 'Outward (Party Sale)';
                  final isOutward = state.scanMode == ScanMode.outward;

                  return Container(
                    height: 46,
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(34),
                      border: Border.all(
                        color: Colors.black.withValues(alpha: 0.12),
                        width: 1.5,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withValues(alpha: 0.08),
                          blurRadius: 20,
                          offset: const Offset(0, 8),
                        ),
                        BoxShadow(
                          color: AppTheme.primaryGreen.withValues(alpha: 0.05),
                          blurRadius: 10,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: LayoutBuilder(
                      builder: (context, innerConstraints) {
                        final totalWidth = innerConstraints.maxWidth;
                        final pillWidth = totalWidth / 2;
                        return Stack(
                          children: [
                            // Smooth sliding active pill matching SlidingTabs
                            AnimatedPositioned(
                              left: isOutward ? pillWidth : 0,
                              top: 0,
                              bottom: 0,
                              width: pillWidth,
                              duration: const Duration(milliseconds: 250),
                              curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                              child: Container(
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryGreen,
                                  borderRadius: BorderRadius.circular(26),
                                  border: Border.all(
                                    color: AppTheme.darkGreen,
                                    width: 1.2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: AppTheme.primaryGreen
                                          .withValues(alpha: 0.38),
                                      blurRadius: 10,
                                      offset: const Offset(0, 3),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                            // Foreground mode buttons
                            Row(
                              children: [
                                Expanded(
                                  child: _ModeSwitchButton(
                                    label: inwardLabel,
                                    icon: LucideIcons.arrowDownLeft,
                                    isSelected: !isOutward,
                                    onTap: () =>
                                        cubit.setScanMode(ScanMode.inward),
                                  ),
                                ),
                                Expanded(
                                  child: _ModeSwitchButton(
                                    label: outwardLabel,
                                    icon: LucideIcons.arrowUpRight,
                                    isSelected: isOutward,
                                    onTap: () =>
                                        cubit.setScanMode(ScanMode.outward),
                                  ),
                                ),
                              ],
                            ),
                          ],
                        );
                      },
                    ),
                  );
                },
              ),

              const SizedBox(height: 14),

              // Configuration Card with smooth animated transition
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                switchInCurve: Curves.easeOutCubic,
                switchOutCurve: Curves.easeInCubic,
                transitionBuilder: (child, animation) {
                  return FadeTransition(
                    opacity: animation,
                    child: SlideTransition(
                      position: Tween<Offset>(
                        begin: const Offset(0, 0.04),
                        end: Offset.zero,
                      ).animate(animation),
                      child: child,
                    ),
                  );
                },
                child: KeyedSubtree(
                  key: ValueKey(state.scanMode),
                  child: state.scanMode == ScanMode.inward
                      ? _buildInwardConfig(state, cubit)
                      : _buildOutwardConfig(state, cubit),
                ),
              ),

              const SizedBox(height: 14),

              // Concept B: Dedicated Full-Screen Camera Launcher
              _buildCameraLauncher(context, state, batchLocked),

              const SizedBox(height: 12),

              // Instant Alert Toast
              if (state.lastAlert != null) ...[
                _buildAlertBanner(cubit, state.lastAlert!),
                const SizedBox(height: 10),
              ],

              // Manual Input Box (or Gun Barcode Field)
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _manualInputCtrl,
                      enabled: !batchLocked,
                      style: const TextStyle(
                        fontFamily: 'monospace',
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                      textCapitalization: TextCapitalization.characters,
                      decoration: InputDecoration(
                        suffixIcon: const ScannerKeyboardButton(),
                        suffixIconConstraints: const BoxConstraints(),
                        hintText: 'Manual serial or Bluetooth Gun scan...',
                        hintStyle: const TextStyle(fontSize: 11),
                        filled: true,
                        fillColor: Colors.white,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 14, vertical: 12),
                        border: OutlineInputBorder(
                          borderRadius: BorderRadius.circular(14),
                          borderSide:
                              const BorderSide(color: AppTheme.cardBorder),
                        ),
                      ),
                      onSubmitted: (val) {
                        if (val.trim().isNotEmpty) {
                          cubit.processBarcode(val);
                          _manualInputCtrl.clear();
                        }
                      },
                    ),
                  ),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.textDark,
                      foregroundColor: Colors.white,
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(14),
                      ),
                      padding: const EdgeInsets.symmetric(
                          horizontal: 16, vertical: 14),
                    ),
                    onPressed: batchLocked
                        ? null
                        : () {
                            final val = _manualInputCtrl.text;
                            if (val.trim().isNotEmpty) {
                              cubit.processBarcode(val);
                              _manualInputCtrl.clear();
                            }
                          },
                    child: const Icon(LucideIcons.plus, size: 18),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Live Staging Tray Badges
              Container(
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.cardBorder),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: (state.scanMode == ScanMode.inward
                                      ? Colors.blue.shade700
                                      : AppTheme.primaryGreen)
                                  .withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(8),
                            ),
                            child: Icon(
                              LucideIcons.boxes,
                              size: 15,
                              color: state.scanMode == ScanMode.inward
                                  ? Colors.blue.shade700
                                  : AppTheme.primaryGreen,
                            ),
                          ),
                          const SizedBox(width: 6),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Text(
                                  '${state.stagingItems.length}',
                                  style: const TextStyle(
                                    fontSize: 15,
                                    fontWeight: FontWeight.w800,
                                    color: AppTheme.textDark,
                                    height: 1.1,
                                  ),
                                ),
                                Text(
                                  state.scanMode == ScanMode.inward
                                      ? 'Total Inward'
                                      : 'Total Outward',
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                  style: const TextStyle(
                                    fontSize: 9.5,
                                    fontWeight: FontWeight.w600,
                                    color: AppTheme.textMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    Container(
                        height: 20, width: 1, color: Colors.grey.shade200),
                    const SizedBox(width: 6),
                    _buildCountPill(
                      label: 'Panels',
                      count: state.panelCount,
                      icon: LucideIcons.sunMedium,
                      color: Colors.amber.shade800,
                    ),
                    const SizedBox(width: 5),
                    _buildCountPill(
                      label: 'Inverters',
                      count: state.inverterCount,
                      icon: LucideIcons.zap,
                      color: Colors.deepPurple.shade700,
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Staging Tray List
              StagingTrayList(
                items: state.stagingItems,
                onRemoveItem: cubit.removeItem,
                onClearAll: cubit.clearStaging,
              ),

              const SizedBox(height: 16),

              // Save Action Button
              SizedBox(
                width: double.infinity,
                height: 52,
                child: ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: state.scanMode == ScanMode.inward
                        ? Colors.blue.shade700
                        : AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(16),
                    ),
                    elevation: 3,
                  ),
                  onPressed: batchLocked ||
                          state.isReading ||
                          state.stagingItems.isEmpty
                      ? null
                      : state.scanMode == ScanMode.inward
                          ? cubit.saveInwardBatch
                          : cubit.beginOutwardSave,
                  icon: state.isSaving
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                              color: Colors.white, strokeWidth: 2),
                        )
                      : const Icon(LucideIcons.save, size: 20),
                  label: Text(
                    state.scanMode == ScanMode.inward
                        ? 'Save Inward Batch (${state.stagingItems.length} Items) to Supabase'
                        : 'Save & Complete Dispatch (${state.stagingItems.length} Items)',
                    style: const TextStyle(
                        fontSize: 13, fontWeight: FontWeight.w800),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildCameraLauncher(
      BuildContext context, ContinuousScannerState state, bool batchLocked) {
    final isOutward = state.scanMode == ScanMode.outward;
    final primaryColor =
        isOutward ? AppTheme.primaryGreen : Colors.blue.shade700;

    return Container(
      width: double.infinity,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.cardBorder),
        boxShadow: [
          BoxShadow(
            color: primaryColor.withValues(alpha: 0.08),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      padding: const EdgeInsets.all(14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: primaryColor,
              foregroundColor: Colors.white,
              elevation: 2,
              minimumSize: const Size.fromHeight(52),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(14),
              ),
            ),
            onPressed: batchLocked ? null : () => _openCamera(context),
            icon: const Icon(LucideIcons.camera, size: 20),
            label: const Text(
              'Open Camera Scanner',
              style: TextStyle(
                fontSize: 14,
                fontWeight: FontWeight.w800,
                letterSpacing: 0.3,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: const [
              Icon(LucideIcons.scanLine,
                  size: 13, color: AppTheme.textMuted),
              SizedBox(width: 5),
              Text(
                'Full-screen continuous viewfinder with instant feedback',
                style: TextStyle(
                  fontSize: 10.5,
                  color: AppTheme.textMuted,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  void _showAddBrandDialog(
      BuildContext context, ContinuousScannerCubit cubit, String currentType) {
    final nameCtrl = TextEditingController();
    final capCtrl =
        TextEditingController(text: currentType == 'INVERTER' ? '5kW' : '550W');
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        scrollable: true,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: const Text('Add Brand',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800)),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: nameCtrl,
              autofocus: true,
              textCapitalization: TextCapitalization.words,
              decoration: const InputDecoration(
                suffixIcon: ScannerKeyboardButton(),
                suffixIconConstraints: BoxConstraints(),
                labelText: 'Brand Name',
                hintText: 'e.g. Waaree energies',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: capCtrl,
              decoration: InputDecoration(
                suffixIcon: const ScannerKeyboardButton(),
                suffixIconConstraints: const BoxConstraints(),
                labelText: currentType == 'INVERTER' ? 'Capacity' : 'Wattage',
                hintText: currentType == 'INVERTER' ? 'e.g. 5kW' : 'e.g. 550W',
                isDense: true,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryGreen,
              foregroundColor: Colors.white,
            ),
            onPressed: () async {
              final name = nameCtrl.text.trim();
              if (name.isNotEmpty) {
                final created = await BrandService().addBrand(
                  name: name,
                  productType: currentType,
                  defaultCapacity: capCtrl.text.trim(),
                );
                cubit.setBrand(created.name);
                if (ctx.mounted) Navigator.pop(ctx);
                setState(() {
                  _brandsFuture =
                      BrandService().getBrands(productType: currentType);
                });
              }
            },
            child: const Text('Add'),
          ),
        ],
      ),
    );
  }

  Widget _buildInwardConfig(
      ContinuousScannerState state, ContinuousScannerCubit cubit) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'INWARD SUB-BATCH TYPE',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppTheme.textMuted),
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) {
              const options = [
                (InwardSubBatch.dcrPallet, 'DCR Pallet', 'Subsidy Approved'),
                (InwardSubBatch.nonDcrPallet, 'Non-DCR Pallet', 'Commercial'),
                (InwardSubBatch.inverter, 'Inverter Batch', 'Inverters'),
              ];
              final cards = [
                for (final (type, title, subtitle) in options)
                  _SubBatchPill(
                    title: title,
                    subtitle: subtitle,
                    isSelected: state.inwardSubBatch == type,
                    onTap: () {
                      final previousProduct = cubit.state.productType;
                      cubit.setInwardSubBatch(type);
                      final product = cubit.state.productType;
                      if (product != previousProduct) {
                        setState(() {
                          _brandsFuture =
                              BrandService().getBrands(productType: product);
                        });
                      }
                    },
                  ),
              ];

              final textScale = MediaQuery.textScalerOf(context).scale(11) / 11;
              if (constraints.maxWidth < 264 * textScale) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(height: 8),
                      cards[i],
                    ],
                  ],
                );
              }

              return IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < cards.length; i++) ...[
                      if (i > 0) const SizedBox(width: 8),
                      Expanded(child: cards[i]),
                    ],
                  ],
                ),
              );
            },
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              // Dynamic Brand selector with Add Brand button
              Expanded(
                flex: 3,
                child: FutureBuilder<List<BrandModel>>(
                  future: _brandsFuture ??=
                      BrandService().getBrands(productType: state.productType),
                  builder: (context, snapshot) {
                    final brandList =
                        snapshot.data ?? BrandService.defaultBrands;
                    final names = brandList.map((b) => b.name).toSet();
                    if (state.brand.isNotEmpty) names.add(state.brand);
                    final currentBrand =
                        names.contains(state.brand) ? state.brand : names.first;

                    return Row(
                      children: [
                        Expanded(
                          child: DropdownButtonFormField<String>(
                            key: ValueKey('${state.productType}_$currentBrand'),
                            initialValue: currentBrand,
                            isExpanded: true,
                            decoration: const InputDecoration(
                              labelText: 'Brand',
                              isDense: true,
                              contentPadding: EdgeInsets.symmetric(
                                  horizontal: 10, vertical: 8),
                              border: OutlineInputBorder(),
                            ),
                            items: names
                                .map((b) => DropdownMenuItem(
                                    value: b,
                                    child: Text(b,
                                        style: const TextStyle(fontSize: 12),
                                        overflow: TextOverflow.ellipsis)))
                                .toList(),
                            onChanged: state.isSaving || state.isReading
                                ? null
                                : (v) {
                                    if (v != null) cubit.setBrand(v);
                                  },
                          ),
                        ),
                        const SizedBox(width: 4),
                        IconButton(
                          icon: const Icon(LucideIcons.plusCircle, size: 18),
                          tooltip: 'Add Brand',
                          padding: EdgeInsets.zero,
                          constraints:
                              const BoxConstraints(minWidth: 28, minHeight: 28),
                          color: AppTheme.primaryGreen,
                          onPressed: () => _showAddBrandDialog(
                              context, cubit, state.productType),
                        ),
                      ],
                    );
                  },
                ),
              ),
              const SizedBox(width: 8),
              // Wattage or Capacity Selector
              Expanded(
                flex: 2,
                child: Builder(
                  builder: (context) {
                    final wattageItems = state.productType == 'INVERTER'
                        ? ['3kW', '5kW', '8kW', '10kW', '15kW', '20kW']
                        : ['540W', '545W', '550W', '580W', '600W'];
                    final items = <String>{
                      ...wattageItems,
                      if (state.wattageOrCap.isNotEmpty) state.wattageOrCap,
                    }.toList();
                    final currentWattage = items.contains(state.wattageOrCap)
                        ? state.wattageOrCap
                        : items.first;

                    return DropdownButtonFormField<String>(
                      key: ValueKey('${state.productType}_$currentWattage'),
                      initialValue: currentWattage,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: state.productType == 'INVERTER'
                            ? 'Capacity'
                            : 'Watt Pick',
                        isDense: true,
                        contentPadding: const EdgeInsets.symmetric(
                            horizontal: 10, vertical: 8),
                        border: const OutlineInputBorder(),
                      ),
                      items: items
                          .map((w) => DropdownMenuItem(
                              value: w,
                              child: Text(w,
                                  style: const TextStyle(fontSize: 12))))
                          .toList(),
                      onChanged: state.isSaving || state.isReading
                          ? null
                          : (v) {
                              if (v != null) cubit.setWattageOrCap(v);
                            },
                    );
                  },
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          // Supplier Selector
          FutureBuilder<List<PartyModel>>(
            future: _suppliers ??=
                context.read<SupabaseService>().getParties('SUPPLIER'),
            builder: (context, snapshot) {
              if (snapshot.hasError) {
                return TextButton(
                  onPressed: () => setState(() {
                    _suppliers =
                        context.read<SupabaseService>().getParties('SUPPLIER');
                  }),
                  child: const Text('Could not load suppliers. Retry'),
                );
              }
              final names = snapshot.data?.map((party) => party.name).toSet() ??
                  <String>{};
              return DropdownButtonFormField<String>(
                initialValue: names.contains(state.supplierName)
                    ? state.supplierName
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'Supplier Name',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(),
                ),
                hint: const Text('Select Supplier (Optional)',
                    style: TextStyle(fontSize: 12)),
                items: [
                  for (final name in names)
                    DropdownMenuItem(
                        value: name,
                        child:
                            Text(name, style: const TextStyle(fontSize: 12))),
                ],
                onChanged: state.isSaving || names.isEmpty
                    ? null
                    : (name) {
                        if (name != null) cubit.setSupplierName(name);
                      },
              );
            },
          ),
          const SizedBox(height: 10),
          // Challan / PO No & Vehicle No side-by-side
          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _challanCtrl,
                  enabled: !state.isSaving && !state.showMergeDialog,
                  onChanged: cubit.setChallanNo,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    suffixIcon: ScannerKeyboardButton(),
                    suffixIconConstraints: BoxConstraints(),
                    labelText: 'Inward Challan / PO No.',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _vehicleCtrl,
                  enabled: !state.isSaving && !state.showMergeDialog,
                  onChanged: cubit.setVehicleNo,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    suffixIcon: ScannerKeyboardButton(),
                    suffixIconConstraints: BoxConstraints(),
                    labelText: 'Vehicle No',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildOutwardConfig(
      ContinuousScannerState state, ContinuousScannerCubit cubit) {
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: AppTheme.cardBorder),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'OUTWARD DISPATCH DETAILS',
            style: TextStyle(
                fontSize: 10,
                fontWeight: FontWeight.w800,
                color: AppTheme.textMuted),
          ),
          const SizedBox(height: 8),

          // Customer Name Text Field
          TextFormField(
            controller: _customerCtrl,
            enabled: !state.isSaving && !state.showMergeDialog,
            onChanged: cubit.setCustomerName,
            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            decoration: InputDecoration(
              suffixIcon: const ScannerKeyboardButton(),
              suffixIconConstraints: const BoxConstraints(),
              labelText: 'Customer / Party Name *',
              hintText: 'Enter customer or company name',
              isDense: true,
              prefixIcon: const Icon(LucideIcons.userCheck, size: 18),
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(10),
              ),
            ),
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              Expanded(
                child: TextFormField(
                  controller: _challanCtrl,
                  enabled: !state.isSaving && !state.showMergeDialog,
                  onChanged: cubit.setChallanNo,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    suffixIcon: ScannerKeyboardButton(),
                    suffixIconConstraints: BoxConstraints(),
                    labelText: 'Challan / Inv No',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: TextFormField(
                  controller: _vehicleCtrl,
                  enabled: !state.isSaving && !state.showMergeDialog,
                  onChanged: cubit.setVehicleNo,
                  style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                  decoration: const InputDecoration(
                    suffixIcon: ScannerKeyboardButton(),
                    suffixIconConstraints: BoxConstraints(),
                    labelText: 'Vehicle No',
                    isDense: true,
                    contentPadding:
                        EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildAlertBanner(ContinuousScannerCubit cubit, ScanAlert alert) {
    Color bg = const Color(0xFFF0FDF4);
    Color border = const Color(0xFFBBF7D0);
    Color textCol = const Color(0xFF14532D);
    IconData icon = LucideIcons.checkCircle2;

    if (alert.type == AlertType.warning) {
      bg = Colors.amber.shade50;
      border = Colors.amber.shade200;
      textCol = Colors.amber.shade900;
      icon = LucideIcons.alertTriangle;
    } else if (alert.type == AlertType.error) {
      bg = const Color(0xFFFFF1F2);
      border = const Color(0xFFFECDD3);
      textCol = const Color(0xFF881337);
      icon = LucideIcons.alertCircle;
    }

    final isTraySwitchBlock =
        alert.message.contains('in tray! Save batch or clear tray');

    // Clean duplicate leading icons
    String cleanText = alert.message;
    if (cleanText.startsWith('✓ ') ||
        cleanText.startsWith('⚠️ ') ||
        cleanText.startsWith('🎉 ')) {
      cleanText = cleanText.substring(2).trim();
    }

    // Split "(Sunvine Solar 550W)" into a neat secondary line so it doesn't wrap awkwardly
    final parenIdx = cleanText.indexOf('(');
    String mainText = cleanText;
    String? subText;
    if (parenIdx > 0 && cleanText.endsWith(')')) {
      mainText = cleanText.substring(0, parenIdx).trim();
      subText = cleanText.substring(parenIdx + 1, cleanText.length - 1).trim();
    }

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.only(top: 1),
                child: Icon(icon, size: 16, color: textCol),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      mainText,
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w700,
                        color: textCol,
                        height: 1.25,
                      ),
                    ),
                    if (subText != null) ...[
                      const SizedBox(height: 2),
                      Text(
                        subText,
                        style: TextStyle(
                          fontSize: 10,
                          fontWeight: FontWeight.w600,
                          color: textCol.withValues(alpha: 0.8),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(width: 6),
              InkWell(
                onTap: cubit.clearAlert,
                borderRadius: BorderRadius.circular(12),
                child: Padding(
                  padding: const EdgeInsets.all(2),
                  child: Icon(
                    LucideIcons.x,
                    size: 14,
                    color: textCol.withValues(alpha: 0.7),
                  ),
                ),
              ),
            ],
          ),
          if (isTraySwitchBlock) ...[
            const SizedBox(height: 8),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    side: BorderSide(color: Colors.red.shade300),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                    backgroundColor: Colors.white,
                  ),
                  onPressed: () {
                    context.read<ContinuousScannerCubit>().clearStaging();
                  },
                  child: Text(
                    'Clear Tray',
                    style: TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      color: Colors.red.shade700,
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                ElevatedButton(
                  style: ElevatedButton.styleFrom(
                    visualDensity: VisualDensity.compact,
                    padding:
                        const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                    backgroundColor: AppTheme.primaryGreen,
                    foregroundColor: Colors.white,
                    elevation: 0,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(8),
                    ),
                  ),
                  onPressed: () {
                    final cubit = context.read<ContinuousScannerCubit>();
                    if (cubit.state.scanMode == ScanMode.inward) {
                      cubit.openInwardSummaryModal();
                    } else {
                      cubit.beginOutwardSave();
                    }
                  },
                  child: Text(
                    context.read<ContinuousScannerCubit>().state.scanMode ==
                            ScanMode.inward
                        ? 'Save Batch'
                        : 'Confirm Outward',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCountPill({
    required String label,
    required int count,
    required IconData icon,
    required Color color,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 4),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.2)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            '$count $label',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
        ],
      ),
    );
  }
}

class _ModeSwitchButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final VoidCallback onTap;

  const _ModeSwitchButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        enableFeedback: false,
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: SizedBox(
          height: 38,
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              TweenAnimationBuilder<Color?>(
                tween: ColorTween(
                  end: isSelected ? Colors.white : AppTheme.textMuted,
                ),
                duration: const Duration(milliseconds: 200),
                builder: (_, color, __) => Icon(icon, size: 16, color: color),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.center,
                  child: TweenAnimationBuilder<Color?>(
                    tween: ColorTween(
                      end: isSelected ? Colors.white : AppTheme.textMuted,
                    ),
                    duration: const Duration(milliseconds: 200),
                    builder: (_, color, __) => Text(
                      label,
                      maxLines: 1,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight:
                            isSelected ? FontWeight.w800 : FontWeight.w600,
                        color: color,
                      ),
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _SubBatchPill extends StatelessWidget {
  final String title;
  final String subtitle;
  final bool isSelected;
  final VoidCallback onTap;

  const _SubBatchPill({
    required this.title,
    required this.subtitle,
    required this.isSelected,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      enableFeedback: false,
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        constraints: const BoxConstraints(minHeight: 56),
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primaryGreen.withValues(alpha: 0.1)
              : AppTheme.surfaceLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppTheme.primaryGreen : AppTheme.cardBorder,
            width: 1.5,
          ),
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Text(
              title,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSelected ? AppTheme.darkGreen : AppTheme.textDark,
              ),
            ),
            const SizedBox(height: 2),
            Text(
              subtitle,
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 9, color: AppTheme.textMuted),
            ),
          ],
        ),
      ),
    );
  }
}
