import 'package:equatable/equatable.dart';

class BrandModel extends Equatable {
  final String id;
  final String name;
  final String productType; // 'PANEL', 'INVERTER', 'BOTH'
  final String defaultCapacity;
  final bool isActive;
  final DateTime? createdAt;

  const BrandModel({
    required this.id,
    required this.name,
    this.productType = 'PANEL',
    this.defaultCapacity = '550W',
    this.isActive = true,
    this.createdAt,
  });

  factory BrandModel.fromJson(Map<String, dynamic> json) {
    return BrandModel(
      id: json['id'] as String? ?? json['name'] as String,
      name: json['name'] as String,
      productType: json['product_type'] as String? ?? 'PANEL',
      defaultCapacity: json['default_capacity'] as String? ?? '550W',
      isActive: json['is_active'] as bool? ?? true,
      createdAt: json['created_at'] != null
          ? DateTime.tryParse(json['created_at'] as String)
          : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'product_type': productType,
      'default_capacity': defaultCapacity,
      'is_active': isActive,
    };
  }

  @override
  List<Object?> get props => [id, name, productType, defaultCapacity, isActive, createdAt];
}
