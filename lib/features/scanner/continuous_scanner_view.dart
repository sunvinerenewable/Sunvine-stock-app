import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/data/models/brand_model.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/scanner/modals/inward_batch_summary_sheet.dart';
import 'package:sunvine_scanner/features/scanner/modals/outward_dispatch_summary_sheet.dart';
import 'package:sunvine_scanner/features/scanner/modals/outward_merge_dialog.dart';
import 'package:sunvine_scanner/features/scanner/scanner_body.dart';
import 'package:sunvine_scanner/features/scanner/scanner_input.dart';
import 'package:sunvine_scanner/features/scanner/scanner_stock_fields.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

class ContinuousScannerView extends StatefulWidget {
  final bool active;

  const ContinuousScannerView({super.key, this.active = true});

  @override
  State<ContinuousScannerView> createState() => _ContinuousScannerViewState();
}

class _ContinuousScannerViewState extends State<ContinuousScannerView>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  final TextEditingController _manualInputCtrl = TextEditingController();
  final FocusNode _manualFocusNode = FocusNode();
  final TextEditingController _challanCtrl = TextEditingController();
  final TextEditingController _vehicleCtrl = TextEditingController();
  final TextEditingController _customerCtrl = TextEditingController();
  Future<List<BrandModel>>? _brandsFuture;
  Future<List<PartyModel>>? _suppliers;

  @override
  void didUpdateWidget(ContinuousScannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active && !oldWidget.active) {
      _refocusManualInput();
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {}

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);

    WidgetsBinding.instance.addPostFrameCallback((_) {
      _refocusManualInput();
    });
  }

  void _loadCustomers() {
    setState(() {
      _suppliers = context.read<SupabaseService>().getParties('CUSTOMER');
    });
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
    refocusManualInput(_manualFocusNode, mounted: mounted);
  }

  bool _handleHardwareKey(KeyEvent event) {
    return handleHardwareKey(
      event: event,
      context: context,
      manualFocusNode: _manualFocusNode,
      manualInputCtrl: _manualInputCtrl,
      active: widget.active,
      mounted: mounted,
      onRefocus: _refocusManualInput,
    );
  }

  void _openCamera(BuildContext context) {
    openCamera(context, onDone: () {
      if (mounted) _refocusManualInput();
    });
  }

  void _showAddBrandDialog(
      BuildContext context, ContinuousScannerCubit cubit, String currentType) {
    showAddBrandDialog(
      context: context,
      cubit: cubit,
      currentType: currentType,
      onBrandAdded: () {
        setState(() {
          _brandsFuture =
              BrandService().getBrands(productType: currentType);
        });
      },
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
          if (!context.mounted || cubit.isClosed) return;
          if (merge == null) {
            cubit.dismissMergeDialog();
          } else {
            await cubit.executeOutwardSave(mergeWithPrevious: merge);
          }
          return;
        }

        if (!context.mounted) return;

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

        if (!context.mounted) return;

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

        return buildScannerBody(
          context: context,
          state: state,
          cubit: cubit,
          manualInputCtrl: _manualInputCtrl,
          manualFocusNode: _manualFocusNode,
          onRefocusManualInput: _refocusManualInput,
          cameraLauncher: buildCameraLauncher(
            context,
            state,
            batchLocked,
            onOpen: () => _openCamera(context),
          ),
          inwardConfig: buildInwardConfig(
            context: context,
            state: state,
            cubit: cubit,
            challanCtrl: _challanCtrl,
            vehicleCtrl: _vehicleCtrl,
            brandsFuture: _brandsFuture,
            onBrandsFutureChanged: (f) => setState(() => _brandsFuture = f),
            suppliersFuture: _suppliers,
            onSuppliersFutureChanged: (f) => setState(() => _suppliers = f),
            onAddBrandTap: () =>
                _showAddBrandDialog(context, cubit, state.productType),
          ),
          outwardConfig: buildOutwardConfig(
            context: context,
            state: state,
            cubit: cubit,
            customerCtrl: _customerCtrl,
            challanCtrl: _challanCtrl,
            vehicleCtrl: _vehicleCtrl,
          ),
        );
      },
    );
  }
}
