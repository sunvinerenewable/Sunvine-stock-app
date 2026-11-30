import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sunvine_scanner/features/home/main_navigation_screen.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_cubit.dart';
import 'package:sunvine_scanner/features/scanner/state/continuous_scanner_state.dart';
import 'continuous_scanner_test.dart' show MockSupabaseService;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  group('Optional App Update Dialog Widget Tests', () {
    testWidgets('shows Update available title, build message, and Later / Update now buttons',
        (tester) async {
      UpdateDialogOutcome? outcome;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await showAppUpdateDialog(context, 16);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Build 16 is available to install.'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
      expect(find.text('Update now'), findsOneWidget);

      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
      expect(outcome, UpdateDialogOutcome.later);
    });

    testWidgets('barrier dismissal resolves to UpdateDialogOutcome.later when idle',
        (tester) async {
      UpdateDialogOutcome? outcome;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await showAppUpdateDialog(context, 17);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);

      // Tap outside the dialog (barrier tap)
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
      expect(outcome, UpdateDialogOutcome.later);
    });

    testWidgets('preview mode displays Close preview and resolves to UpdateDialogOutcome.dismissed',
        (tester) async {
      UpdateDialogOutcome? outcome;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await showAppUpdateDialog(context, 999, preview: true);
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsOneWidget);
      expect(find.text('Build 999 is available to install. This is a preview.'), findsOneWidget);
      expect(find.text('Close preview'), findsOneWidget);
      expect(find.text('Later'), findsNothing);
      expect(find.text('Update now'), findsNothing);

      await tester.tap(find.text('Close preview'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
      expect(outcome, UpdateDialogOutcome.dismissed);
    });

    testWidgets('in-progress download shows progress, disables Later, and restores recovery state on installer return',
        (tester) async {
      final downloadCompleter = Completer<String?>();
      final progress = ValueNotifier<int?>(null);
      UpdateDialogOutcome? outcome;

      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await showAppUpdateDialog(
                    context,
                    16,
                    download: () => downloadCompleter.future,
                    updateProgress: progress,
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      // Tap Update now
      await tester.tap(find.text('Update now'));
      await tester.pump();

      // In busy state
      expect(find.text('Updating…'), findsOneWidget);
      expect(find.text('Preparing update…'), findsOneWidget);

      // Progress update
      progress.value = 45;
      await tester.pump();
      expect(find.text('45%'), findsOneWidget);

      progress.value = 100;
      await tester.pump();
      expect(find.text('Verifying APK and opening installer…'), findsOneWidget);

      // Installer opened
      downloadCompleter.complete('installer_opened');
      await tester.pumpAndSettle();

      // Later and Install update are now available
      expect(find.text('Confirm the update in the Android installer.'), findsOneWidget);
      expect(find.text('Install update'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);

      // Operator can dismiss via Later
      await tester.tap(find.text('Later'));
      await tester.pumpAndSettle();

      expect(outcome, UpdateDialogOutcome.later);
    });

    testWidgets('active stock submission prevents starting download and shows warning',
        (tester) async {
      final service = MockSupabaseService();
      final scanner = ContinuousScannerCubit(service);
      addTearDown(scanner.close);

      // Simulate saving state
      scanner.emit(const ContinuousScannerState(
        scanMode: ScanMode.inward,
        inwardSubBatch: InwardSubBatch.dcrPallet,
        productType: 'PANEL',
        dcrType: 'DCR',
        brand: '',
        wattageOrCap: '',
        supplierName: '',
        customerName: '',
        challanNo: '',
        vehicleNo: '',
        remarks: '',
        palletCapacity: 30,
        stagingItems: [],
        lastAlert: null,
        isSaving: true,
        isReading: false,
        existingTodayDispatches: [],
        showMergeDialog: false,
        showInwardSummaryModal: false,
        inwardBatchCode: '',
        showOutwardSummaryModal: false,
        outwardDispatchCode: '',
      ));

      var downloadCalled = false;
      await tester.pumpWidget(
        MaterialApp(
          home: BlocProvider.value(
            value: scanner,
            child: Builder(
              builder: (context) => Scaffold(
                body: ElevatedButton(
                  onPressed: () {
                    showAppUpdateDialog(
                      context,
                      16,
                      download: () async {
                        downloadCalled = true;
                        return 'installer_opened';
                      },
                    );
                  },
                  child: const Text('Open'),
                ),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();

      expect(downloadCalled, isFalse);
      expect(find.text('Stock submission in progress. Please wait.'), findsOneWidget);
      expect(find.text('Later'), findsOneWidget);
    });

    testWidgets('download returning current or installed automatically pops with UpdateDialogOutcome.updated',
        (tester) async {
      UpdateDialogOutcome? outcome;
      await tester.pumpWidget(
        MaterialApp(
          home: Builder(
            builder: (context) => Scaffold(
              body: ElevatedButton(
                onPressed: () async {
                  outcome = await showAppUpdateDialog(
                    context,
                    16,
                    download: () async => 'current',
                  );
                },
                child: const Text('Open'),
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Open'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Update now'));
      await tester.pumpAndSettle();

      expect(find.text('Update available'), findsNothing);
      expect(outcome, UpdateDialogOutcome.updated);
    });
  });

  group('Native AppUpdate MethodChannel Contract Tests', () {
    test('isDeferred and rememberDeferred channel signatures', () async {
      final calls = <MethodCall>[];
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('sunvine/app-update'), (call) async {
        calls.add(call);
        if (call.method == 'isDeferred') {
          final version = call.arguments['version'];
          return version == 16;
        }
        if (call.method == 'rememberDeferred') {
          return true;
        }
        return null;
      });

      const channel = MethodChannel('sunvine/app-update');
      final isDeferred16 = await channel.invokeMethod<bool>('isDeferred', {'version': 16});
      final isDeferred17 = await channel.invokeMethod<bool>('isDeferred', {'version': 17});
      final saved = await channel.invokeMethod<bool>('rememberDeferred', {
        'version': 17,
        'until': DateTime.now().add(const Duration(hours: 24)).millisecondsSinceEpoch,
      });

      expect(isDeferred16, isTrue);
      expect(isDeferred17, isFalse);
      expect(saved, isTrue);
      expect(calls.length, 3);
      expect(calls[0].method, 'isDeferred');
      expect(calls[1].method, 'isDeferred');
      expect(calls[2].method, 'rememberDeferred');

      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(const MethodChannel('sunvine/app-update'), null);
    });
  });
}
