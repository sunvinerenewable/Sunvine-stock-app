import 'package:equatable/equatable.dart';
import '../../models/dispatch_session_model.dart';

enum ScanMode { inward, outward }

enum InwardSubBatch { dcrPallet, nonDcrPallet, inverter }

enum AlertType { success, warning, error }

class ScanAlert extends Equatable {
  final AlertType type;
  final String message;

  const ScanAlert({required this.type, required this.message});

  @override
  List<Object?> get props => [type, message];
}

class ContinuousScannerState extends Equatable {
  final ScanMode scanMode;
  final InwardSubBatch inwardSubBatch;
  final String brand;
  final String wattageOrCap;
  final String supplierName;
  final String customerName;
  final String challanNo;
  final String vehicleNo;
  final int palletCapacity;
  final List<Map<String, dynamic>> stagingItems;
  final ScanAlert? lastAlert;
  final bool isSaving;
  final bool isReading;
  final List<DispatchSessionModel> existingTodayDispatches;
  final bool showMergeDialog;

  const ContinuousScannerState({
    this.scanMode = ScanMode.outward,
    this.inwardSubBatch = InwardSubBatch.dcrPallet,
    this.brand = 'Sunvine Solar',
    this.wattageOrCap = '550W',
    this.supplierName = 'Sunvine Factory Surat',
    this.customerName = '',
    this.challanNo = '',
    this.vehicleNo = '',
    this.palletCapacity = 36,
    this.stagingItems = const [],
    this.lastAlert,
    this.isSaving = false,
    this.isReading = false,
    this.existingTodayDispatches = const [],
    this.showMergeDialog = false,
  });

  ContinuousScannerState copyWith({
    ScanMode? scanMode,
    InwardSubBatch? inwardSubBatch,
    String? brand,
    String? wattageOrCap,
    String? supplierName,
    String? customerName,
    String? challanNo,
    String? vehicleNo,
    int? palletCapacity,
    List<Map<String, dynamic>>? stagingItems,
    ScanAlert? lastAlert,
    bool clearAlert = false,
    bool? isSaving,
    bool? isReading,
    List<DispatchSessionModel>? existingTodayDispatches,
    bool? showMergeDialog,
  }) {
    return ContinuousScannerState(
      scanMode: scanMode ?? this.scanMode,
      inwardSubBatch: inwardSubBatch ?? this.inwardSubBatch,
      brand: brand ?? this.brand,
      wattageOrCap: wattageOrCap ?? this.wattageOrCap,
      supplierName: supplierName ?? this.supplierName,
      customerName: customerName ?? this.customerName,
      challanNo: challanNo ?? this.challanNo,
      vehicleNo: vehicleNo ?? this.vehicleNo,
      palletCapacity: palletCapacity ?? this.palletCapacity,
      stagingItems: stagingItems ?? this.stagingItems,
      lastAlert: clearAlert ? null : (lastAlert ?? this.lastAlert),
      isSaving: isSaving ?? this.isSaving,
      isReading: isReading ?? this.isReading,
      existingTodayDispatches:
          existingTodayDispatches ?? this.existingTodayDispatches,
      showMergeDialog: showMergeDialog ?? this.showMergeDialog,
    );
  }

  @override
  List<Object?> get props => [
        scanMode,
        inwardSubBatch,
        brand,
        wattageOrCap,
        supplierName,
        customerName,
        challanNo,
        vehicleNo,
        palletCapacity,
        stagingItems,
        lastAlert,
        isSaving,
        isReading,
        existingTodayDispatches,
        showMergeDialog,
      ];
}
