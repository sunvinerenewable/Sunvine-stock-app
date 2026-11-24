import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

class ScanGuidePainterWidget extends StatelessWidget {
  final Rect guideRect;
  final Color? flashColor;
  final bool isActive;

  const ScanGuidePainterWidget({
    super.key,
    required this.guideRect,
    required this.flashColor,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: GuideOverlayPainter(
        guideRect: guideRect,
        flashColor: flashColor,
        isActive: isActive,
      ),
    );
  }
}

class GuideOverlayPainter extends CustomPainter {
  final Rect guideRect;
  final Color? flashColor;
  final bool isActive;

  GuideOverlayPainter({
    required this.guideRect,
    required this.flashColor,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // 1. Semi-transparent dark mask outside guide rect
    final screenPath =
        Path()..addRect(Rect.fromLTWH(0, 0, size.width, size.height));
    final holePath = Path()
      ..addRRect(
          RRect.fromRectAndRadius(guideRect, const Radius.circular(16)));
    final maskPath =
        Path.combine(PathOperation.difference, screenPath, holePath);

    final dimPaint = Paint()..color = Colors.black.withValues(alpha: 0.52);
    canvas.drawPath(maskPath, dimPaint);

    // 2. Corner Brackets (L-shaped)
    final cornerColor = flashColor ??
        (isActive
            ? AppTheme.primaryGreen
            : Colors.white.withValues(alpha: 0.45));

    final cornerPaint = Paint()
      ..color = cornerColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final left = guideRect.left;
    final top = guideRect.top;
    final right = guideRect.right;
    final bottom = guideRect.bottom;
    const arm = 26.0;

    // Top-left
    canvas.drawLine(Offset(left, top + arm), Offset(left, top), cornerPaint);
    canvas.drawLine(Offset(left, top), Offset(left + arm, top), cornerPaint);

    // Top-right
    canvas.drawLine(Offset(right - arm, top), Offset(right, top), cornerPaint);
    canvas.drawLine(Offset(right, top), Offset(right, top + arm), cornerPaint);

    // Bottom-left
    canvas.drawLine(
        Offset(left, bottom - arm), Offset(left, bottom), cornerPaint);
    canvas.drawLine(
        Offset(left, bottom), Offset(left + arm, bottom), cornerPaint);

    // Bottom-right
    canvas.drawLine(
        Offset(right - arm, bottom), Offset(right, bottom), cornerPaint);
    canvas.drawLine(
        Offset(right, bottom), Offset(right, bottom - arm), cornerPaint);

    // 3. Flash glow inside guide on scan
    if (flashColor != null) {
      final glowPaint = Paint()
        ..color = flashColor!.withValues(alpha: 0.18)
        ..style = PaintingStyle.fill;
      canvas.drawRRect(
        RRect.fromRectAndRadius(guideRect, const Radius.circular(16)),
        glowPaint,
      );
    }
  }

  @override
  bool shouldRepaint(GuideOverlayPainter old) =>
      old.guideRect != guideRect ||
      old.flashColor != flashColor ||
      old.isActive != isActive;
}
