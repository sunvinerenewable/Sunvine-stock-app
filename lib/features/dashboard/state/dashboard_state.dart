import 'package:equatable/equatable.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';

abstract class DashboardState extends Equatable {
  const DashboardState();

  @override
  List<Object?> get props => [];
}

class DashboardInitial extends DashboardState {}

class DashboardLoading extends DashboardState {}

class DashboardLoaded extends DashboardState {
  final int totalPanels;
  final int availablePanels;
  final int dcrPanels;
  final int nonDcrPanels;
  final int dispatchedPanels;
  final int quarantinedPanels;
  final int damagedPanels;

  final int totalInverters;
  final int availableInverters;
  final int dispatchedInverters;
  final int quarantinedInverters;
  final int damagedInverters;

  final Map<String, dynamic> brandBreakdown;
  final List<InventoryItemModel> allItems;
  final bool isOfflineCached;
  final DateTime? cachedAt;

  const DashboardLoaded({
    required this.totalPanels,
    required this.availablePanels,
    required this.dcrPanels,
    required this.nonDcrPanels,
    required this.dispatchedPanels,
    this.quarantinedPanels = 0,
    this.damagedPanels = 0,
    required this.totalInverters,
    required this.availableInverters,
    required this.dispatchedInverters,
    this.quarantinedInverters = 0,
    this.damagedInverters = 0,
    required this.brandBreakdown,
    required this.allItems,
    this.isOfflineCached = false,
    this.cachedAt,
  });

  DashboardLoaded copyWith({
    int? totalPanels,
    int? availablePanels,
    int? dcrPanels,
    int? nonDcrPanels,
    int? dispatchedPanels,
    int? quarantinedPanels,
    int? damagedPanels,
    int? totalInverters,
    int? availableInverters,
    int? dispatchedInverters,
    int? quarantinedInverters,
    int? damagedInverters,
    Map<String, dynamic>? brandBreakdown,
    List<InventoryItemModel>? allItems,
    bool? isOfflineCached,
    DateTime? cachedAt,
  }) {
    return DashboardLoaded(
      totalPanels: totalPanels ?? this.totalPanels,
      availablePanels: availablePanels ?? this.availablePanels,
      dcrPanels: dcrPanels ?? this.dcrPanels,
      nonDcrPanels: nonDcrPanels ?? this.nonDcrPanels,
      dispatchedPanels: dispatchedPanels ?? this.dispatchedPanels,
      quarantinedPanels: quarantinedPanels ?? this.quarantinedPanels,
      damagedPanels: damagedPanels ?? this.damagedPanels,
      totalInverters: totalInverters ?? this.totalInverters,
      availableInverters: availableInverters ?? this.availableInverters,
      dispatchedInverters: dispatchedInverters ?? this.dispatchedInverters,
      quarantinedInverters: quarantinedInverters ?? this.quarantinedInverters,
      damagedInverters: damagedInverters ?? this.damagedInverters,
      brandBreakdown: brandBreakdown ?? this.brandBreakdown,
      allItems: allItems ?? this.allItems,
      isOfflineCached: isOfflineCached ?? this.isOfflineCached,
      cachedAt: cachedAt ?? this.cachedAt,
    );
  }

  @override
  List<Object?> get props => [
        totalPanels,
        availablePanels,
        dcrPanels,
        nonDcrPanels,
        dispatchedPanels,
        quarantinedPanels,
        damagedPanels,
        totalInverters,
        availableInverters,
        dispatchedInverters,
        quarantinedInverters,
        damagedInverters,
        brandBreakdown,
        allItems,
        isOfflineCached,
        cachedAt,
      ];
}

class DashboardError extends DashboardState {
  final String message;
  const DashboardError(this.message);

  @override
  List<Object?> get props => [message];
}
