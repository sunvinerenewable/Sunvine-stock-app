import 'dart:async';
import 'dart:collection';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

enum LogLevel { debug, info, warning, error }

enum LogCategory {
  camera,
  scanner,
  network,
  database,
  performance,
  ui,
  lifecycle
}

enum LogOutcome {
  started,
  success,
  slow,
  failed,
  timeout,
  unavailable,
  ignored,
  duplicate,
  queued,
  verifying,
  verified,
  rejected,
  provisional,
  stale,
  fallback,
  notFound,
}

enum LogEvent {
  frameworkError,
  uncaughtError,
  appReady,
  supabaseInit,
  draftRestore,
  dashboardLoad,
  dashboardCache,
  partyLoad,
  partySave,
  brandLoad,
  brandSave,
  cameraRoute,
  cameraStart,
  cameraStop,
  cameraDispose,
  cameraLifecycle,
  cameraFirstCandidate,
  cameraError,
  scanSuppression,
  scanCandidate,
  scanIntake,
  scanVerification,
  scanAlert,
  stockLookup,
  stockLookupDecision,
  dispatchRpc,
  dispatchReconciliation,
  inwardLedger,
  outwardWrite,
  databaseRpc,
  stockSummary,
  inwardSave,
  dispatchSave,
  inwardExport,
  dispatchExport,
  feedbackSound,
  feedbackVibration,
  frames,
  appUpdateCheck,
  appUpdateLookup,
  appUpdateCache,
}

class LogOperation {
  LogOperation._(this.id, this.parent)
      : _startedUs = AppLogger._clock.elapsedMicroseconds;

  final int id;
  final LogOperation? parent;
  final int _startedUs;
  int get rootId => parent?.rootId ?? id;

  int get elapsedMs =>
      (AppLogger._clock.elapsedMicroseconds - _startedUs) ~/ 1000;

  T run<T>(T Function() action) =>
      runZoned(action, zoneValues: {AppLogger._operationKey: this});
}

class AppLogger {
  static const _enabled = bool.fromEnvironment(
    'SUNVINE_VERBOSE_LOGS',
    defaultValue: kDebugMode,
  );
  static const _operationKey = #sunvineLogOperation;
  static final _clock = Stopwatch()..start();
  static int _sequence = 0;
  static final _pending = Queue<
      ({
        LogLevel level,
        Map<String, Object> event,
        void Function(String) sink,
      })>();
  static const _maxPending = 256;
  static const _flushLimit = 32;
  static bool _scheduled = false;

  static bool get verbose => Zone.current[#sunvineVerbose] as bool? ?? _enabled;
  static LogOperation? get current =>
      Zone.current[_operationKey] as LogOperation?;
  static LogOperation operation({LogOperation? parent}) =>
      LogOperation._(++_sequence, parent ?? current);

  @visibleForTesting
  static T capture<T>(void Function(String) sink, T Function() action,
          {bool verbose = true}) =>
      runZoned(action, zoneValues: {
        #sunvineSink: sink,
        #sunvineVerbose: verbose,
      });

  static Future<T> measure<T>(
      LogEvent event, LogCategory category, Future<T> Function() action) async {
    final op = operation();
    try {
      final result = await op.run(action);
      record(event, category, LogOutcome.success, operation: op, timed: true);
      return result;
    } catch (error, stackTrace) {
      record(event, category,
          error is TimeoutException ? LogOutcome.timeout : LogOutcome.failed,
          level: LogLevel.error, operation: op, error: error,
          stackTrace: stackTrace, timed: true);
      rethrow;
    }
  }

  static String? errorCode(Object? error) {
    if (error == null) return null;
    if (error is TimeoutException) return 'transport_timeout';
    if (error is SocketException) return 'connection_failed';
    if (error is MissingPluginException) return 'platform_channel_unavailable';
    if (error is PlatformException) return 'platform_channel_failed';
    if (error is FunctionException) {
      return 'edge_function_http_${error.status}';
    }
    if (error is MobileScannerException) {
      return switch (error.errorCode) {
        MobileScannerErrorCode.permissionDenied => 'camera_permission_denied',
        MobileScannerErrorCode.controllerAlreadyInitialized =>
          'camera_already_started',
        MobileScannerErrorCode.genericError => switch (
              error.errorDetails?.message) {
            'Called start() while already started' => 'camera_already_started',
            'Error occurred when setting up camera!' => 'camera_setup_failed',
            'No camera found or failed to open camera!' => 'camera_open_failed',
            _ => 'camera_plugin_error',
          },
        _ => 'camera_plugin_error',
      };
    }
    if (error is PostgrestException) {
      return switch (error.code) {
        '23505' => 'unique_conflict',
        '23502' => 'missing_required_value',
        '42501' => switch (error.message) {
            'Active scanner account required' => 'active_scanner_required',
            'Sign in required' => 'sign_in_required',
            'Project stock access denied' => 'project_stock_access_denied',
            'Export warehouse access denied' => 'export_warehouse_access_denied',
            _ => 'permission_denied',
          },
        '42883' || 'PGRST202' => 'rpc_not_available',
        'P0001' => 'business_rule_violation',
        _ => 'database_request_failed',
      };
    }
    if (error is FlutterError) return 'flutter_framework_error';
    if (error is TypeError) return 'runtime_type_error';
    if (error is FormatException) return 'response_format_error';
    if (error is FileSystemException) return 'local_storage_error';
    return 'unexpected_error';
  }

  static void record(
    LogEvent event,
    LogCategory category,
    LogOutcome outcome, {
    LogLevel level = LogLevel.debug,
    LogOperation? operation,
    Object? error,
    StackTrace? stackTrace,
    bool timed = false,
    int? cooldown,
    int? held,
    int? busy,
    int? frames,
    int? maxFrameMs,
    int? installedBuild,
    int? requiredBuild,
    bool slow = false,
    String? barcodeFormat,
    int? candidateCount,
    bool? hasCorners,
  }) {
    if (!verbose && level.index < LogLevel.warning.index) return;
    try {
      final op = operation ?? current;
      final code = errorCode(error);
      final databaseCode = error is PostgrestException ? error.code : null;
      final elapsed = timed ? op?.elapsedMs : null;
      final stackFrames = stackTrace == null ? const <String>[] :
          RegExp(r'package:sunvine_scanner/[\w/]+\.dart:\d+(?::\d+)?')
              .allMatches(stackTrace.toString())
              .take(6).map((match) => match.group(0)!).toList();
      final entry = <String, Object>{
        'v': 1,
        'ts': DateTime.now().toUtc().toIso8601String(),
        'level': level.name.toUpperCase(),
        'category': category.name.toUpperCase(),
        'event': event.name,
        'outcome': outcome.name,
        if (op != null) 'op_id': 'o-${op.id}',
        if (op != null) 'root_id': 'o-${op.rootId}',
        if (op?.parent != null) 'parent_id': 'o-${op!.parent!.id}',
        if (elapsed != null) 'elapsed_ms': elapsed,
        if (code != null) 'error_code': code,
        if (stackFrames.isNotEmpty) 'stack_frames': stackFrames,
        if (databaseCode != null &&
            RegExp(r'^(?:[0-9A-Z]{5}|PGRST[0-9]{3})$')
                .hasMatch(databaseCode))
          'database_code': databaseCode,
        if (cooldown != null) 'cooldown': cooldown,
        if (held != null) 'held_label': held,
        if (busy != null) 'busy': busy,
        if (frames != null) 'frames': frames,
        if (maxFrameMs != null) 'max_frame_ms': maxFrameMs,
        if (installedBuild != null) 'installed_build': installedBuild,
        if (requiredBuild != null) 'required_build': requiredBuild,
        if (slow) 'slow': true,
        if (barcodeFormat != null) 'barcode_format': barcodeFormat,
        if (candidateCount != null) 'candidate_count': candidateCount,
        if (hasCorners != null) 'has_corners': hasCorners,
      };
      final sink = Zone.current[#sunvineSink] as void Function(String)? ??
          debugPrintSynchronously;
      // Uncaught errors may precede isolate shutdown, so report them immediately.
      if (event == LogEvent.frameworkError || event == LogEvent.uncaughtError) {
        sink('SUNVINE_EVENT ${jsonEncode(entry)}');
        return;
      }
      if (_pending.length >= _maxPending) {
        if (level.index < LogLevel.warning.index) return;
        final oldest = _pending.first;
        if (level.index < oldest.level.index) return;
        _pending.removeFirst();
      }
      _pending.add((level: level, event: entry, sink: sink));
      if (!_scheduled) {
        _scheduled = true;
        Zone.root.run(() => Timer.run(_flush));
      }
    } catch (_) {
      // Diagnostics are best effort and must not change application behavior.
    }
  }

  static void _flush() {
    for (var count = 0; count < _flushLimit && _pending.isNotEmpty; count++) {
      final record = _pending.removeFirst();
      try {
        record.sink('SUNVINE_EVENT ${jsonEncode(record.event)}');
      } catch (_) {
        // Continue draining if the host sink is unavailable.
      }
    }
    _scheduled = _pending.isNotEmpty;
    if (_scheduled) Timer.run(_flush);
  }
}
