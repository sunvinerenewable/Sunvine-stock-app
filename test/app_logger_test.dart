import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import 'package:sunvine_scanner/core/logging/app_logger.dart';

void main() {
  test('safe errors keep parent correlation with verbose disabled', () async {
    final output = <String>[];
    final completion = Completer<void>();
    AppLogger.capture((line) {
      output.add(line);
      completion.complete();
    }, () {
      final scan = AppLogger.operation();
      scan.run(() {
        final request = AppLogger.operation();
        AppLogger.record(
            LogEvent.scanCandidate, LogCategory.scanner, LogOutcome.started);
        AppLogger.record(
          LogEvent.stockLookup,
          LogCategory.network,
          LogOutcome.failed,
          level: LogLevel.error,
          operation: request,
          timed: true,
          error: const PostgrestException(
            message: 'secret-token SERIAL-000123',
            code: '23505',
            details: 'someone@example.com\nBearer credential',
          ),
        );
      });
    }, verbose: false);

    await completion.future;
    final line = output.single;
    final event = jsonDecode(line.substring('SUNVINE_EVENT '.length))
        as Map<String, dynamic>;
    expect(event['level'], 'ERROR');
    expect(event['error_code'], 'unique_conflict');
    expect(event['op_id'], matches(r'^o-\d+$'));
    expect(event['parent_id'], matches(r'^o-\d+$'));
    expect(event['op_id'], isNot(event['parent_id']));
    expect(event['root_id'], event['parent_id']);
    expect(event['elapsed_ms'], greaterThanOrEqualTo(0));
    expect(DateTime.parse(event['ts'] as String).isUtc, isTrue);
    expect(line, isNot(contains(RegExp(r'secret|SERIAL|example.com|Bearer'))));
  });

  test('suppression summary records safe counts and a non-warning level',
      () async {
    final completion = Completer<String>();
    AppLogger.capture(completion.complete, () {
      AppLogger.record(
          LogEvent.scanSuppression, LogCategory.scanner, LogOutcome.ignored,
          cooldown: 8, held: 22);
    });
    final line = await completion.future;
    final event = jsonDecode(line.substring('SUNVINE_EVENT '.length))
        as Map<String, dynamic>;
    expect(event['level'], 'DEBUG');
    expect(event['outcome'], 'ignored');
    expect(event['cooldown'], 8);
    expect(event['held_label'], 22);
  });

  test('framework failure is emitted once with sanitized details', () {
    final output = <String>[];
    AppLogger.capture(output.add, () {
      AppLogger.record(
          LogEvent.frameworkError, LogCategory.ui, LogOutcome.failed,
          level: LogLevel.error, error: StateError('sensitive barcode'));
    }, verbose: false);
    expect(output.single, contains('frameworkError'));
    expect(output.single, isNot(contains('sensitive barcode')));
  });

  test('postgrest P0001 business rule exception records code and error type', () async {
    final completion = Completer<String>();
    AppLogger.capture(completion.complete, () {
      AppLogger.record(
        LogEvent.databaseRpc,
        LogCategory.database,
        LogOutcome.failed,
        level: LogLevel.error,
        error: const PostgrestException(
          message: 'Serial 001 is already DISPATCHED.',
          code: 'P0001',
        ),
      );
    }, verbose: false);
    final line = await completion.future;
    final event = jsonDecode(line.substring('SUNVINE_EVENT '.length))
        as Map<String, dynamic>;
    expect(event['error_code'], 'business_rule_violation');
    expect(event['database_code'], 'P0001');
  });
}
