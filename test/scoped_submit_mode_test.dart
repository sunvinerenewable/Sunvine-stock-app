import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';

void main() {
  test('signed-out inventory submissions require authentication', () async {
    final service = SupabaseService(operatorId: 'test');
    final denied = throwsA(isA<ScopedStockException>());
    await expectLater(service.commitInwardBatch(items: [], supplierName: 'A'), denied);
    await expectLater(service.commitOutwardDispatch(items: [], partyName: 'B'), denied);
  });
}
