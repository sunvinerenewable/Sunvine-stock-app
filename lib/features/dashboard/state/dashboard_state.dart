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

  final int totalInverters;
  final int availableInverters;
  final int dispatchedInverters;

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
    required this.totalInverters,
    required this.availableInverters,
    required this.dispatchedInverters,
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
    int? totalInverters,
    int? availableInverters,
    int? dispatchedInverters,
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
      totalInverters: totalInverters ?? this.totalInverters,
      availableInverters: availableInverters ?? this.availableInverters,
      dispatchedInverters: dispatchedInverters ?? this.dispatchedInverters,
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
        totalInverters,
        availableInverters,
        dispatchedInverters,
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
