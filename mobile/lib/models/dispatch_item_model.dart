import 'package:equatable/equatable.dart';

class DispatchItemModel extends Equatable {
  final String id;
  final String sessionId;
  final String serialNormalized;
  final String serialRaw;
  final String itemType;
  final String brand;
  final String wattageOrCapacity;
  final String dcrType;
  final DateTime scannedAt;

  const DispatchItemModel({
    required this.id,
    required this.sessionId,
    required this.serialNormalized,
    required this.serialRaw,
    required this.itemType,
    required this.brand,
    required this.wattageOrCapacity,
    required this.dcrType,
    required this.scannedAt,
  });

  factory DispatchItemModel.fromJson(Map<String, dynamic> json) {
    return DispatchItemModel(
      id: json['id'] as String,
      sessionId: json['session_id'] as String,
      serialNormalized: json['serial_normalized'] as String,
      serialRaw: json['serial_raw'] as String? ?? json['serial_normalized'] as String,
      itemType: json['item_type'] as String? ?? 'PANEL',
      brand: json['brand'] as String? ?? 'Sunvine Solar',
      wattageOrCapacity: json['wattage_or_capacity'] as String? ?? '550W',
      dcrType: json['dcr_type'] as String? ?? 'DCR',
      scannedAt: json['scanned_at'] != null
          ? DateTime.parse(json['scanned_at'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'session_id': sessionId,
      'serial_normalized': serialNormalized,
      'serial_raw': serialRaw,
      'item_type': itemType,
      'brand': brand,
      'wattage_or_capacity': wattageOrCapacity,
      'dcr_type': dcrType,
      'scanned_at': scannedAt.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [id, sessionId, serialNormalized, itemType, brand];
}
