import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';
import 'package:sunvine_scanner/data/services/pending_submission_store.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';

void main() {
  test('dispatch acknowledgement rejects malformed and mismatched receipts',
      () {
    const receipt = <String, dynamic>{
      'session_id': 'DSP-fixture',
      'party_name': 'Fixture customer',
      'dispatch_date': '2026-11-27',
      'total_panels': 7,
      'total_inverters': 0,
      'status': 'SUCCESS',
    };
    expect(DispatchSessionModel.fromReceipt(receipt, expectedCount: 7).id,
        'DSP-fixture');
    expect(() => DispatchSessionModel.fromReceipt(receipt, expectedCount: 6),
        throwsFormatException);
    expect(
        () => DispatchSessionModel.fromReceipt(
            Map<String, dynamic>.of(receipt)..remove('session_id'),
            expectedCount: 7),
        throwsFormatException);
    expect(
        () => DispatchSessionModel.fromReceipt(receipt,
            expectedCount: 7, expectedSessionId: 'DSP-other'),
        throwsFormatException);
  });

  test(
      'lost acknowledgement retains event and recovers without committing twice',
      () async {
    final directory =
        await Directory.systemTemp.createTemp('dispatch-journal-');
    final client = SupabaseClient('http://localhost:54321', 'fixture-key');
    addTearDown(() async {
      await client.dispose();
      await directory.delete(recursive: true);
    });
    const payload = <String, dynamic>{
      'p_session_id': 'DSP-fixture',
      'p_party_name': 'Fixture customer',
      'p_items': [
        {'serial_raw': '001', 'brand': 'Fixture'}
      ],
    };
    const receipt = <String, dynamic>{
      'session_id': 'DSP-fixture',
      'party_name': 'Fixture customer',
      'dispatch_date': '2026-11-27',
      'total_panels': 1,
      'total_inverters': 0,
      'status': 'SUCCESS',
    };
    String? eventId;
    var commits = 0;
    PendingSubmissionStore makeStore() => PendingSubmissionStore(
          operatorId: 'fixture',
          getAuthenticatedClient: () => client,
          getSupportDirectory: () async => directory,
          invokeRpc: (name, params) async {
            if (name == 'get_outward_dispatch_receipt') {
              expect(params['p_client_event_id'], eventId);
              return receipt;
            }
            commits++;
            eventId = params['p_client_event_id'] as String;
            return null; // Server committed, but its acknowledgement was unavailable.
          },
        );
    final first = makeStore();
    await first.saveDraft({'items': payload['p_items']});
    await expectLater(first.submit('commit_scoped_outward_dispatch', payload),
        throwsA(isA<DispatchConfirmationPending>()));
    expect(first.hasPendingSubmission, isTrue);
    expect(await first.loadDraft(), isNotNull);

    final restarted = makeStore();
    expect(await restarted.replayPendingSubmission(), isTrue);
    expect(restarted.recoveredDispatch?.id, 'DSP-fixture');
    expect(commits, 1);
    expect(await restarted.loadDraft(), isNotNull);

    // A second restart before UI acknowledgement uses the durable receipt.
    final again = makeStore();
    expect(await again.replayPendingSubmission(), isTrue);
    expect(again.recoveredDispatch?.id, 'DSP-fixture');
    await again.acknowledgeDispatch();
    expect(again.hasPendingSubmission, isFalse);
    expect(await again.loadDraft(), isNull);
    expect(await again.replayPendingSubmission(), isFalse);
    expect(commits, 1);
  });

  test('older backend retries the immutable request using the same event ID',
      () async {
    final directory = await Directory.systemTemp.createTemp('dispatch-replay-');
    final client = SupabaseClient('http://localhost:54321', 'fixture-key');
    addTearDown(() async {
      await client.dispose();
      await directory.delete(recursive: true);
    });
    const payload = <String, dynamic>{
      'p_session_id': 'DSP-fixture',
      'p_party_name': 'Fixture',
      'p_items': [
        {'serial_raw': '0001', 'brand': 'Fixture'}
      ],
    };
    Map<String, dynamic>? original;
    final store = PendingSubmissionStore(
      operatorId: 'fixture',
      getAuthenticatedClient: () => client,
      getSupportDirectory: () async => directory,
      invokeRpc: (name, params) async {
        if (name == 'get_outward_dispatch_receipt') {
          throw const PostgrestException(
              message: 'Unavailable', code: 'PGRST202');
        }
        if (original == null) {
          original = params;
          throw const SocketException('Connection interrupted');
        }
        expect(params, original);
        return const {
          'session_id': 'DSP-fixture',
          'party_name': 'Fixture',
          'dispatch_date': '2026-11-27',
          'total_panels': 1,
          'total_inverters': 0,
          'status': 'SUCCESS',
        };
      },
    );
    await expectLater(store.submit('commit_scoped_outward_dispatch', payload),
        throwsA(isA<DispatchConfirmationPending>()));
    await expectLater(
        store.submit('commit_scoped_outward_dispatch',
            Map<String, dynamic>.of(payload)..['p_party_name'] = 'Different'),
        throwsStateError);
    expect(store.hasPendingSubmission, isTrue);
    expect(await store.replayPendingSubmission(), isTrue);
    expect(store.recoveredDispatch?.id, 'DSP-fixture');
    await store.acknowledgeDispatch();
    expect(store.hasPendingSubmission, isFalse);
  });
}
