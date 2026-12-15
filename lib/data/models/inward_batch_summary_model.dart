import 'package:equatable/equatable.dart';

class InwardBatchSummaryModel extends Equatable {
  final String batchId;
  final String batchDate;
  final String supplierName;
  final String? challanNo;
  final String? vehicleNo;
  final String? batchCode;
  final String? remarks;
  final String? operatorEmail;
  final int totalItems;
  final int availableCount;
  final int dispatchedCount;
  final int deletedCount;
  final String brand;
  final String itemType;
  final String wattageOrCapacity;
  final String dcrType;
  final int editCount;
  final DateTime? lastEditedAt;
  final String? lastEditedByEmail;
  final DateTime? deletedAt;
  final String? deletedByEmail;
  final String? deleteReason;
  final DateTime? createdAt;

  const InwardBatchSummaryModel({
    required this.batchId,
    required this.batchDate,
    required this.supplierName,
    this.challanNo,
    this.vehicleNo,
    this.batchCode,
    this.remarks,
    this.operatorEmail,
    required this.totalItems,
    required this.availableCount,
    required this.dispatchedCount,
    required this.deletedCount,
    required this.brand,
    required this.itemType,
    required this.wattageOrCapacity,
    required this.dcrType,
    required this.editCount,
    this.lastEditedAt,
    this.lastEditedByEmail,
    this.deletedAt,
    this.deletedByEmail,
    this.deleteReason,
    this.createdAt,
  });

  bool get isDeleted => deletedAt != null;

  factory InwardBatchSummaryModel.fromJson(Map<String, dynamic> json) {
    DateTime? parseTime(Object? raw) =>
        raw is String ? DateTime.tryParse(raw) : null;

    return InwardBatchSummaryModel(
      batchId: json['batch_id'] as String? ?? '',
      batchDate: json['batch_date'] as String? ?? '',
      supplierName: json['supplier_name'] as String? ?? 'Direct Inward',
      challanNo: json['challan_no'] as String?,
      vehicleNo: json['vehicle_no'] as String?,
      batchCode: json['batch_code'] as String?,
      remarks: json['remarks'] as String?,
      operatorEmail: json['operator_email'] as String?,
      totalItems: (json['total_items'] as num?)?.toInt() ?? 0,
      availableCount: (json['available_count'] as num?)?.toInt() ?? 0,
      dispatchedCount: (json['dispatched_count'] as num?)?.toInt() ?? 0,
      deletedCount: (json['deleted_count'] as num?)?.toInt() ?? 0,
      brand: json['brand'] as String? ?? '',
      itemType: json['item_type'] as String? ?? 'PANEL',
      wattageOrCapacity: json['wattage_or_capacity'] as String? ?? '',
      dcrType: json['dcr_type'] as String? ?? 'DCR',
      editCount: (json['edit_count'] as num?)?.toInt() ?? 0,
      lastEditedAt: parseTime(json['last_edited_at']),
      lastEditedByEmail: json['last_edited_by_email'] as String?,
      deletedAt: parseTime(json['deleted_at']),
      deletedByEmail: json['deleted_by_email'] as String?,
      deleteReason: json['delete_reason'] as String?,
      createdAt: parseTime(json['created_at']),
    );
  }

  @override
  List<Object?> get props => [
        batchId,
        batchDate,
        supplierName,
        challanNo,
        vehicleNo,
        batchCode,
        remarks,
        operatorEmail,
        totalItems,
        availableCount,
        dispatchedCount,
        deletedCount,
        brand,
        itemType,
        wattageOrCapacity,
        dcrType,
        editCount,
        lastEditedAt,
        lastEditedByEmail,
        deletedAt,
        deletedByEmail,
        deleteReason,
        createdAt,
      ];
}
