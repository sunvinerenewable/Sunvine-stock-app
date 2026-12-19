import 'package:equatable/equatable.dart';

class DispatchSessionModel extends Equatable {
  final String id;
  final String partyName;
  final String dispatchDate;
  final String? challanNo;
  final String? vehicleNo;
  final String? remarks;
  final String? location;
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
    this.location,
    required this.totalPanels,
    required this.totalInverters,
    this.isMerged = false,
    required this.createdAt,
  });

  factory DispatchSessionModel.fromJson(Map<String, dynamic> json) {
    return DispatchSessionModel(
      id: (json['id'] ?? json['session_id'])?.toString() ?? '',
      partyName: json['party_name']?.toString() ?? '',
      dispatchDate: json['dispatch_date']?.toString() ?? '',
      challanNo: json['challan_no']?.toString(),
      vehicleNo: json['vehicle_no']?.toString(),
      remarks: json['remarks']?.toString(),
      location: json['location']?.toString(),
      totalPanels: (json['total_panels'] as num?)?.toInt() ?? 0,
      totalInverters: (json['total_inverters'] as num?)?.toInt() ?? 0,
      isMerged: json['is_merged'] as bool? ?? false,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'].toString()) ?? DateTime.now()
          : DateTime.now(),
    );
  }

  factory DispatchSessionModel.fromReceipt(Map<String, dynamic> json,
      {required int expectedCount, String? expectedSessionId}) {
    final id = json['session_id'] ?? json['id'];
    final party = json['party_name'];
    final date = json['dispatch_date'];
    final panels = json['total_panels'];
    final inverters = json['total_inverters'];
    if (json['status'] != 'SUCCESS' ||
        id is! String ||
        id.trim().isEmpty ||
        (json['id'] != null && json['id'] != id) ||
        (expectedSessionId != null &&
            expectedSessionId.trim().isNotEmpty &&
            id != expectedSessionId.trim()) ||
        party is! String ||
        party.trim().isEmpty ||
        date is! String ||
        DateTime.tryParse(date) == null ||
        panels is! int ||
        panels < 0 ||
        inverters is! int ||
        inverters < 0 ||
        panels + inverters != expectedCount) {
      throw const FormatException('Invalid dispatch receipt');
    }
    for (final key in ['challan_no', 'vehicle_no', 'remarks', 'location']) {
      if (json[key] != null && json[key] is! String) {
        throw const FormatException('Invalid dispatch receipt field');
      }
    }
    return DispatchSessionModel.fromJson(json);
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'party_name': partyName,
      'dispatch_date': dispatchDate,
      'challan_no': challanNo,
      'vehicle_no': vehicleNo,
      'remarks': remarks,
      'location': location,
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
        location,
        totalPanels,
        totalInverters,
        isMerged,
      ];
}
