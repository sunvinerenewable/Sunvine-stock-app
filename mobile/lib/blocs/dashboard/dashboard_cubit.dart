import 'package:flutter_bloc/flutter_bloc.dart';
import '../../services/supabase_service.dart';
import 'dashboard_state.dart';

class DashboardCubit extends Cubit<DashboardState> {
  final SupabaseService _supabaseService;
  Future<void>? _refresh;
  bool _refreshAfterWrite = false;

  DashboardCubit(this._supabaseService) : super(DashboardInitial());

  Future<void> loadStockSummary({bool afterWrite = false}) {
    if (isClosed) return Future.value();
    final running = _refresh;
    if (running != null) {
      if (afterWrite) _refreshAfterWrite = true;
      return running;
    }

    return _refresh = Future<void>.microtask(() async {
      try {
        do {
          _refreshAfterWrite = false;
          await _fetchStockSummary();
        } while (_refreshAfterWrite && !isClosed);
      } finally {
        _refresh = null;
      }
    });
  }

  Future<void> _fetchStockSummary() async {
    if (isClosed) return;
    if (state is! DashboardLoaded) emit(DashboardLoading());
    try {
      final summary = await _supabaseService.getLiveStockSummary();
      if (isClosed || _refreshAfterWrite) return;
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
        brandBreakdown:
            summary['brandBreakdown'] as Map<String, dynamic>? ?? {},
        allItems: summary['allItems'] ?? [],
      ));
    } catch (e) {
      if (!isClosed && !_refreshAfterWrite) {
        emit(DashboardError(e.toString()));
      }
    }
  }
}
