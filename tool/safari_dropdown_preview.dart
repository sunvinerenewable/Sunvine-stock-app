import 'package:flutter/widgets.dart';
import 'package:material_ui/material_ui.dart' as ui;
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

void main() => runApp(ui.MaterialApp(
      title: 'Sunvine Scanner Preview',
      theme: AppTheme.lightTheme.copyWith(platform: TargetPlatform.iOS),
      debugShowCheckedModeBanner: false,
      home: const _ScannerPreview(),
    ));

class _ScannerPreview extends StatefulWidget {
  const _ScannerPreview();

  @override
  State<_ScannerPreview> createState() => _ScannerPreviewState();
}

class _ScannerPreviewState extends State<_ScannerPreview> {
  String? _type = 'Solar panel';
  String? _brand;
  String? _capacity;
  String? _category;
  String? _supplier;

  @override
  Widget build(BuildContext context) {
    final isPanel = _type == 'Solar panel';
    return ui.Scaffold(
      appBar: ui.AppBar(
        title: Image.asset('assets/branding/sunvine-logo.png', height: 32),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 600),
              child: StockCard(
                width: double.infinity,
                shadowOpacity: 0.02,
                shadowBlurRadius: 10,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Text('Inward stock',
                        style: ui.Theme.of(context).textTheme.titleLarge),
                    const SizedBox(height: 8),
                    const Text('Dropdown preview with sample data'),
                    const SizedBox(height: 20),
                    AppDropdown<String>(
                      label: 'Item type',
                      value: _type,
                      options: const ['Solar panel', 'Inverter'],
                      onChanged: (value) => setState(() {
                        _type = value;
                        _brand = null;
                        _capacity = null;
                        _category = null;
                      }),
                    ),
                    const SizedBox(height: 16),
                    AppDropdown<String>(
                      label: 'Brand',
                      value: _brand,
                      hint: 'Select brand',
                      options: isPanel
                          ? const [
                              'Waaree',
                              'Adani',
                              'Vikram Solar',
                              'Tata',
                              'RenewSys',
                              'Saatvik'
                            ]
                          : const ['Vsole', 'Polycab', 'Deye'],
                      onChanged: (value) => setState(() => _brand = value),
                    ),
                    const SizedBox(height: 16),
                    AppDropdown<String>(
                      label: isPanel ? 'Wattage' : 'Capacity',
                      value: _capacity,
                      hint: 'Select capacity',
                      options: isPanel
                          ? const [
                              '540 Wp',
                              '550 Wp',
                              '575 Wp',
                              '580 Wp',
                              '600 Wp',
                              '620 Wp'
                            ]
                          : const [
                              '2.2 kW',
                              '3.3 kW',
                              '3.6 kW',
                              '4.2 kW',
                              '5.4 kW',
                              '6.0 kW'
                            ],
                      onChanged: (value) => setState(() => _capacity = value),
                    ),
                    if (isPanel) ...[
                      const SizedBox(height: 16),
                      AppDropdown<String>(
                        label: 'DCR type',
                        value: _category,
                        hint: 'Select type',
                        options: const ['DCR', 'Non-DCR'],
                        onChanged: (value) => setState(() => _category = value),
                      ),
                    ],
                    const SizedBox(height: 16),
                    AppDropdown<String>(
                      label: 'Supplier',
                      value: _supplier,
                      hint: 'Select supplier',
                      searchable: true,
                      options: const [
                        'Sample supplier A',
                        'Sample supplier B',
                        'Sample supplier C'
                      ],
                      onChanged: (value) => setState(() => _supplier = value),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
