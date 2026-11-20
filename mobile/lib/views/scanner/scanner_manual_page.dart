import 'package:material_ui/material_ui.dart';

typedef _SetupCode = ({String id, String bars, String title, String? note});

// The digits are alternating bar and space widths in Code 128 modules.
// They preserve the complete symbols from the Calculas manual.
const _setupCodes = <String, List<_SetupCode>>{
  'Connection': [
    (
      id: 'bluetooth_hid',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141113231113233111232331112',
      title: 'Bluetooth HID mode',
      note: null
    ),
    (
      id: 'pair_bluetooth',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211223211222211142331112',
      title: 'Bluetooth pairing',
      note:
          'After scanning, select Barcode Scanner HID in Android Bluetooth settings.'
    ),
    (
      id: 'wireless_24g',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141113233112222113312331112',
      title: 'Wireless 2.4 GHz mode',
      note: 'Use this mode with the scanner’s USB receiver.'
    ),
    (
      id: 'pair_24g',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211223211222211142331112',
      title: 'Pair the 2.4 GHz receiver',
      note: 'Scan after selecting 2.4 GHz mode.'
    ),
    (
      id: 'usb_com',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141113231321134111312331112',
      title: 'USB COM mode',
      note: 'This can interrupt keyboard-style scan input.'
    ),
  ],
  'Sound': [
    (
      id: 'mute',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211222212311231222331112',
      title: 'Turn off scanner sound',
      note: null
    ),
    (
      id: 'volume_low',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211222132123221122331112',
      title: 'Low volume',
      note: null
    ),
    (
      id: 'volume_medium',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211222231122311132331112',
      title: 'Medium volume',
      note: null
    ),
    (
      id: 'volume_high',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211223121312133112331112',
      title: 'High volume',
      note: null
    ),
  ],
  'Transmission speed': [
    (
      id: 'fast',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141311231232211341112331112',
      title: 'Fast transmission',
      note: null
    ),
    (
      id: 'medium',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141311232232114121212331112',
      title: 'Medium transmission',
      note: null
    ),
    (
      id: 'slow',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141311232211322122222331112',
      title: 'Low-speed transmission',
      note: null
    ),
  ],
  'Sleep timer': [
    (
      id: 'sleep_30s',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142211321231221312222331112',
      title: '30 seconds',
      note: null
    ),
    (
      id: 'sleep_5m',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142211322211322313112331112',
      title: '5 minutes',
      note: null
    ),
    (
      id: 'sleep_10m',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142211322212312131312331112',
      title: '10 minutes',
      note: null
    ),
    (
      id: 'no_sleep',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142211322231124131112331112',
      title: 'No automatic sleep',
      note: null
    ),
    (
      id: 'sleep_now',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142211323112223111412331112',
      title: 'Sleep immediately',
      note: null
    ),
  ],
  'Scan terminator': [
    (
      id: 'cr',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211221313211113412331112',
      title: 'CR (Enter)',
      note: null
    ),
    (
      id: 'lf',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211221123132222212331112',
      title: 'LF (Line feed)',
      note: null
    ),
    (
      id: 'cr_lf',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211221321131222312331112',
      title: 'CR + LF',
      note: null
    ),
    (
      id: 'tab',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141113232232111112422331112',
      title: 'Tab',
      note: null
    ),
    (
      id: 'no_terminator',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122143211221323113212212331112',
      title: 'No terminator',
      note:
          'Keyboard-style scanning may require a terminator to submit the serial.'
    ),
  ],
  'Keyboard layout': [
    (
      id: 'usa',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212311231221231222331112',
      title: 'USA',
      note: null
    ),
    (
      id: 'german',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212311232213221122331112',
      title: 'German',
      note: null
    ),
    (
      id: 'french',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212312232112311132331112',
      title: 'French',
      note: null
    ),
    (
      id: 'spain',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212312211322133112331112',
      title: 'Spain',
      note: null
    ),
    (
      id: 'italy',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212312212311114222331112',
      title: 'Italy',
      note: null
    ),
    (
      id: 'japan',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212312132122211142331112',
      title: 'Japan',
      note: null
    ),
    (
      id: 'thai',
      bars:
          '2112141212232131131321132133111232212232112232111321131232211311234121212331112',
      title: 'Thai',
      note: null
    ),
    (
      id: 'portuguese_brazil',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212311311233212212331112',
      title: 'Portuguese (Brazil)',
      note: null
    ),
    (
      id: 'russian',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212311313211323112331112',
      title: 'Russian',
      note: null
    ),
    (
      id: 'international',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122142212312231124212112331112',
      title: 'International universal keyboard',
      note: null
    ),
  ],
  'Storage and upload': [
    (
      id: 'instant_upload',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141232211231224112122331112',
      title: 'Instant upload mode',
      note:
          'The gun sends each scan immediately. A failed transmission can lose that scan.'
    ),
    (
      id: 'storage_mode',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141232211232214113112331112',
      title: 'Storage mode',
      note: 'The gun keeps scans in its internal memory.'
    ),
    (
      id: 'stored_count',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141232213121311411222331112',
      title: 'Show total stored entries',
      note: 'Open a text field on the receiving device to read the result.'
    ),
    (
      id: 'upload_data',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141232212231123113212331112',
      title: 'Upload stored data',
      note:
          'Have the receiver ready to capture the scans. Uploaded entries remain in the gun until cleared.'
    ),
    (
      id: 'clear_storage',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141232213112221341112331112',
      title: 'Clear stored data',
      note:
          'Permanently deletes scans stored on the gun. Verify the upload first.'
    ),
  ],
  'Device information and reset': [
    (
      id: 'version',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141131412113133221122331112',
      title: 'Read version information',
      note: 'Open a text field on the receiving device to read the result.'
    ),
    (
      id: 'battery',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141232212132121123312331112',
      title: 'Check battery status',
      note: 'Open a text field on the receiving device to read the result.'
    ),
    (
      id: 'factory_reset',
      bars:
          '2112141312221312222131131112421122141411221313211341111412211122141131411113413123112331112',
      title: 'Restore factory settings',
      note:
          'Resets the scanner configuration. You may need to pair and configure it again.'
    ),
  ],
};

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

class _SetupBarcodePainter extends CustomPainter {
  const _SetupBarcodePainter(this.bars);

  static const _quietZone = 12;
  static const heightInModules = 30;
  final String bars;

  static int widthInModules(String bars) {
    var width = 2 * _quietZone;
    for (final digit in bars.codeUnits) {
      width += digit - 0x30;
    }
    return width;
  }

  @override
  void paint(Canvas canvas, Size size) {
    final module = size.width / widthInModules(bars);
    final ink = Paint()
      ..color = Colors.black
      ..isAntiAlias = false;
    var offset = _quietZone;
    for (var i = 0; i < bars.length; i++) {
      final width = bars.codeUnitAt(i) - 0x30;
      if (i.isEven) {
        canvas.drawRect(
          Rect.fromLTWH(
              offset * module, 2 * module, width * module, 26 * module),
          ink,
        );
      }
      offset += width;
    }
  }

  @override
  bool shouldRepaint(_SetupBarcodePainter oldDelegate) =>
      oldDelegate.bars != bars;
}
