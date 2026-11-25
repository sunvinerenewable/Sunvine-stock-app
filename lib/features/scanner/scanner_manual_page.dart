import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/features/scanner/scanner_setup_codes.dart';
import 'package:sunvine_scanner/features/scanner/setup_barcode_painter.dart';

typedef _SetupCode = SetupCode;
const _setupCodes = setupCodes;
typedef _SetupBarcodePainter = SetupBarcodePainter;

class ScannerManualPage extends StatelessWidget {
  const ScannerManualPage({super.key});

  Future<void> _openCode(BuildContext context, _SetupCode code) async {
    if (code.id == 'clear_storage' || code.id == 'factory_reset') {
      final reveal = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(code.title),
          content: Text(code.note!),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Show barcode'),
            ),
          ],
        ),
      );
      if (reveal != true || !context.mounted) return;
    }
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => _SetupCodePage(code: code)),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Scanner Manual')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(8, 4, 8, 12),
              child: Text(
                  'Choose a setting, then scan its barcode with your Calculas gun.'),
            ),
            for (final section in _setupCodes.entries)
              ExpansionTile(
                title: Text(section.key),
                children: [
                  for (final code in section.value)
                    ListTile(
                      title: Text(code.title),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => _openCode(context, code),
                    ),
                ],
              ),
            const ExpansionTile(
              title: Text('Indicator lights'),
              children: [
                ListTile(
                  title: Text('Solid red'),
                  subtitle: Text('Charging in progress.'),
                ),
                ListTile(
                  title: Text('Red light off'),
                  subtitle: Text('Fully charged or disconnected from power.'),
                ),
                ListTile(
                  title: Text('Flashing red'),
                  subtitle:
                      Text('The battery is missing or installed incorrectly.'),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _SetupCodePage extends StatelessWidget {
  const _SetupCodePage({required this.code});

  final _SetupCode code;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Setup barcode')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(16),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Text(
                    code.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 24),
                  ColoredBox(
                    color: Colors.white,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 12),
                      child: Semantics(
                        image: true,
                        label: '${code.title} configuration barcode',
                        child: AspectRatio(
                          aspectRatio: _SetupBarcodePainter.widthInModules(
                                code.bars,
                              ) /
                              _SetupBarcodePainter.heightInModules,
                          child: CustomPaint(
                            painter: _SetupBarcodePainter(code.bars),
                          ),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  const Text(
                    'Point the gun at this barcode and press its trigger.',
                    textAlign: TextAlign.center,
                  ),
                  if (code.note != null) ...[
                    const SizedBox(height: 8),
                    Text(code.note!, textAlign: TextAlign.center),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
