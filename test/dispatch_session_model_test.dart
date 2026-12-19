import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/models/dispatch_session_model.dart';

void main() {
  group('DispatchSessionModel.fromJson resilience tests', () {
    test('parses RPC commit_outward_dispatch_core response with session_id key', () {
      final rpcJson = {
        'session_id': 'DSP-20261127-CUS-783',
        'party_name': 'customer name',
        'dispatch_date': '2026-11-27',
        'challan_no': 'challan',
        'vehicle_no': 'vehicle',
        'total_panels': 7,
        'total_inverters': 0,
        'remarks': null,
        'location': 'Rajkot Site',
        'status': 'SUCCESS',
      };

      final model = DispatchSessionModel.fromJson(rpcJson);

      expect(model.id, equals('DSP-20261127-CUS-783'));
      expect(model.partyName, equals('customer name'));
      expect(model.dispatchDate, equals('2026-11-27'));
      expect(model.challanNo, equals('challan'));
      expect(model.vehicleNo, equals('vehicle'));
      expect(model.remarks, isNull);
      expect(model.location, equals('Rajkot Site'));
      expect(model.totalPanels, equals(7));
      expect(model.totalInverters, equals(0));
      expect(model.isMerged, isFalse);
    });

    test('parses table dispatch_sessions row with id and created_at', () {
      final tableJson = {
        'id': 'DSP-20261127-CUS-783',
        'party_name': 'customer name',
        'dispatch_date': '2026-11-27',
        'challan_no': null,
        'vehicle_no': null,
        'remarks': 'urgent',
        'total_panels': 7,
        'total_inverters': 0,
        'is_merged': true,
        'created_at': '2026-11-27T12:54:00.000Z',
      };

      final model = DispatchSessionModel.fromJson(tableJson);

      expect(model.id, equals('DSP-20261127-CUS-783'));
      expect(model.isMerged, isTrue);
      expect(model.remarks, equals('urgent'));
      expect(model.createdAt.year, equals(2026));
    });

    test('handles missing or null fields gracefully without crashing', () {
      final emptyJson = <String, dynamic>{};
      final model = DispatchSessionModel.fromJson(emptyJson);

      expect(model.id, equals(''));
      expect(model.partyName, equals(''));
      expect(model.dispatchDate, equals(''));
      expect(model.totalPanels, equals(0));
      expect(model.totalInverters, equals(0));
    });
  });
}
