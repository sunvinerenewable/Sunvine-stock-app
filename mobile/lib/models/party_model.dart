import 'package:equatable/equatable.dart';

class PartyModel extends Equatable {
  final String id;
  final String name;
  final String type; // 'CUSTOMER' or 'SUPPLIER'
  final String? phone;
  final String? city;
  final DateTime? createdAt;

  const PartyModel({
    required this.id,
    required this.name,
    required this.type,
    this.phone,
    this.city,
    this.createdAt,
  });

  factory PartyModel.fromJson(Map<String, dynamic> json) {
    return PartyModel(
      id: json['id'] as String,
      name: json['name'] as String,
      type: json['type'] as String? ?? 'CUSTOMER',
      phone: json['phone'] as String?,
      city: json['city'] as String?,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'type': type,
      'phone': phone,
      'city': city,
    };
  }

  @override
  List<Object?> get props => [id, name, type, phone, city, createdAt];
}
