import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/anchored_menu_dialog.dart';

void main() {
  testWidgets(
      'AppDropdown displays label, selected value, and opens anchored menu on tap',
      (tester) async {
    String? selected = 'Growatt';
    final items = [
      const AppDropdownItem(value: 'Deye', label: 'Deye'),
      const AppDropdownItem(value: 'Growatt', label: 'Growatt'),
      const AppDropdownItem(value: 'Solis', label: 'Solis'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: StatefulBuilder(
              builder: (context, setState) {
                return AppDropdown<String>(
                  label: 'Brand',
                  value: selected,
                  items: items,
                  onChanged: (val) {
                    setState(() => selected = val);
                  },
                );
              },
            ),
          ),
        ),
      ),
    );

    // Initial label and selection check
    expect(find.text('Brand'), findsOneWidget);
    expect(find.text('Growatt'), findsOneWidget);

    // Tap to open menu
    await tester.tap(find.text('Growatt'));
    await tester.pumpAndSettle();

    // Menu should now show all items
    expect(find.text('Deye'), findsOneWidget);
    expect(find.text('Solis'), findsOneWidget);
    // Selected item has a checkmark icon
    expect(find.byIcon(LucideIcons.check), findsOneWidget);

    // Select 'Solis'
    await tester.tap(find.text('Solis'));
    await tester.pumpAndSettle();

    // Menu dismissed, new selection reflected
    expect(selected, 'Solis');
    expect(find.text('Solis'), findsOneWidget);
  });

  testWidgets('AppDropdown search filter filters list in realtime',
      (tester) async {
    String? selected = 'Adani Solar';
    final items = [
      const AppDropdownItem(value: 'Adani Solar', label: 'Adani Solar'),
      const AppDropdownItem(value: 'Growatt', label: 'Growatt'),
      const AppDropdownItem(value: 'Deye', label: 'Deye'),
      const AppDropdownItem(value: 'Solis', label: 'Solis'),
      const AppDropdownItem(value: 'Sungrow', label: 'Sungrow'),
      const AppDropdownItem(value: 'Waaree', label: 'Waaree'),
    ];

    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Padding(
            padding: const EdgeInsets.all(20),
            child: AppDropdown<String>(
              label: 'Brand',
              value: selected,
              items: items,
              searchable: true,
              onChanged: (_) {},
            ),
          ),
        ),
      ),
    );

    // Open dropdown
    await tester.tap(find.text('Adani Solar'));
    await tester.pumpAndSettle();

    // Find search field
    final searchFinder = find.byType(TextField);
    expect(searchFinder, findsOneWidget);

    // Type 'waa'
    await tester.enterText(searchFinder, 'waa');
    await tester.pumpAndSettle();

    expect(find.text('Waaree'), findsOneWidget);
    expect(find.text('Growatt'), findsNothing);
    expect(find.text('Deye'), findsNothing);
  });

  testWidgets('Outside drag closes the menu while inside drag scrolls options',
      (tester) async {
    String? selected = 'Option 1';
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: Padding(
          padding: const EdgeInsets.all(20),
          child: AppDropdown<String>(
            label: 'Brand',
            value: selected,
            options: List.generate(20, (index) => 'Option ${index + 1}'),
            searchable: false,
            onChanged: (value) => selected = value,
          ),
        ),
      ),
    ));

    await tester.tap(find.text('Option 1'));
    await tester.pumpAndSettle();
    final menu = find.byType(AnchoredMenuDialog<String>);
    expect(menu, findsOneWidget);

    await tester.drag(find.byType(ListView), const Offset(0, -150));
    await tester.pumpAndSettle();
    expect(menu, findsOneWidget);
    expect(find.text('Option 8'), findsOneWidget);

    await tester.dragFrom(const Offset(5, 250), const Offset(0, -100));
    await tester.pumpAndSettle();
    expect(menu, findsNothing);
    expect(selected, 'Option 1');
  });
}
