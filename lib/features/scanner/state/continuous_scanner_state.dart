import 'package:equatable/equatable.dart';
import 'package:sunvine_scanner/data/services/brand_service.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/features/scanner/state/serial_format_validator.dart';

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
  final String productType; // 'PANEL' or 'INVERTER'
  final String dcrType; // 'DCR' or 'NON_DCR'
  final String brand;
  final String wattageOrCap;
  final String supplierName;
  final String customerName;
  final String challanNo;
  final String vehicleNo;
  final String remarks;
  final String location;
  final int palletCapacity;
  final List<Map<String, dynamic>> stagingItems;
  final ScanAlert? lastAlert;
  final bool isSaving;
  final bool isReading;
  final List<DispatchSessionModel> existingTodayDispatches;
  final bool showMergeDialog;
  final bool showInwardSummaryModal;
  final String inwardBatchCode;
  final bool showOutwardSummaryModal;
  final String outwardDispatchCode;
  final SerialFormatWarning? pendingFormatWarning;

  int? get inwardWatts {
    final match =
        RegExp(r'^([0-9]+(?:\.[0-9]+)?)\s*(kw|wp|w)?$', caseSensitive: false)
            .firstMatch(wattageOrCap.trim());
    if (match == null) return null;
    final unit = match.group(2)?.toLowerCase();
    final kw = unit == 'kw' || (unit == null && productType == 'INVERTER');
    final value = double.parse(match.group(1)!) * (kw ? 1000 : 1);
    return value >= 1 && value <= 2147483647 ? value.round() : null;
  }

  bool get hasInwardSpecification {
    final catalogBrand =
        BrandService().getBrandByName(brand, productType: productType);
    return inwardWatts != null &&
        catalogBrand != null &&
        catalogBrand
            .wattagesFor(isDcr: inwardSubBatch == InwardSubBatch.dcrPallet)
            .contains(wattageOrCap);
  }

  List<Map<String, dynamic>> get inwardItems => [
        for (final item in stagingItems) inwardItem(item),
      ];

  Map<String, dynamic> inwardItem(Map<String, dynamic> item) => {
        ...item,
        'itemType': productType,
        'brand': brand,
        'wattageOrCapacity': wattageOrCap,
        'wattageWp': inwardWatts,
        'dcrType':
            inwardSubBatch == InwardSubBatch.dcrPallet ? 'DCR' : 'NON_DCR',
      };

  bool get hasProvisionalItems =>
      stagingItems.any((i) => i['status'] == 'PROVISIONAL');
  bool get hasVerifyingItems =>
      stagingItems.any((i) => i['status'] == 'VERIFYING');
  int get panelCount =>
      stagingItems.where((i) => (i['itemType'] ?? 'PANEL') == 'PANEL').length;
  int get inverterCount => stagingItems
      .where((i) => (i['itemType'] ?? 'PANEL') == 'INVERTER')
      .length;

  const ContinuousScannerState({
    this.scanMode = ScanMode.inward,
    this.inwardSubBatch = InwardSubBatch.dcrPallet,
    this.productType = 'PANEL',
    this.dcrType = 'DCR',
    this.brand = '',
    this.wattageOrCap = '',
    this.supplierName = '',
    this.customerName = '',
    this.challanNo = '',
    this.vehicleNo = '',
    this.remarks = '',
    this.location = '',
    this.palletCapacity = 36,
    this.stagingItems = const [],
    this.lastAlert,
    this.isSaving = false,
    this.isReading = false,
    this.existingTodayDispatches = const [],
    this.showMergeDialog = false,
    this.showInwardSummaryModal = false,
    this.inwardBatchCode = '',
    this.showOutwardSummaryModal = false,
    this.outwardDispatchCode = '',
    this.pendingFormatWarning,
  });

  factory ContinuousScannerState.fromDraft(Map<String, dynamic> draft) {
    final subBatchStr = draft['batch'] as String? ?? 'dcrPallet';
    final subBatch = InwardSubBatch.values.firstWhere(
      (e) => e.name == subBatchStr,
      orElse: () => InwardSubBatch.dcrPallet,
    );
    final isInv = subBatch == InwardSubBatch.inverter;
    final isDcr = subBatch == InwardSubBatch.dcrPallet;

    final modeStr = draft['mode'] as String? ?? 'inward';
    final rawItems = draft['items'];
    final items = rawItems is List
        ? rawItems
            .whereType<Map>()
            .map((e) => Map<String, dynamic>.from(e))
            .toList()
        : const <Map<String, dynamic>>[];

    return ContinuousScannerState(
      scanMode: ScanMode.values.firstWhere(
        (e) => e.name == modeStr,
        orElse: () => ScanMode.inward,
      ),
      inwardSubBatch: subBatch,
      productType:
          draft['productType'] as String? ?? (isInv ? 'INVERTER' : 'PANEL'),
      dcrType: draft['dcrType'] as String? ?? (isDcr ? 'DCR' : 'NON_DCR'),
      brand: items.isEmpty ? '' : (draft['brand'] as String? ?? ''),
      wattageOrCap: items.isEmpty ? '' : (draft['capacity'] as String? ?? ''),
      supplierName: draft['supplier'] as String? ?? '',
      customerName: draft['customer'] as String? ?? '',
      challanNo: draft['challan'] as String? ?? '',
      vehicleNo: draft['vehicle'] as String? ?? '',
      remarks: draft['remarks'] as String? ?? '',
      location: draft['location'] as String? ?? '',
      palletCapacity: draft['palletCapacity'] as int? ?? (isInv ? 50 : 36),
      stagingItems: items,
    );
  }

  bool hasSameDraftAs(ContinuousScannerState other) =>
      scanMode == other.scanMode &&
      inwardSubBatch == other.inwardSubBatch &&
      productType == other.productType &&
      dcrType == other.dcrType &&
      brand == other.brand &&
      wattageOrCap == other.wattageOrCap &&
      supplierName == other.supplierName &&
      customerName == other.customerName &&
      challanNo == other.challanNo &&
      vehicleNo == other.vehicleNo &&
      remarks == other.remarks &&
      location == other.location &&
      palletCapacity == other.palletCapacity &&
      identical(stagingItems, other.stagingItems);

  Map<String, dynamic> toDraft() => {
        'mode': scanMode.name,
        'batch': inwardSubBatch.name,
        'productType': productType,
        'dcrType': dcrType,
        'brand': brand,
        'capacity': wattageOrCap,
        'supplier': supplierName,
        'customer': customerName,
        'challan': challanNo,
        'vehicle': vehicleNo,
        'remarks': remarks,
        'location': location,
        'palletCapacity': palletCapacity,
        'items': scanMode == ScanMode.inward ? inwardItems : stagingItems,
      };

  ContinuousScannerState copyWith({
    ScanMode? scanMode,
    InwardSubBatch? inwardSubBatch,
    String? productType,
    String? dcrType,
    String? brand,
    String? wattageOrCap,
    String? supplierName,
    String? customerName,
    String? challanNo,
    String? vehicleNo,
    String? remarks,
    String? location,
    int? palletCapacity,
    List<Map<String, dynamic>>? stagingItems,
    ScanAlert? lastAlert,
    bool clearAlert = false,
    bool? isSaving,
    bool? isReading,
    List<DispatchSessionModel>? existingTodayDispatches,
    bool? showMergeDialog,
    bool? showInwardSummaryModal,
    String? inwardBatchCode,
    bool? showOutwardSummaryModal,
    String? outwardDispatchCode,
    SerialFormatWarning? pendingFormatWarning,
    bool clearPendingFormatWarning = false,
  }) {
    return ContinuousScannerState(
      scanMode: scanMode ?? this.scanMode,
      inwardSubBatch: inwardSubBatch ?? this.inwardSubBatch,
      productType: productType ?? this.productType,
      dcrType: dcrType ?? this.dcrType,
      brand: brand ?? this.brand,
      wattageOrCap: wattageOrCap ?? this.wattageOrCap,
      supplierName: supplierName ?? this.supplierName,
      customerName: customerName ?? this.customerName,
      challanNo: challanNo ?? this.challanNo,
      vehicleNo: vehicleNo ?? this.vehicleNo,
      remarks: remarks ?? this.remarks,
      location: location ?? this.location,
      palletCapacity: palletCapacity ?? this.palletCapacity,
      stagingItems: stagingItems ?? this.stagingItems,
      lastAlert: clearAlert ? null : (lastAlert ?? this.lastAlert),
      isSaving: isSaving ?? this.isSaving,
      isReading: isReading ?? this.isReading,
      existingTodayDispatches:
          existingTodayDispatches ?? this.existingTodayDispatches,
      showMergeDialog: showMergeDialog ?? this.showMergeDialog,
      showInwardSummaryModal:
          showInwardSummaryModal ?? this.showInwardSummaryModal,
      inwardBatchCode: inwardBatchCode ?? this.inwardBatchCode,
      showOutwardSummaryModal:
          showOutwardSummaryModal ?? this.showOutwardSummaryModal,
      outwardDispatchCode: outwardDispatchCode ?? this.outwardDispatchCode,
      pendingFormatWarning: clearPendingFormatWarning
          ? null
          : (pendingFormatWarning ?? this.pendingFormatWarning),
    );
  }

  @override
  List<Object?> get props => [
        scanMode,
        inwardSubBatch,
        productType,
        dcrType,
        brand,
        wattageOrCap,
        supplierName,
        customerName,
        challanNo,
        vehicleNo,
        remarks,
        location,
        palletCapacity,
        stagingItems,
        lastAlert,
        isSaving,
        isReading,
        existingTodayDispatches,
        showMergeDialog,
        showInwardSummaryModal,
        inwardBatchCode,
        showOutwardSummaryModal,
        outwardDispatchCode,
        pendingFormatWarning,
      ];
}
