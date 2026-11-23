import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/services/supabase_service.dart';

void main() {
  test('release rollout flags default to false', () {
    if (!const bool.hasEnvironment('SCOPED_MODE')) {
      expect(SupabaseService.scopedMode, isFalse);
    }
    if (!const bool.hasEnvironment('ENABLE_MASTER_EXCEL')) {
      expect(SupabaseService.masterExcelEnabled, isFalse);
    }
  });

  test('scoped submits require login and legacy mode uses existing writer',
      () async {
    final service = SupabaseService.withoutSignIn();
    final inbound =
        service.commitInwardBatch(items: [], supplierName: 'Supplier');
    final outbound =
        service.commitOutwardDispatch(items: [], partyName: 'Customer');
    await Future.wait([
      expectLater(
          inbound,
          throwsA(predicate<Object>((error) => error.toString().contains(
                SupabaseService.scopedMode
                    ? 'Stock receiving is unavailable for this account'
                    : 'Supabase not initialized',
              )))),
      expectLater(
          outbound,
          throwsA(predicate<Object>((error) => error.toString().contains(
                SupabaseService.scopedMode
                    ? 'Stock dispatch is unavailable for this account'
                    : 'Select a customer and add stock',
              )))),
    ]);
  });
}
