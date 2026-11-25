import 'package:equatable/equatable.dart';

class BrandModel extends Equatable {
  final String id;
  final String name;
  final String productType; // 'PANEL', 'INVERTER', 'BOTH'
  final String defaultCapacity;
  final List<String> dcrWattages;
  final List<String> nonDcrWattages;
  final bool isActive;
  final DateTime? createdAt;

  const BrandModel({
    required this.id,
    required this.name,
    this.productType = 'PANEL',
    this.defaultCapacity = '',
    this.dcrWattages = const [],
    this.nonDcrWattages = const [],
    this.isActive = true,
    this.createdAt,
  });

  /// All unique wattages/capacities available for this brand.
  List<String> get allWattages {
    return <String>{...dcrWattages, ...nonDcrWattages}.toList();
  }

  /// Whether this wattage is strictly DCR only (Non-DCR not allowed).
  bool isCompulsoryDcr(String wattage) =>
      dcrWattages.contains(wattage) && !nonDcrWattages.contains(wattage);

  /// Whether this wattage is strictly Non-DCR only (DCR not allowed).
  bool isCompulsoryNonDcr(String wattage) =>
      nonDcrWattages.contains(wattage) && !dcrWattages.contains(wattage);

  /// Whether both DCR and Non-DCR are permitted for this wattage.
  bool allowsBoth(String wattage) =>
      dcrWattages.contains(wattage) && nonDcrWattages.contains(wattage);

  List<String> wattagesForProduct(String product) =>
      product == 'INVERTER' ? nonDcrWattages : allWattages;

  /// Wattages filtered by DCR mode.
  List<String> wattagesFor({required bool isDcr}) {
    return isDcr ? dcrWattages : nonDcrWattages;
  }

  factory BrandModel.fromJson(Map<String, dynamic> json) {
    List<String> parseStringList(dynamic value) {
      if (value == null) return const [];
      if (value is List) {
        return value.map((e) => e.toString()).toList();
      }
      return const [];
    }

    return BrandModel(
      id: json['id'] as String? ?? json['name'] as String,
      name: json['name'] as String,
      productType: json['product_type'] as String? ?? 'PANEL',
      defaultCapacity: json['default_capacity'] as String? ?? '',
      dcrWattages: parseStringList(json['dcr_wattages']),
      nonDcrWattages: parseStringList(json['non_dcr_wattages']),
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
      'dcr_wattages': dcrWattages,
      'non_dcr_wattages': nonDcrWattages,
      'is_active': isActive,
    };
  }

  @override
  List<Object?> get props => [
        id,
        name,
        productType,
        defaultCapacity,
        dcrWattages,
        nonDcrWattages,
        isActive,
        createdAt,
      ];
}
