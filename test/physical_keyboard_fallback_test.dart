import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/shared/widgets/physical_keyboard_fallback.dart';

void main() {
  const decoration = InputDecoration(
      suffixIcon: ScannerKeyboardButton(),
      suffixIconConstraints: BoxConstraints());
  const channel = MethodChannel('sunvine/keyboard');
  Finder fallbackKey(String label) =>
      find.byKey(ValueKey('fallback-key:$label'));
  final hide = fallbackKey('Hide');
  final launcher = find.byTooltip('Open virtual keyboard');
  late bool connected;

  setUp(() {
    connected = true;
    final messenger =
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'hasScannerKeyboard');
      return connected;
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
  });

  Future<void> mount(WidgetTester tester, Widget body) => tester.pumpWidget(
        MaterialApp(
          builder: (context, child) => PhysicalKeyboardFallback(child: child!),
          home: Scaffold(body: body),
        ),
      );

  Future<void> waitForFallback(WidgetTester tester) async {
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 450));
    await tester.pumpAndSettle();
  }

  Future<void> press(WidgetTester tester, String key) async {
    final labeledKey = fallbackKey(key);
    await tester
        .tap(labeledKey.evaluate().isEmpty ? find.text(key) : labeledKey);
    await tester.pump();
  }

  Future<void> openFallback(WidgetTester tester) async {
    expect(hide, findsNothing);
    await tester.tap(launcher);
    await tester.pumpAndSettle();
    expect(hide, findsOneWidget);
  }

  testWidgets('replaces selections and submits through the text field', (
    tester,
  ) async {
    final controller = TextEditingController(text: '0012');
    addTearDown(controller.dispose);
    String? submitted;
    final form = GlobalKey<FormState>();

    await mount(
      tester,
      Form(
        key: form,
        child: TextFormField(
          decoration: decoration,
          controller: controller,
          inputFormatters: [LengthLimitingTextInputFormatter(6)],
          validator: (value) => value == '00A- 7' ? null : 'Invalid serial',
          onFieldSubmitted: (value) {
            if (form.currentState!.validate()) submitted = value;
          },
        ),
      ),
    );
    expect(hide, findsNothing);
    await tester.tap(find.byType(TextFormField));
    await waitForFallback(tester);
    await openFallback(tester);
    controller.selection = const TextSelection(baseOffset: 4, extentOffset: 2);
    await press(tester, 'Shift');
    await press(tester, 'A');
    await press(tester, '#+=');
    await press(tester, '-');
    await press(tester, 'Space');
    await press(tester, 'ABC');
    await tester.longPress(fallbackKey('U'));
    await tester.pump();
    await tester.longPress(fallbackKey('I'));
    await tester.pump();
    expect(controller.text, '00A- 7');
    await press(tester, 'Delete');
    expect(controller.text, '00A- ');
    await press(tester, '#+=');
    await press(tester, '7');
    await press(tester, 'Done');
    expect(submitted, '00A- 7');
    expect(hide, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('holding backspace repeats until release or empty',
      (tester) async {
    final controller = TextEditingController(text: '1234567890');
    addTearDown(controller.dispose);
    await mount(
        tester, TextField(controller: controller, decoration: decoration));
    await tester.tap(find.byType(TextField));
    await waitForFallback(tester);
    await openFallback(tester);
    controller.selection = const TextSelection.collapsed(offset: 10);

    final keyCenter = tester.getCenter(fallbackKey('Delete'));
    final firstHold = await tester.startGesture(keyCenter);
    await tester.pump(const Duration(milliseconds: 650));
    await firstHold.up();
    final remaining = controller.text;
    expect(remaining.length, inExclusiveRange(0, 9));
    await tester.pump(const Duration(milliseconds: 500));
    expect(controller.text, remaining);

    final secondHold = await tester.startGesture(keyCenter);
    await tester.pump(const Duration(seconds: 2));
    expect(controller.text, isEmpty);
    await secondHold.up();
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('waits for hardware and updates when it disconnects', (
    tester,
  ) async {
    connected = false;
    await mount(
      tester,
      const Column(
        children: [
          TextField(decoration: decoration),
          TextField(decoration: decoration),
        ],
      ),
    );
    final first = find.byType(TextField).first;
    await tester.tap(first);
    await waitForFallback(tester);
    expect(hide, findsNothing);
    expect(launcher, findsNothing);
    connected = true;
    await tester.pump(const Duration(seconds: 1));
    expect(launcher, findsOneWidget);
    expect(find.descendant(of: first, matching: launcher), findsOneWidget);
    await openFallback(tester);
    connected = false;
    await tester.pump(const Duration(seconds: 1));
    expect(hide, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('platform text input and submit work while fallback is visible',
      (tester) async {
    String? submitted;
    await mount(
        tester,
        TextField(
            decoration: decoration, onSubmitted: (value) => submitted = value));
    await tester.tap(find.byType(TextField));
    await waitForFallback(tester);
    await openFallback(tester);

    tester.testTextInput.enterText('00aB12');
    await tester.testTextInput.receiveAction(TextInputAction.done);
    await tester.pump();
    expect(submitted, '00aB12');
    expect(hide, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('system keyboard takes over and dismissal lasts until blur', (
    tester,
  ) async {
    final focus = FocusNode();
    addTearDown(focus.dispose);
    await mount(tester, TextField(decoration: decoration, focusNode: focus));
    await tester.tap(find.byType(TextField));
    await waitForFallback(tester);
    await openFallback(tester);

    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    addTearDown(tester.view.resetViewInsets);
    await tester.pump();
    expect(hide, findsNothing);
    expect(launcher, findsNothing);
    tester.view.resetViewInsets();
    await tester.pump(const Duration(seconds: 1));
    expect(hide, findsNothing);
    focus.unfocus();
    await tester.pump();
    tester.view.viewInsets = const FakeViewPadding(bottom: 200);
    await tester.tap(find.byType(TextField));
    await waitForFallback(tester);
    expect(hide, findsNothing);

    focus.unfocus();
    await tester.pump();
    tester.view.resetViewInsets();
    await tester.tap(find.byType(TextField));
    await waitForFallback(tester);
    await openFallback(tester);
    await press(tester, 'Hide');
    expect(hide, findsNothing);
    expect(focus.hasPrimaryFocus, isTrue);
    await openFallback(tester);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets(
      'keeps a focused field visible in a short dialog and hides on exit', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 1;
    tester.view.physicalSize = const Size(320, 360);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.view.resetPhysicalSize);
    final controller = TextEditingController();
    addTearDown(controller.dispose);
    await mount(
      tester,
      Builder(
        builder: (context) => TextButton(
          onPressed: () => showDialog<void>(
            context: context,
            builder: (context) => AlertDialog(
              scrollable: true,
              title: const Text('Edit Serial'),
              content: Column(
                children: [
                  const SizedBox(height: 230),
                  TextField(
                      decoration: decoration,
                      autofocus: true,
                      controller: controller),
                ],
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: const Text('Cancel'),
                ),
              ],
            ),
          ),
          child: const Text('Open'),
        ),
      ),
    );
    await tester.tap(find.text('Open'));
    await tester.pumpAndSettle();
    await waitForFallback(tester);
    await openFallback(tester);
    expect(find.byType(EditableText).hitTestable(), findsOneWidget);
    await press(tester, 'a');
    expect(controller.text, 'a');
    await press(tester, 'Cancel');
    await tester.pumpAndSettle();
    expect(hide, findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
