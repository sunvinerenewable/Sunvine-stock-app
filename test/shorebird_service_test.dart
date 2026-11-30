import 'package:flutter_test/flutter_test.dart';
import 'package:shorebird_code_push/shorebird_code_push.dart';
import 'package:sunvine_scanner/data/services/shorebird_service.dart';

class FakeShorebirdUpdater implements ShorebirdUpdater {
  FakeShorebirdUpdater({
    this.isAvailable = true,
    this.currentPatchNumber,
    this.updateStatus = UpdateStatus.upToDate,
  });

  @override
  final bool isAvailable;
  final int? currentPatchNumber;
  final UpdateStatus updateStatus;
  int updateCallCount = 0;

  @override
  Future<Patch?> readCurrentPatch() async {
    if (currentPatchNumber != null) {
      return Patch(number: currentPatchNumber!);
    }
    return null;
  }

  @override
  Future<Patch?> readNextPatch() async => null;

  @override
  Future<UpdateStatus> checkForUpdate({UpdateTrack? track}) async {
    return updateStatus;
  }

  @override
  Future<void> update({UpdateTrack? track}) async {
    updateCallCount++;
  }
}

void main() {
  group('ShorebirdService', () {
    test('reports Standard Build when updater is not available', () async {
      final fake = FakeShorebirdUpdater(isAvailable: false);
      final service = ShorebirdService(updater: fake);

      await service.init();
      expect(service.isAvailable, isFalse);
      expect(service.patchLabel, 'Standard Build');

      await service.checkForUpdatesInBackground();
      expect(fake.updateCallCount, 0);
    });

    test('reports Base Build (OTA Ready) when no patch installed yet', () async {
      final fake = FakeShorebirdUpdater(isAvailable: true, currentPatchNumber: null);
      final service = ShorebirdService(updater: fake);

      await service.init();
      expect(service.isAvailable, isTrue);
      expect(service.currentPatch, isNull);
      expect(service.patchLabel, 'Base Build (OTA Ready)');
    });

    test('reports Patch number when patch is active', () async {
      final fake = FakeShorebirdUpdater(isAvailable: true, currentPatchNumber: 3);
      final service = ShorebirdService(updater: fake);

      await service.init();
      expect(service.currentPatch, 3);
      expect(service.patchLabel, 'Patch 3 (OTA)');
    });

    test('downloads update in background when outdated', () async {
      final fake = FakeShorebirdUpdater(
        isAvailable: true,
        updateStatus: UpdateStatus.outdated,
      );
      final service = ShorebirdService(updater: fake);

      await service.checkForUpdatesInBackground();
      expect(fake.updateCallCount, 1);
      expect(service.hasChecked, isTrue);
    });

    test('does not download update when already up to date', () async {
      final fake = FakeShorebirdUpdater(
        isAvailable: true,
        updateStatus: UpdateStatus.upToDate,
      );
      final service = ShorebirdService(updater: fake);

      await service.checkForUpdatesInBackground();
      expect(fake.updateCallCount, 0);
      expect(service.hasChecked, isTrue);
    });
  });
}
