import 'dart:async';

import 'package:flutter/services.dart';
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
import '../widgets/app_dropdown.dart';

class ContinuousScannerView extends StatefulWidget {
  const ContinuousScannerView({super.key, required this.active});

  final bool active;

  @override
  State<ContinuousScannerView> createState() => _ContinuousScannerViewState();
}

class _ContinuousScannerViewState extends State<ContinuousScannerView>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  // Camera controller removed — camera lives in CameraScanPage now.

  final FocusNode _manualFocusNode = FocusNode();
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
      if (widget.active) {
        _refocusManualInput();
      }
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
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    if (draft.scanMode == ScanMode.outward) _loadCustomers();
  }

  void _loadCustomers() {
    final parties = context.read<PartyCubit>();
    if (parties.state is PartyLoaded || parties.state is PartyLoading) return;
    parties.loadParties('CUSTOMER');
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    WidgetsBinding.instance.removeObserver(this);
    _manualFocusNode.dispose();
    _manualInputCtrl.dispose();
    _challanCtrl.dispose();
    _vehicleCtrl.dispose();
    _customerCtrl.dispose();
    super.dispose();
  }

  void _refocusManualInput() {
    if (!mounted) return;
    _manualFocusNode.requestFocus();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _manualFocusNode.canRequestFocus) {
        _manualFocusNode.requestFocus();
      }
    });
  }

  bool _handleHardwareKey(KeyEvent event) {
    if (!widget.active || !mounted) return false;

    // Check if a modal dialog or route is covering this screen
    final isCurrentRoute = ModalRoute.of(context)?.isCurrent ?? true;
    if (!isCurrentRoute) return false;

    // If batch is locked or saving, ignore
    final cubit = context.read<ContinuousScannerCubit>();
    if (cubit.state.isSaving || cubit.state.showMergeDialog) {
      return false;
    }

    // If manual focus node already has focus, TextField handles it natively
    if (_manualFocusNode.hasPrimaryFocus) {
      return false;
    }

    // If user is editing another field (e.g. Customer, Challan, Vehicle), don't intercept
    final primaryFocus = FocusManager.instance.primaryFocus;
    final editor =
        primaryFocus?.context?.findAncestorStateOfType<EditableTextState>();
    if (editor != null && editor.widget.controller != _manualInputCtrl) {
      return false;
    }

    // Otherwise, direct the physical scanner gun input to the serial box
    if (event is KeyDownEvent) {
      if (event.logicalKey == LogicalKeyboardKey.enter ||
          event.logicalKey == LogicalKeyboardKey.numpadEnter) {
        final val = _manualInputCtrl.text.trim();
        if (val.isNotEmpty) {
          cubit.processBarcode(val);
          _manualInputCtrl.clear();
        }
        _refocusManualInput();
        return true;
      } else if (event.logicalKey == LogicalKeyboardKey.backspace) {
        if (_manualInputCtrl.text.isNotEmpty) {
          _manualInputCtrl.text = _manualInputCtrl.text
              .substring(0, _manualInputCtrl.text.length - 1);
          _manualInputCtrl.selection =
              TextSelection.collapsed(offset: _manualInputCtrl.text.length);
        }
        _refocusManualInput();
        return true;
      } else if (event.character != null && event.character!.isNotEmpty) {
        _manualInputCtrl.text += event.character!;
        _manualInputCtrl.selection =
            TextSelection.collapsed(offset: _manualInputCtrl.text.length);
        _refocusManualInput();
        return true;
      }
    }

    return false;
  }

  void _openCamera(BuildContext context) async {
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BlocProvider.value(
          value: context.read<ContinuousScannerCubit>(),
          child: const CameraScanPage(),
        ),
        fullscreenDialog: true,
      ),
    );
    if (mounted) {
      _refocusManualInput();
    }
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
            bottom: 16,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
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
                    constraints: const BoxConstraints(minHeight: 46),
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
                      focusNode: _manualFocusNode,
                      enabled: !batchLocked,
                      textInputAction: TextInputAction.none,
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
                        final text = val.trim();
                        if (text.isNotEmpty) {
                          cubit.processBarcode(text);
                          _manualInputCtrl.clear();
                        }
                        _refocusManualInput();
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
                            final val = _manualInputCtrl.text.trim();
                            if (val.isNotEmpty) {
                              cubit.processBarcode(val);
                              _manualInputCtrl.clear();
                            }
                            _refocusManualInput();
                          },
                    child: const Icon(LucideIcons.plus, size: 18),
                  ),
                ],
              ),

              const SizedBox(height: 14),

              // Live Staging Tray Badges
              Container(
                width: double.infinity,
                padding:
                    const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(14),
                  border: Border.all(color: AppTheme.cardBorder),
                ),
                child: LayoutBuilder(
                  builder: (context, constraints) {
                    final textScale =
                        MediaQuery.textScalerOf(context).scale(11) / 11;
                    final isCompact = constraints.maxWidth < 280 * textScale;

                    final totalSummary = Row(
                      mainAxisSize: MainAxisSize.min,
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
                        const SizedBox(width: 8),
                        Column(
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
                      ],
                    );

                    final pills = Wrap(
                      alignment:
                          isCompact ? WrapAlignment.start : WrapAlignment.end,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _buildCountPill(
                          label: 'Panels',
                          count: state.panelCount,
                          icon: LucideIcons.sunMedium,
                          color: Colors.amber.shade800,
                        ),
                        _buildCountPill(
                          label: 'Inverters',
                          count: state.inverterCount,
                          icon: LucideIcons.zap,
                          color: Colors.deepPurple.shade700,
                        ),
                      ],
                    );

                    if (isCompact) {
                      return Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          totalSummary,
                          const SizedBox(height: 8),
                          pills,
                        ],
                      );
                    }

                    return Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        totalSummary,
                        const SizedBox(width: 8),
                        Flexible(child: pills),
                      ],
                    );
                  },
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
              ConstrainedBox(
                constraints: const BoxConstraints(
                  minWidth: double.infinity,
                  minHeight: 52,
                ),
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
              Icon(LucideIcons.scanLine, size: 13, color: AppTheme.textMuted),
              SizedBox(width: 5),
              Flexible(
                child: Text(
                  'Full-screen continuous viewfinder with instant feedback',
                  style: TextStyle(
                    fontSize: 10.5,
                    color: AppTheme.textMuted,
                    fontWeight: FontWeight.w600,
                  ),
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
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'INWARD SUB-BATCH TYPE',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 10),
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
          const SizedBox(height: 14),
          LayoutBuilder(
            builder: (context, constraints) {
              final textScale =
                  MediaQuery.textScalerOf(context).scale(11) / 11;
              final sideBySide = constraints.maxWidth >= 280 * textScale;

              final brandField = FutureBuilder<List<BrandModel>>(
                future: _brandsFuture ??=
                    BrandService().getBrands(productType: state.productType),
                builder: (context, snapshot) {
                  final brandList =
                      snapshot.data ?? BrandService.defaultBrands;
                  final names = brandList.map((b) => b.name).toSet();
                  if (state.brand.isNotEmpty) names.add(state.brand);
                  final currentBrand =
                      names.contains(state.brand) ? state.brand : names.first;

                  return AppDropdown<String>(
                    key: ValueKey('${state.productType}_$currentBrand'),
                    label: 'Brand',
                    headerTrailing: Material(
                      color: Colors.transparent,
                      child: InkWell(
                        onTap: () => _showAddBrandDialog(
                            context, cubit, state.productType),
                        borderRadius: BorderRadius.circular(6),
                        child: const Padding(
                          padding: EdgeInsets.symmetric(
                              horizontal: 4, vertical: 2),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Icon(LucideIcons.plus,
                                  size: 11, color: AppTheme.primaryGreen),
                              SizedBox(width: 2),
                              Text(
                                'Add',
                                style: TextStyle(
                                  fontSize: 10,
                                  fontWeight: FontWeight.w700,
                                  color: AppTheme.primaryGreen,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    value: currentBrand,
                    options: names.toList(),
                    enabled: !state.isSaving && !state.isReading,
                    onChanged: (v) {
                      if (v != null) cubit.setBrand(v);
                    },
                  );
                },
              );

                  final isInv = state.productType == 'INVERTER';
                  final wattageItems = isInv
                      ? ['3kW', '5kW', '8kW', '10kW', '15kW', '20kW']
                      : ['540W', '545W', '550W', '580W', '600W'];
                  final items = <String>{
                    ...wattageItems,
                    if (state.wattageOrCap.isNotEmpty) state.wattageOrCap,
                  }.toList();
                  final currentWattage = items.contains(state.wattageOrCap)
                      ? state.wattageOrCap
                      : items.first;

                  final wattField = AppDropdown<String>(
                    key: ValueKey('${state.productType}_$currentWattage'),
                    label: isInv ? 'Capacity' : 'Watt Pick',
                    value: currentWattage,
                    options: items,
                    searchable: false,
                    enabled: !state.isSaving && !state.isReading,
                    onChanged: (v) {
                      if (v != null) cubit.setWattageOrCap(v);
                    },
                  );

              if (!sideBySide) {
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    brandField,
                    const SizedBox(height: 12),
                    wattField,
                  ],
                );
              }

              return Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(flex: 3, child: brandField),
                  const SizedBox(width: 10),
                  Expanded(flex: 2, child: wattField),
                ],
              );
            },
          ),
          const SizedBox(height: 12),
          // Supplier Selector
          FutureBuilder<List<PartyModel>>(
            future: _suppliers ??=
                context.read<SupabaseService>().getParties('SUPPLIER'),
            builder: (context, snapshot) {
              final names =
                  snapshot.data?.map((party) => party.name).toSet() ??
                      <String>{};
              final hintText = names.isEmpty
                  ? (snapshot.connectionState == ConnectionState.waiting
                      ? 'Loading suppliers...'
                      : 'No suppliers listed (Optional)')
                  : 'Select Supplier';
              return AppDropdown<String>(
                label: 'Supplier Name (Optional)',
                value: names.contains(state.supplierName)
                    ? state.supplierName
                    : null,
                hint: hintText,
                options: names.toList(),
                searchable: true,
                searchHint: 'Search supplier...',
                enabled: !state.isSaving && names.isNotEmpty,
                onChanged: (name) {
                  if (name != null) cubit.setSupplierName(name);
                },
              );
            },
          ),
          const SizedBox(height: 12),
          // Challan / PO No & Vehicle No side-by-side
          _buildDocumentFields(state, cubit, 'Challan / PO No.'),
        ],
      ),
    );
  }

  Widget _buildOutwardConfig(
      ContinuousScannerState state, ContinuousScannerCubit cubit) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppTheme.cardBorder, width: 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.02),
            blurRadius: 10,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'OUTWARD DISPATCH DETAILS',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w800,
              letterSpacing: 0.8,
              color: AppTheme.textMuted,
            ),
          ),
          const SizedBox(height: 10),

          // Customer Name Text Field
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Customer / Party Name *',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: AppTheme.textDark,
                ),
              ),
              const SizedBox(height: 5),
              TextFormField(
                controller: _customerCtrl,
                enabled: !state.isSaving && !state.showMergeDialog,
                onChanged: cubit.setCustomerName,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                decoration: InputDecoration(
                  suffixIcon: const ScannerKeyboardButton(),
                  suffixIconConstraints: const BoxConstraints(),
                  hintText: 'Enter customer or company name',
                  hintStyle:
                      const TextStyle(fontSize: 12, color: AppTheme.textMuted),
                  isDense: true,
                  prefixIcon: const Icon(LucideIcons.userCheck,
                      size: 16, color: AppTheme.textMuted),
                  contentPadding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
                  filled: true,
                  fillColor: Colors.white,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                        color: AppTheme.cardBorder, width: 1.2),
                  ),
                  enabledBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                        color: AppTheme.cardBorder, width: 1.2),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: const BorderSide(
                        color: AppTheme.primaryGreen, width: 1.5),
                  ),
                ),
              ),
            ],
          ),

          const SizedBox(height: 12),

          _buildDocumentFields(state, cubit, 'Challan / Inv No'),
        ],
      ),
    );
  }

  Widget _buildDocumentFields(
    ContinuousScannerState state,
    ContinuousScannerCubit cubit,
    String documentLabel,
  ) {
    Widget field(
      TextEditingController controller,
      String label,
      String hint,
      ValueChanged<String> onChanged,
    ) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w700,
              color: AppTheme.textDark,
            ),
          ),
          const SizedBox(height: 5),
          TextFormField(
            controller: controller,
            enabled: !state.isSaving && !state.showMergeDialog,
            onChanged: onChanged,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w600,
              fontFamily: 'monospace',
            ),
            decoration: InputDecoration(
              hintText: hint,
              hintStyle: const TextStyle(
                fontSize: 11.5,
                fontFamily: 'sans-serif',
                color: AppTheme.textMuted,
              ),
              suffixIcon: const ScannerKeyboardButton(),
              suffixIconConstraints: const BoxConstraints(),
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 12, vertical: 10.5),
              filled: true,
              fillColor: Colors.white,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide:
                    const BorderSide(color: AppTheme.cardBorder, width: 1.2),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide:
                    const BorderSide(color: AppTheme.cardBorder, width: 1.2),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide:
                    const BorderSide(color: AppTheme.primaryGreen, width: 1.5),
              ),
            ),
          ),
        ],
      );
    }

    return LayoutBuilder(
      builder: (context, constraints) {
        final sideBySide = constraints.maxWidth >= 240;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            SizedBox(
              width: sideBySide
                  ? (constraints.maxWidth - 10) / 2
                  : constraints.maxWidth,
              child: field(
                _challanCtrl,
                documentLabel,
                'e.g. CH-9901',
                cubit.setChallanNo,
              ),
            ),
            SizedBox(
              width: sideBySide
                  ? (constraints.maxWidth - 10) / 2
                  : constraints.maxWidth,
              child: field(
                _vehicleCtrl,
                'Vehicle No',
                'e.g. GJ03XX1234',
                cubit.setVehicleNo,
              ),
            ),
          ],
        );
      },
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
          Flexible(
              child: Text(
            '$count $label',
            style: TextStyle(
              fontSize: 10.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          )),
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
        child: Container(
          constraints: const BoxConstraints(minHeight: 38),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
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
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(
                    end: isSelected ? Colors.white : AppTheme.textMuted,
                  ),
                  duration: const Duration(milliseconds: 200),
                  builder: (_, color, __) => Text(
                    label,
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
    return Material(
      color: Colors.transparent,
      child: InkWell(
        enableFeedback: false,
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          curve: Curves.easeOutCubic,
          constraints: const BoxConstraints(minHeight: 58),
          padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
          decoration: BoxDecoration(
            color: isSelected
                ? AppTheme.primaryGreen.withValues(alpha: 0.08)
                : Colors.white,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(
              color: isSelected ? AppTheme.primaryGreen : AppTheme.cardBorder,
              width: isSelected ? 1.5 : 1.2,
            ),
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                      blurRadius: 8,
                      offset: const Offset(0, 2),
                    )
                  ]
                : [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.02),
                      blurRadius: 4,
                      offset: const Offset(0, 1),
                    )
                  ],
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Text(
                title,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11.5,
                  fontWeight: isSelected ? FontWeight.w800 : FontWeight.w700,
                  color: isSelected ? AppTheme.darkGreen : AppTheme.textDark,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 9.5,
                  fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
                  color: isSelected
                      ? AppTheme.primaryGreen.withValues(alpha: 0.9)
                      : AppTheme.textMuted,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
