import 'package:material_ui/material_ui.dart';

class SetupBarcodePainter extends CustomPainter {
  const SetupBarcodePainter(this.bars);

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
  bool shouldRepaint(SetupBarcodePainter oldDelegate) =>
      oldDelegate.bars != bars;
}
