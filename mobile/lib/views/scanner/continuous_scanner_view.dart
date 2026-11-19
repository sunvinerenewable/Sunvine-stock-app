import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import '../../../config/theme.dart';
import '../../../blocs/scanner/continuous_scanner_cubit.dart';
import '../../../blocs/scanner/continuous_scanner_state.dart';
import '../../../blocs/party/party_cubit.dart';
import '../../../blocs/party/party_state.dart';
import '../../../models/party_model.dart';
import '../../../services/supabase_service.dart';
import 'widgets/pallet_progress_bar.dart';
import 'widgets/staging_tray_list.dart';
import 'modals/outward_merge_dialog.dart';

class ContinuousScannerView extends StatefulWidget {
  const ContinuousScannerView({super.key, required this.active});

  final bool active;

  @override
  State<ContinuousScannerView> createState() => _ContinuousScannerViewState();
}

class _ContinuousScannerViewState extends State<ContinuousScannerView>
    with WidgetsBindingObserver {
  MobileScannerController _cameraController = _newController();

  static MobileScannerController _newController() => MobileScannerController(
        autoStart: false,
        detectionSpeed: DetectionSpeed.normal,
      );

  final TextEditingController _manualInputCtrl = TextEditingController();
  final _challanCtrl = TextEditingController();
  final _vehicleCtrl = TextEditingController();
  Future<List<PartyModel>>? _suppliers;
  // The native camera is shared even across scanner view instances.
  static Future<void> _cameraWork = Future.value();
  static const _cameraReleaseDelay = Duration(milliseconds: 250);
  late StreamSubscription<BarcodeCapture> _detections;
  CameraFacing _cameraDirection = CameraFacing.back;
  bool _retrying = false;

  bool get _shouldScan =>
      mounted &&
      widget.active &&
      WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;

  void _queueCamera(Future<void> Function() operation) {
    _cameraWork =
        _cameraWork.then((_) => operation()).catchError((Object error) {
      debugPrint('Camera operation failed: $error');
    });
  }

  Future<void> _syncCamera() async {
    if (!mounted) return;
    if (_shouldScan) {
      if (!_cameraController.value.isRunning &&
          _cameraController.value.error == null) {
        await _cameraController.start(cameraDirection: _cameraDirection);
        final error = _cameraController.value.error;
        if (!kIsWeb &&
            defaultTargetPlatform == TargetPlatform.android &&
            error?.errorDetails?.message ==
                'Called start() while already started') {
          // In 5.2.3 both public stop paths return early without a Dart texture.
          // Android still owns a session after a hot restart. Release it once.
          const channel =
              MethodChannel('dev.steenbakker.mobile_scanner/scanner/method');
          await channel.invokeMethod<void>('stop');
          await _resetCameraController();
          if (_shouldScan) {
            await _cameraController.start(cameraDirection: _cameraDirection);
          }
        }
      }
    } else if (_cameraController.value.isRunning) {
      await _cameraController.stop();
      await Future<void>.delayed(_cameraReleaseDelay);
    }
  }

  Future<void> _resetCameraController() async {
    await _cameraController.stop();
    await _detections.cancel();
    await _cameraController.dispose();
    if (!mounted) return;
    setState(() => _cameraController = _newController());
    _detections = _cameraController.barcodes.listen(_onBarcodeDetected);
    await Future<void>.delayed(_cameraReleaseDelay);
  }

  Future<void> _flipCamera() async {
    final camera = _cameraController.value;
    if (!_shouldScan || !camera.isRunning || (camera.availableCameras ?? 2) < 2)
      return;

    _cameraDirection = camera.cameraDirection == CameraFacing.front
        ? CameraFacing.back
        : CameraFacing.front;
    await _cameraController.stop();
    await Future<void>.delayed(_cameraReleaseDelay);
    await _syncCamera();
  }

  void _restartCameraSafely() {
    if (_retrying || !_shouldScan) return;
    setState(() => _retrying = true);
    _queueCamera(() async {
      try {
        if (!_shouldScan) return;
        // 5.2.3 retains permission errors when stop() sees an idle controller.
        await _resetCameraController();
        await _syncCamera();
      } finally {
        if (mounted) setState(() => _retrying = false);
      }
    });
  }

  @override
  void didUpdateWidget(ContinuousScannerView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.active != oldWidget.active) _queueCamera(_syncCamera);
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) =>
      _queueCamera(_syncCamera);

  @override
  void initState() {
    super.initState();
    final draft = context.read<ContinuousScannerCubit>().state;
    _challanCtrl.text = draft.challanNo;
    _vehicleCtrl.text = draft.vehicleNo;
    WidgetsBinding.instance.addObserver(this);
    _detections = _cameraController.barcodes.listen(_onBarcodeDetected);
    _queueCamera(_syncCamera);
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
    unawaited(_detections.cancel());
    _queueCamera(() async {
      await _cameraController.stop();
      await _cameraController.dispose();
      await Future<void>.delayed(_cameraReleaseDelay);
    });
    _manualInputCtrl.dispose();
    _challanCtrl.dispose();
    _vehicleCtrl.dispose();
    super.dispose();
  }

  void _onBarcodeDetected(BarcodeCapture capture) {
    if (!_shouldScan || !_cameraController.value.isRunning) return;
    for (final barcode in capture.barcodes) {
      final code = barcode.rawValue;
      if (code != null && code.trim().isNotEmpty) {
        context.read<ContinuousScannerCubit>().processBarcode(code);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final cameraViewport = RepaintBoundary(child: _buildCameraViewport());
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
          (previous.challanNo.isNotEmpty && next.challanNo.isEmpty) ||
          (previous.vehicleNo.isNotEmpty && next.vehicleNo.isEmpty),
      listener: (context, state) async {
        if (state.scanMode == ScanMode.outward) _loadCustomers();
        if (state.challanNo.isEmpty) _challanCtrl.clear();
        if (state.vehicleNo.isEmpty) _vehicleCtrl.clear();
        if (!state.showMergeDialog) return;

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
              // Mode Switcher (Outward vs Inward)
              Container(
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: Colors.grey.shade200,
                  borderRadius: BorderRadius.circular(18),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: _ModeSwitchButton(
                        label: 'Outward (Party Sale)',
                        icon: LucideIcons.arrowUpRight,
                        isSelected: state.scanMode == ScanMode.outward,
                        activeColor: AppTheme.primaryGreen,
                        onTap: () => cubit.setScanMode(ScanMode.outward),
                      ),
                    ),
                    Expanded(
                      child: _ModeSwitchButton(
                        label: 'Inward (Purchase Stock)',
                        icon: LucideIcons.arrowDownLeft,
                        isSelected: state.scanMode == ScanMode.inward,
                        activeColor: Colors.blue.shade700,
                        onTap: () => cubit.setScanMode(ScanMode.inward),
                      ),
                    ),
                  ],
                ),
              ),

              const SizedBox(height: 14),

              // Configuration Card
              if (state.scanMode == ScanMode.inward)
                _buildInwardConfig(state, cubit)
              else
                _buildOutwardConfig(state, cubit),

              const SizedBox(height: 14),

              cameraViewport,

              const SizedBox(height: 12),

              // Instant Alert Toast
              if (state.lastAlert != null) ...[
                _buildAlertBanner(state.lastAlert!),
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

              // Pallet Progress Bar
              PalletProgressBar(
                currentCount: state.stagingItems.length,
                targetCapacity: state.palletCapacity,
                label: state.scanMode == ScanMode.inward
                    ? 'Pallet Progress (${state.brand})'
                    : 'Outward Dispatch Tray',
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

  Widget _buildCameraViewport() => ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Container(
          height: 220,
          color: Colors.black,
          child: Stack(
            children: [
              MobileScanner(
                controller: _cameraController,
                key: ObjectKey(_cameraController),
                errorBuilder: (context, error, child) {
                  return Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.videocam_off_outlined,
                              color: Colors.amber, size: 36),
                          const SizedBox(height: 8),
                          Text(
                            error.errorCode ==
                                    MobileScannerErrorCode.permissionDenied
                                ? 'Camera permission required'
                                : 'Camera paused (${error.errorCode.name})',
                            style: const TextStyle(
                                color: Colors.white,
                                fontSize: 12,
                                fontWeight: FontWeight.w600),
                            textAlign: TextAlign.center,
                          ),
                          if (error.errorDetails?.message != null) ...[
                            const SizedBox(height: 4),
                            Text(
                              error.errorDetails!.message!,
                              style: const TextStyle(
                                  color: Colors.white60, fontSize: 10),
                              textAlign: TextAlign.center,
                            ),
                          ],
                          const SizedBox(height: 10),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryGreen,
                              foregroundColor: Colors.white,
                              padding: const EdgeInsets.symmetric(
                                  horizontal: 16, vertical: 8),
                              shape: RoundedRectangleBorder(
                                borderRadius: BorderRadius.circular(20),
                              ),
                            ),
                            icon: const Icon(Icons.refresh, size: 16),
                            label: const Text('Start Camera',
                                style: TextStyle(fontSize: 12)),
                            onPressed: _retrying ? null : _restartCameraSafely,
                          ),
                        ],
                      ),
                    ),
                  );
                },
              ),

              // Floating Torch & Flip Controls
              Positioned(
                top: 10,
                right: 10,
                child: ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _cameraController,
                  builder: (_, camera, __) {
                    if (!camera.isRunning) return const SizedBox.shrink();
                    final torchOn = camera.torchState == TorchState.on;
                    return Row(children: [
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: torchOn
                              ? Colors.amber
                              : Colors.black.withOpacity(0.5),
                          foregroundColor:
                              torchOn ? Colors.black : Colors.white,
                        ),
                        icon: const Icon(LucideIcons.flashlight, size: 18),
                        onPressed: camera.torchState == TorchState.unavailable
                            ? null
                            : () => _queueCamera(() async {
                                  if (_shouldScan &&
                                      _cameraController.value.isRunning) {
                                    await _cameraController.toggleTorch();
                                  }
                                }),
                      ),
                      const SizedBox(width: 6),
                      IconButton(
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.black.withOpacity(0.5),
                          foregroundColor: Colors.white,
                        ),
                        icon: const Icon(LucideIcons.refreshCw, size: 18),
                        onPressed: () => _queueCamera(_flipCamera),
                      ),
                    ]);
                  },
                ),
              ),

              // Continuous Scanner Indicator
              Positioned(
                bottom: 10,
                left: 12,
                child: ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _cameraController,
                  builder: (_, camera, badge) =>
                      camera.isRunning ? badge! : const SizedBox.shrink(),
                  child: Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.7),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: const [
                        CircleAvatar(
                          radius: 4,
                          backgroundColor: AppTheme.accentLime,
                        ),
                        SizedBox(width: 6),
                        Text(
                          'Continuous Camera Active',
                          style: TextStyle(
                            color: Colors.white,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      );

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
          Row(
            children: [
              Expanded(
                child: _SubBatchPill(
                  title: '✓ DCR Pallet',
                  subtitle: 'Subsidy Approved',
                  isSelected: state.inwardSubBatch == InwardSubBatch.dcrPallet,
                  onTap: () =>
                      cubit.setInwardSubBatch(InwardSubBatch.dcrPallet),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SubBatchPill(
                  title: 'Non-DCR Pallet',
                  subtitle: 'Commercial',
                  isSelected:
                      state.inwardSubBatch == InwardSubBatch.nonDcrPallet,
                  onTap: () =>
                      cubit.setInwardSubBatch(InwardSubBatch.nonDcrPallet),
                ),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: _SubBatchPill(
                  title: 'Inverter Batch',
                  subtitle: 'Inverters',
                  isSelected: state.inwardSubBatch == InwardSubBatch.inverter,
                  onTap: () => cubit.setInwardSubBatch(InwardSubBatch.inverter),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: Builder(
                  builder: (context) {
                    const brandItems = [
                      'Sunvine Solar',
                      'Sunvine Power',
                      'Waaree',
                      'Adani',
                      'Goldi',
                      'Vikram',
                      'Growatt',
                      'Sungrow'
                    ];
                    final currentBrand = brandItems.contains(state.brand)
                        ? state.brand
                        : brandItems.first;
                    return DropdownButtonFormField<String>(
                      key: ValueKey(state.inwardSubBatch),
                      value: currentBrand,
                      decoration: const InputDecoration(
                        labelText: 'Brand',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: brandItems
                          .map((b) => DropdownMenuItem(
                              value: b,
                              child: Text(b,
                                  style: const TextStyle(fontSize: 12))))
                          .toList(),
                      onChanged: state.isSaving ||
                              state.isReading ||
                              state.stagingItems.isNotEmpty
                          ? null
                          : (v) {
                              if (v != null) cubit.setBrand(v);
                            },
                    );
                  },
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Builder(
                  builder: (context) {
                    final wattageItems =
                        state.inwardSubBatch == InwardSubBatch.inverter
                            ? ['3kW', '5kW', '8kW', '10kW', '15kW', '20kW']
                            : ['540W', '550W', '580W', '600W'];
                    final currentWattage =
                        wattageItems.contains(state.wattageOrCap)
                            ? state.wattageOrCap
                            : wattageItems.first;
                    return DropdownButtonFormField<String>(
                      key: ValueKey(state.inwardSubBatch),
                      value: currentWattage,
                      decoration: const InputDecoration(
                        labelText: 'Wattage/Cap',
                        isDense: true,
                        contentPadding:
                            EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                        border: OutlineInputBorder(),
                      ),
                      items: wattageItems
                          .map((w) => DropdownMenuItem(
                              value: w,
                              child: Text(w,
                                  style: const TextStyle(fontSize: 12))))
                          .toList(),
                      onChanged: state.isSaving ||
                              state.isReading ||
                              state.stagingItems.isNotEmpty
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
                value: names.contains(state.supplierName)
                    ? state.supplierName
                    : null,
                isExpanded: true,
                decoration: const InputDecoration(labelText: 'Supplier'),
                items: [
                  for (final name in names)
                    DropdownMenuItem(value: name, child: Text(name)),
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
          TextFormField(
            controller: _challanCtrl,
            enabled: !state.isSaving && !state.showMergeDialog,
            onChanged: cubit.setChallanNo,
            style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
            decoration: const InputDecoration(
              labelText: 'Inward Challan / PO No.',
              isDense: true,
              contentPadding:
                  EdgeInsets.symmetric(horizontal: 10, vertical: 10),
              border: OutlineInputBorder(),
            ),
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

          // Party Dropdown
          BlocBuilder<PartyCubit, PartyState>(
            builder: (context, partyState) {
              if (partyState is PartyError) {
                return TextButton.icon(
                  onPressed: () =>
                      context.read<PartyCubit>().loadParties('CUSTOMER'),
                  icon: const Icon(Icons.refresh),
                  label: const Text('Could not load customers. Retry'),
                );
              }
              final customerName = state.customerName.trim();
              final parties = <String>{
                if (partyState is PartyLoaded)
                  ...partyState.parties
                      .map((p) => p.name.trim())
                      .where((name) => name.isNotEmpty),
                if (customerName.isNotEmpty) customerName,
              };
              final selectedValue = customerName.isEmpty ? null : customerName;

              return DropdownButtonFormField<String>(
                isExpanded: true,
                value: selectedValue,
                hint: Text(
                    partyState is PartyLoading
                        ? 'Loading customers...'
                        : 'Select customer',
                    style: const TextStyle(fontSize: 12)),
                decoration: const InputDecoration(
                  labelText: 'Customer Name *',
                  isDense: true,
                  contentPadding:
                      EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                  border: OutlineInputBorder(),
                ),
                items: parties
                    .map((p) => DropdownMenuItem(
                        value: p,
                        child: Text(p, style: const TextStyle(fontSize: 12))))
                    .toList(),
                onChanged:
                    state.isSaving || state.showMergeDialog || parties.isEmpty
                        ? null
                        : (v) {
                            if (v != null) cubit.setCustomerName(v);
                          },
              );
            },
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

  Widget _buildAlertBanner(ScanAlert alert) {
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

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: bg,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: border),
      ),
      child: Row(
        children: [
          Icon(icon, size: 16, color: textCol),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              alert.message,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w700,
                color: textCol,
              ),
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
  final Color activeColor;
  final VoidCallback onTap;

  const _ModeSwitchButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    required this.activeColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 150),
        curve: Curves.easeOut,
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? activeColor : Colors.transparent,
          borderRadius: BorderRadius.circular(14),
          boxShadow: isSelected
              ? [
                  BoxShadow(
                    color: activeColor.withOpacity(0.3),
                    blurRadius: 8,
                    offset: const Offset(0, 3),
                  ),
                ]
              : null,
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon,
                size: 16,
                color: isSelected ? Colors.white : AppTheme.textMuted),
            const SizedBox(width: 6),
            Flexible(
                child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 11,
                fontWeight: FontWeight.w800,
                color: isSelected ? Colors.white : AppTheme.textMuted,
              ),
            )),
          ],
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
      onTap: onTap,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 6),
        decoration: BoxDecoration(
          color: isSelected
              ? AppTheme.primaryGreen.withOpacity(0.1)
              : AppTheme.surfaceLight,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(
            color: isSelected ? AppTheme.primaryGreen : AppTheme.cardBorder,
            width: isSelected ? 1.5 : 1.0,
          ),
        ),
        child: Column(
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
