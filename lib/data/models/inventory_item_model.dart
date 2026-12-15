import 'package:equatable/equatable.dart';

class InventoryItemModel extends Equatable {
  final String? id;
  final String serialNormalized;
  final String serialRaw;
  final String itemType; // 'PANEL' or 'INVERTER'
  final String brand;
  final String wattageOrCapacity;
  final int wattageWp;
  final String dcrType; // 'DCR' or 'NON_DCR'
  final String status; // 'AVAILABLE', 'DISPATCHED', 'DAMAGED'
  final String inwardDate;
  final String? inwardSupplier;
  final String? inwardChallan;
  final String? outwardDate;
  final String? outwardParty;
  final String? outwardChallan;
  final String? outwardVehicle;
  final String? operatorEmail;
  final DateTime? updatedAt;

  const InventoryItemModel({
    this.id,
    required this.serialNormalized,
    required this.serialRaw,
    required this.itemType,
    required this.brand,
    required this.wattageOrCapacity,
    required this.wattageWp,
    required this.dcrType,
    required this.status,
    required this.inwardDate,
    this.inwardSupplier,
    this.inwardChallan,
    this.outwardDate,
    this.outwardParty,
    this.outwardChallan,
    this.outwardVehicle,
    this.operatorEmail,
    this.updatedAt,
  });

  factory InventoryItemModel.fromJson(Map<String, dynamic> json) {
    return InventoryItemModel(
      id: json['id'] as String?,
      serialNormalized: json['serial_normalized'] as String,
      serialRaw: json['serial_raw'] as String? ?? json['serial_normalized'] as String,
      itemType: json['item_type'] as String? ?? 'PANEL',
      brand: json['brand'] as String? ?? '',
      wattageOrCapacity: json['wattage_or_capacity'] as String? ?? '',
      wattageWp: (json['wattage_wp'] as num?)?.toInt() ?? 0,
      dcrType: json['dcr_type'] as String? ?? 'DCR',
      status: json['status'] as String? ?? 'AVAILABLE',
      inwardDate: json['inward_date'] as String? ?? '',
      inwardSupplier: json['inward_supplier'] as String?,
      inwardChallan: json['inward_challan'] as String?,
      outwardDate: json['outward_date'] as String?,
      outwardParty: json['outward_party'] as String?,
      outwardChallan: json['outward_challan'] as String?,
      outwardVehicle: json['outward_vehicle'] as String?,
      operatorEmail: json['operator_email'] as String?,
      updatedAt: json['updated_at'] != null
          ? DateTime.tryParse(json['updated_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'serial_normalized': serialNormalized,
      'serial_raw': serialRaw,
      'item_type': itemType,
      'brand': brand,
      'wattage_or_capacity': wattageOrCapacity,
      'wattage_wp': wattageWp,
      'dcr_type': dcrType,
      'status': status,
      'inward_date': inwardDate,
      'inward_supplier': inwardSupplier,
      'inward_challan': inwardChallan,
      'outward_date': outwardDate,
      'outward_party': outwardParty,
      'outward_challan': outwardChallan,
      'outward_vehicle': outwardVehicle,
      'operator_email': operatorEmail,
      'updated_at': DateTime.now().toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
        serialNormalized,
        serialRaw,
        itemType,
        brand,
        wattageOrCapacity,
        dcrType,
        status,
        inwardDate,
        outwardParty,
        operatorEmail,
      ];
}
