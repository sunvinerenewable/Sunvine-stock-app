import 'dart:async';

import 'package:wakelock_plus/wakelock_plus.dart';
import 'package:flutter/services.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/core/config/supabase_config.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/data/models/party_model.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_cubit.dart';
import 'package:sunvine_scanner/features/scanner/modals/inward_batch_summary_sheet.dart';
import 'package:sunvine_scanner/features/scanner/modals/outward_dispatch_summary_sheet.dart';
import 'package:sunvine_scanner/features/scanner/modals/outward_merge_dialog.dart';
import 'package:sunvine_scanner/features/scanner/modals/serial_format_warning_dialog.dart';
import 'package:sunvine_scanner/features/scanner/scanner_body.dart';
import 'package:sunvine_scanner/features/scanner/scanner_input.dart';
import 'package:sunvine_scanner/features/scanner/scanner_stock_fields.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';

class ContinuousScannerView extends StatefulWidget {
  final bool active;
  final SupabaseClient? catalogClient;

  const ContinuousScannerView({
    super.key,
    this.active = true,
    this.catalogClient,
  });

  @override
  State<ContinuousScannerView> createState() => _ContinuousScannerViewState();
}

class _ContinuousScannerViewState extends State<ContinuousScannerView>
    with WidgetsBindingObserver, AutomaticKeepAliveClientMixin {
  final TextEditingController _manualInputCtrl = TextEditingController();
  final FocusNode _manualFocusNode = FocusNode();
  final TextEditingController _challanCtrl = TextEditingController();
  final TextEditingController _vehicleCtrl = TextEditingController();
  final TextEditingController _locationCtrl = TextEditingController();
  final TextEditingController _customerCtrl = TextEditingController();
  final TextEditingController _supplierCtrl = TextEditingController();
  Future<List<PartyModel>>? _suppliers;
  Timer? _catalogPoll;
  SupabaseClient? _catalogClient;
  RealtimeChannel? _catalogChannel;

  bool get _catalogVisible =>
      widget.active &&
      (WidgetsBinding.instance.lifecycleState ?? AppLifecycleState.resumed) ==
          AppLifecycleState.resumed;

  @override
  void didUpdateWidget(ContinuousScannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.active != widget.active) _watchCatalog();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _watchCatalog();
  }

  @override
  void initState() {
    super.initState();
    WakelockPlus.enable();
    WidgetsBinding.instance.addObserver(this);
    HardwareKeyboard.instance.addHandler(_handleHardwareKey);
    _watchCatalog();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadSuppliers();
    });
  }

  void _loadSuppliers() {
    if (!mounted) return;
    try {
      final future = context
          .read<SupabaseService>()
          .getParties('SUPPLIER')
          .catchError((_) => <PartyModel>[]);
      setState(() {
        _suppliers = future;
      });
    } catch (_) {
      setState(() {
        _suppliers = Future.value(<PartyModel>[]);
      });
    }
  }

  @override
  void dispose() {
    _catalogPoll?.cancel();
    final channel = _catalogChannel;
    if (channel != null) unawaited(_catalogClient!.removeChannel(channel));
    HardwareKeyboard.instance.removeHandler(_handleHardwareKey);
    WidgetsBinding.instance.removeObserver(this);
    _manualFocusNode.dispose();
    _manualInputCtrl.dispose();
    _challanCtrl.dispose();
    _vehicleCtrl.dispose();
    _locationCtrl.dispose();
    _customerCtrl.dispose();
    _supplierCtrl.dispose();
    WakelockPlus.disable();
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
    openCamera(context);
  }

  void _watchCatalog() {
    _catalogPoll?.cancel();
    if (!_catalogVisible) return;
    unawaited(_refreshBrands());
    final client = widget.catalogClient;
    if (client == null || client.auth.currentUser == null) return;
    _catalogClient = client;
    _catalogChannel ??= client
        .channel('scanner-brand-catalog')
        .onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: 'public',
          table: SupabaseConfig.tableBrands,
          callback: (_) => _refreshVisibleCatalog(),
        )
        .subscribe((status, _) {
      if (status == RealtimeSubscribeStatus.subscribed) {
        _refreshVisibleCatalog();
      }
    });
    // Also reconcile after missed events or when Realtime is unavailable.
    _catalogPoll = Timer.periodic(
      const Duration(seconds: 10),
      (_) => _refreshVisibleCatalog(),
    );
  }

  void _refreshVisibleCatalog() {
    if (mounted && _catalogVisible) unawaited(_refreshBrands());
  }

  Future<void> _refreshBrands() async {
    await BrandService().refresh();
    if (mounted) setState(() {});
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
          (next.pendingFormatWarning != null &&
              previous.pendingFormatWarning != next.pendingFormatWarning) ||
          (previous.lastAlert != next.lastAlert && next.lastAlert != null) ||
          (previous.challanNo.isNotEmpty && next.challanNo.isEmpty) ||
          (previous.vehicleNo.isNotEmpty && next.vehicleNo.isEmpty) ||
          (previous.location.isNotEmpty && next.location.isEmpty) ||
          (previous.supplierName.isNotEmpty && next.supplierName.isEmpty) ||
          (previous.customerName.isNotEmpty && next.customerName.isEmpty),
      listener: (context, state) async {
        if (state.challanNo.isEmpty) _challanCtrl.clear();
        if (state.vehicleNo.isEmpty) _vehicleCtrl.clear();
        if (state.location.isEmpty) _locationCtrl.clear();
        if (state.supplierName.isEmpty) _supplierCtrl.clear();
        if (state.customerName.isEmpty) _customerCtrl.clear();
        if (state.lastAlert?.type == AlertType.success) {
          _loadSuppliers();
          final msg = state.lastAlert!.message;
          if (msg.contains('saved successfully!') ||
              msg.contains('confirmed and saved!')) {
            try {
              unawaited(
                context.read<DashboardCubit>().loadStockSummary(afterWrite: true),
              );
            } catch (_) {}
          }
        }

        final pendingWarning = state.pendingFormatWarning;
        if (pendingWarning != null &&
            (ModalRoute.of(context)?.isCurrent ?? true)) {
          final cubit = context.read<ContinuousScannerCubit>();
          var keep = false;
          try {
            keep =
                await SerialFormatWarningDialog.show(context, pendingWarning);
          } finally {
            if (!cubit.isClosed) {
              await cubit.resolvePendingFormatWarning(
                keep: context.mounted && keep,
              );
            }
          }
          return;
        }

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
          final panels =
              state.productType == 'PANEL' ? state.stagingItems.length : 0;
          final inverters = state.stagingItems.length - panels;

          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            isDismissible: false,
            enableDrag: !state.isSaving,
            useSafeArea: true,
            builder: (sheetContext) => InwardBatchSummarySheet(
              batchCode: state.inwardBatchCode,
              supplierName: state.supplierName,
              brand: state.brand,
              productType: state.productType,
              dcrType: state.dcrType,
              wattageOrCapacity: state.wattageOrCap,
              challanNo: state.challanNo,
              vehicleNo: state.vehicleNo,
              totalCount: state.stagingItems.length,
              panelCount: panels,
              inverterCount: inverters,
              isSaving: state.isSaving,
              onConfirm: (
                  {required bool exportExcel, required String remarks}) async {
                Navigator.of(sheetContext).pop();
                await cubit.confirmAndSaveInwardBatch(
                  exportExcel: exportExcel,
                  remarks: remarks,
                );
              },
              onDismiss: () {
                Navigator.of(sheetContext).pop();
                cubit.closeInwardSummaryModal();
              },
            ),
          );
        }

        if (!context.mounted) return;

        if (state.showOutwardSummaryModal) {
          final cubit = context.read<ContinuousScannerCubit>();
          await showModalBottomSheet<void>(
            context: context,
            isScrollControlled: true,
            showDragHandle: true,
            isDismissible: false,
            enableDrag: !state.isSaving,
            useSafeArea: true,
            builder: (sheetContext) => OutwardDispatchSummarySheet(
              dispatchCode: state.outwardDispatchCode,
              customerName: state.customerName,
              challanNo: state.challanNo,
              vehicleNo: state.vehicleNo,
              location: state.location,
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
                required String location,
              }) async {
                Navigator.of(sheetContext).pop();
                await cubit.confirmAndExecuteOutwardDispatch(
                  customerName: customerName,
                  exportExcel: exportExcel,
                  mergeWithPrevious: mergeWithPrevious,
                  remarks: remarks,
                  location: location,
                );
              },
              onDismiss: () {
                Navigator.of(sheetContext).pop();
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
            onProductTypeChanged: _refreshVisibleCatalog,
            context: context,
            state: state,
            cubit: cubit,
            supplierCtrl: _supplierCtrl,
            challanCtrl: _challanCtrl,
            vehicleCtrl: _vehicleCtrl,
            suppliersFuture: _suppliers,
            onSuppliersFutureChanged: (f) => setState(() => _suppliers = f),
          ),
          outwardConfig: buildOutwardConfig(
            context: context,
            state: state,
            cubit: cubit,
            customerCtrl: _customerCtrl,
            challanCtrl: _challanCtrl,
            vehicleCtrl: _vehicleCtrl,
            locationCtrl: _locationCtrl,
          ),
        );
      },
    );
  }
}
