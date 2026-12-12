import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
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
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.bgGrouped,
      appBar: AppBar(
        title: const Text('Scanner Manual'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: colors.separator),
        ),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 14),
              child: Text(
                'Choose a setting, then scan its barcode with your Calculas gun.',
                style: TextStyle(
                  fontSize: 14,
                  color: colors.labelSecondary,
                ),
              ),
            ),
            for (final section in _setupCodes.entries) ...[
              Container(
                margin: const EdgeInsets.only(bottom: 10),
                decoration: BoxDecoration(
                  color: colors.bgCell,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: colors.separator),
                ),
                clipBehavior: Clip.antiAlias,
                child: ExpansionTile(
                  shape: const Border(),
                  collapsedShape: const Border(),
                  title: Text(
                    section.key,
                    style: TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                      color: colors.label,
                    ),
                  ),
                  children: [
                    for (final code in section.value) ...[
                      Divider(height: 1, color: colors.separator),
                      ListTile(
                        minTileHeight: 48,
                        title: Text(
                          code.title,
                          style: TextStyle(fontSize: 14, color: colors.label),
                        ),
                        trailing: Icon(
                          Icons.chevron_right,
                          color: colors.labelSecondary,
                        ),
                        onTap: () => _openCode(context, code),
                      ),
                    ],
                  ],
                ),
              ),
            ],
            Container(
              decoration: BoxDecoration(
                color: colors.bgCell,
                borderRadius: BorderRadius.circular(AppRadius.control),
                border: Border.all(color: colors.separator),
              ),
              clipBehavior: Clip.antiAlias,
              child: ExpansionTile(
                shape: const Border(),
                collapsedShape: const Border(),
                title: Text(
                  'Indicator lights',
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                    color: colors.label,
                  ),
                ),
                children: [
                  Divider(height: 1, color: colors.separator),
                  ListTile(
                    title: Text('Solid red',
                        style: TextStyle(color: colors.label)),
                    subtitle: Text('Charging in progress.',
                        style: TextStyle(color: colors.labelSecondary)),
                  ),
                  Divider(height: 1, color: colors.separator),
                  ListTile(
                    title: Text('Red light off',
                        style: TextStyle(color: colors.label)),
                    subtitle: Text('Fully charged or disconnected from power.',
                        style: TextStyle(color: colors.labelSecondary)),
                  ),
                  Divider(height: 1, color: colors.separator),
                  ListTile(
                    title: Text('Flashing red',
                        style: TextStyle(color: colors.label)),
                    subtitle: Text(
                        'The battery is missing or installed incorrectly.',
                        style: TextStyle(color: colors.labelSecondary)),
                  ),
                ],
              ),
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
    final colors = AppColors.of(context);
    return Scaffold(
      backgroundColor: colors.bgGrouped,
      appBar: AppBar(
        title: const Text('Setup barcode'),
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(1),
          child: Divider(height: 1, thickness: 1, color: colors.separator),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(20),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 720),
              child: Column(
                children: [
                  Text(
                    code.title,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  const SizedBox(height: 24),
                  // Keep setup barcode strictly black-on-white with a generous quiet zone in both light and dark modes.
                  Container(
                    decoration: BoxDecoration(
                      color: Colors.white,
                      borderRadius: BorderRadius.circular(AppRadius.control),
                      border: Border.all(color: colors.separator),
                    ),
                    padding: const EdgeInsets.symmetric(
                      horizontal: 12,
                      vertical: 16,
                    ),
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
                  const SizedBox(height: 16),
                  Text(
                    'Point the gun at this barcode and press its trigger.',
                    textAlign: TextAlign.center,
                    style: TextStyle(fontSize: 14, color: colors.label),
                  ),
                  if (code.note != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      code.note!,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 13,
                        color: colors.labelSecondary,
                      ),
                    ),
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
