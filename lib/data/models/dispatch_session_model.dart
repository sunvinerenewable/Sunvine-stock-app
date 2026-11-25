import 'package:equatable/equatable.dart';

class DispatchSessionModel extends Equatable {
  final String id;
  final String partyName;
  final String dispatchDate;
  final String? challanNo;
  final String? vehicleNo;
  final String? remarks;
  final int totalPanels;
  final int totalInverters;
  final bool isMerged;
  final DateTime createdAt;

  const DispatchSessionModel({
    required this.id,
    required this.partyName,
    required this.dispatchDate,
    this.challanNo,
    this.vehicleNo,
    this.remarks,
    required this.totalPanels,
    required this.totalInverters,
    this.isMerged = false,
    required this.createdAt,
  });

  factory DispatchSessionModel.fromJson(Map<String, dynamic> json) {
    return DispatchSessionModel(
      id: json['id'] as String,
      partyName: json['party_name'] as String,
      dispatchDate: json['dispatch_date'] as String,
      challanNo: json['challan_no'] as String?,
      vehicleNo: json['vehicle_no'] as String?,
      remarks: json['remarks'] as String?,
      totalPanels: (json['total_panels'] as num?)?.toInt() ?? 0,
      totalInverters: (json['total_inverters'] as num?)?.toInt() ?? 0,
      isMerged: json['is_merged'] as bool? ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.parse(json['created_at'] as String)
          : DateTime.now(),
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'party_name': partyName,
      'dispatch_date': dispatchDate,
      'challan_no': challanNo,
      'vehicle_no': vehicleNo,
      'remarks': remarks,
      'totalPanels': totalPanels,
      'totalInverters': totalInverters,
      'is_merged': isMerged,
      'created_at': createdAt.toIso8601String(),
    };
  }

  @override
  List<Object?> get props => [
        id,
        partyName,
        dispatchDate,
        challanNo,
        vehicleNo,
        remarks,
        totalPanels,
        totalInverters,
        isMerged,
      ];
}
