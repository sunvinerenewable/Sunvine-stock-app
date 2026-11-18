import 'package:flutter_bloc/flutter_bloc.dart';
import '../../services/supabase_service.dart';
import 'dashboard_state.dart';

class DashboardCubit extends Cubit<DashboardState> {
  final SupabaseService _supabaseService;
  int _refreshId = 0;

  DashboardCubit(this._supabaseService) : super(DashboardInitial());

  Future<void> loadStockSummary() async {
    if (isClosed) return;
    final refreshId = ++_refreshId;
    emit(DashboardLoading());
    try {
      final summary = await _supabaseService.getLiveStockSummary();
      if (isClosed || refreshId != _refreshId) return;
      if (summary.containsKey('error')) {
        emit(DashboardError(summary['error'] as String));
        return;
      }

      emit(DashboardLoaded(
        totalPanels: summary['totalPanels'] as int? ?? 0,
        availablePanels: summary['availablePanels'] as int? ?? 0,
        dcrPanels: summary['dcrPanels'] as int? ?? 0,
        nonDcrPanels: summary['nonDcrPanels'] as int? ?? 0,
        dispatchedPanels: summary['dispatchedPanels'] as int? ?? 0,
        totalInverters: summary['totalInverters'] as int? ?? 0,
        availableInverters: summary['availableInverters'] as int? ?? 0,
        dispatchedInverters: summary['dispatchedInverters'] as int? ?? 0,
        brandBreakdown: summary['brandBreakdown'] as Map<String, dynamic>? ?? {},
        allItems: summary['allItems'] ?? [],
      ));
    } catch (e) {
      if (!isClosed && refreshId == _refreshId) {
        emit(DashboardError(e.toString()));
      }
    }
  }
}
