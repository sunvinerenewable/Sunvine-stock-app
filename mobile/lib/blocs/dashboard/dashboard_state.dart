import 'package:equatable/equatable.dart';
import '../../models/inventory_item_model.dart';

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
  });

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
      ];
}

class DashboardError extends DashboardState {
  final String message;
  const DashboardError(this.message);

  @override
  List<Object?> get props => [message];
}
