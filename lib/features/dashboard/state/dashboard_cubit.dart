import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'package:sunvine_scanner/data/models/inventory_item_model.dart';
import 'package:sunvine_scanner/core/logging/app_logger.dart';
import 'package:sunvine_scanner/data/services/dashboard_cache_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/features/dashboard/state/dashboard_state.dart';

class DashboardCubit extends Cubit<DashboardState> {
  static const _offlineMessage =
      'No internet connection. No saved stock is available.';

  final SupabaseService _supabaseService;
  final DashboardCacheService _cacheService;
  final bool Function()? _operatorEnded;
  late final Future<void> _restoreCache;
  late final AppLifecycleListener _lifecycle;
  StreamSubscription<bool>? _networkSubscription;
  Future<void>? _refresh;
  Completer<Map<String, dynamic>?>? _interruptedFetch;
  Timer? _retry;
  DashboardLoaded? _savedSnapshot;
  bool? _networkOnline;
  bool _refreshAgain = false;
  int _networkRevision = 0;

  DashboardCubit(
    this._supabaseService, {
    DashboardCacheService? cacheService,
    bool Function()? operatorEnded,
  })  : _cacheService = cacheService ??
            DashboardCacheService(_supabaseService.operatorId),
        _operatorEnded = operatorEnded,
        super(DashboardInitial()) {
    _restoreCache = _readCache();
    _lifecycle = AppLifecycleListener(
      onResume: () => loadStockSummary(afterWrite: true),
      onStateChange: (state) {
        if (state != AppLifecycleState.resumed) _retry?.cancel();
      },
    );
    if (Platform.isAndroid) {
      _networkSubscription = const EventChannel('sunvine/network')
          .receiveBroadcastStream()
          .cast<bool>()
          .listen(_onNetworkChange, onError: (Object error, StackTrace stack) {
        AppLogger.record(LogEvent.dashboardLoad, LogCategory.network, LogOutcome.failed, level: LogLevel.error, error: error);
        _networkOnline = null;
        _scheduleRetry();
      });
    }
  }

  Future<void> _readCache() async {
    final snapshot = await _cacheService.getCachedSummary();
    _savedSnapshot = snapshot;
    if (!isClosed && snapshot != null) emit(snapshot);
  }

  void _onNetworkChange(bool online) {
    if (isClosed || _networkOnline == online) return;
    final wasOffline = _networkOnline == false;
    _networkOnline = online;
    _retry?.cancel();
    if (!online) {
      _networkRevision++;
      _interruptedFetch?.complete(null);
      _interruptedFetch = null;
      _showOffline(_offlineMessage);
    } else {
      loadStockSummary(afterWrite: wasOffline);
    }
  }

  Future<void> _showOffline(String error) async {
    await _restoreCache;
    if (!isClosed) emit(_savedSnapshot ?? DashboardError(error));
  }

  void _scheduleRetry() {
    if (isClosed ||
        _networkOnline == false ||
        WidgetsBinding.instance.lifecycleState != AppLifecycleState.resumed ||
        _retry?.isActive == true) {
      return;
    }
    _retry = Timer(const Duration(seconds: 8), loadStockSummary);
  }

  Future<void> loadStockSummary({bool afterWrite = false}) {
    if (isClosed) return Future.value();
    _retry?.cancel();
    final running = _refresh;
    if (running != null) {
      if (afterWrite) _refreshAgain = true;
      return running;
    }

    return _refresh = Future<void>.microtask(() async {
      try {
        do {
          _refreshAgain = false;
          await _fetchStockSummary();
        } while (_refreshAgain && !isClosed);
      } finally {
        _refresh = null;
      }
    });
  }

  Future<void> _fetchStockSummary() async {
    await _restoreCache;
    if (isClosed) return;
    if (_networkOnline == false) {
      await _showOffline(_offlineMessage);
      return;
    }
    if (state is DashboardInitial) emit(DashboardLoading());

    final revision = _networkRevision;
    try {
      final summary = await _fetchWhileConnected();
      if (summary == null ||
          isClosed ||
          _refreshAgain ||
          revision != _networkRevision) {
        return;
      }
      if (summary.containsKey('error')) {
        final error = summary['error'] as String;
        if (summary['deactivated'] == true ||
            error.toLowerCase().contains('active scanner account required') ||
            error.toLowerCase().contains('deactivated')) {
          await _supabaseService.signOut();
          return;
        }
        AppLogger.record(LogEvent.dashboardLoad, LogCategory.ui, LogOutcome.failed, level: LogLevel.error, error: summary['cause']);
        await _showOffline(error);
        _scheduleRetry();
        return;
      }

      final snapshot = DashboardLoaded(
        totalPanels: summary['totalPanels'] as int,
        availablePanels: summary['availablePanels'] as int,
        dcrPanels: summary['dcrPanels'] as int,
        nonDcrPanels: summary['nonDcrPanels'] as int,
        dispatchedPanels: summary['dispatchedPanels'] as int,
        quarantinedPanels: (summary['quarantinedPanels'] as int?) ?? 0,
        damagedPanels: (summary['damagedPanels'] as int?) ?? 0,
        totalInverters: summary['totalInverters'] as int,
        availableInverters: summary['availableInverters'] as int,
        dispatchedInverters: summary['dispatchedInverters'] as int,
        quarantinedInverters: (summary['quarantinedInverters'] as int?) ?? 0,
        damagedInverters: (summary['damagedInverters'] as int?) ?? 0,
        brandBreakdown: summary['brandBreakdown'] as Map<String, dynamic>,
        allItems: (summary['allItems'] as List).cast<InventoryItemModel>(),
        cachedAt: DateTime.now().toUtc(),
      );
      if (await _cacheService.saveCachedSummary(snapshot)) {
        _savedSnapshot = snapshot.copyWith(isOfflineCached: true);
      }
      if (isClosed) return;
      if (_networkOnline == false) {
        await _showOffline(_offlineMessage);
      } else if (!_refreshAgain && revision == _networkRevision) {
        emit(snapshot);
      }
    } catch (error) {
      AppLogger.record(LogEvent.dashboardLoad, LogCategory.ui, LogOutcome.failed, level: LogLevel.error, error: error);
      if (!isClosed && !_refreshAgain && revision == _networkRevision) {
        await _showOffline('Could not refresh stock. Check your connection.');
        _scheduleRetry();
      }
    }
  }

  Future<Map<String, dynamic>?> _fetchWhileConnected() async {
    final interrupted = Completer<Map<String, dynamic>?>();
    _interruptedFetch = interrupted;
    try {
      return await Future.any([
        _supabaseService.getLiveStockSummary(
          isCurrent: () => identical(_interruptedFetch, interrupted),
        ),
        interrupted.future,
      ]).timeout(const Duration(seconds: 25));
    } finally {
      _interruptedFetch = null;
    }
  }

  @override
  Future<void> close() async {
    final clearCache = _operatorEnded?.call() ?? false;
    final refresh = _refresh;
    _lifecycle.dispose();
    _retry?.cancel();
    _interruptedFetch?.complete(null);
    _interruptedFetch = null;
    final cancellation = _networkSubscription?.cancel();
    await super.close();
    await cancellation;
    if (clearCache) {
      await refresh;
      _savedSnapshot = null;
      await _cacheService.clear();
    }
  }
}
