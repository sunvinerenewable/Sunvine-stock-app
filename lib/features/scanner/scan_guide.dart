import 'package:material_ui/material_ui.dart';

class ScanGuidePainterWidget extends StatelessWidget {
  final Rect guideRect;
  final Color flashColor;
  final double flashStrength;
  final bool isActive;

  const ScanGuidePainterWidget({
    super.key,
    required this.guideRect,
    required this.flashColor,
    required this.flashStrength,
    required this.isActive,
  });

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: GuideOverlayPainter(
        guideRect: guideRect,
        flashColor: flashColor,
        flashStrength: flashStrength,
        isActive: isActive,
      ),
    );
  }
}

class GuideOverlayPainter extends CustomPainter {
  final Rect guideRect;
  final Color flashColor;
  final double flashStrength;
  final bool isActive;

  GuideOverlayPainter({
    required this.guideRect,
    required this.flashColor,
    required this.flashStrength,
    required this.isActive,
  });

  @override
  void paint(Canvas canvas, Size size) {
    const cornerRadius = 22.0;
    final rrect = RRect.fromRectAndRadius(
      guideRect,
      const Radius.circular(cornerRadius),
    );

    // 1. Soft dark scrim outside the scan window
    final maskPath = Path()
      ..fillType = PathFillType.evenOdd
      ..addRect(Offset.zero & size)
      ..addRRect(rrect);

    final dimPaint = Paint()..color = Colors.black.withValues(alpha: 0.48);
    canvas.drawPath(maskPath, dimPaint);

    // 2. Subtle hairline frame so the scan boundary stays clear on dark scenes
    final framePaint = Paint()
      ..color = Colors.white.withValues(alpha: isActive ? 0.20 : 0.10)
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;
    canvas.drawRRect(rrect, framePaint);

    // 3. Crisp luminous white corner arcs (tints smoothly to flashColor on scan)
    final idleColor =
        isActive ? Colors.white : Colors.white.withValues(alpha: 0.45);
    final cornerColor = Color.lerp(idleColor, flashColor, flashStrength)!;

    final cornerPaint = Paint()
      ..color = cornerColor
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;

    final left = guideRect.left;
    final top = guideRect.top;
    final right = guideRect.right;
    final bottom = guideRect.bottom;
    const arm = 22.0;
    const r = cornerRadius;

    final corners = Path()
      // Top-left
      ..moveTo(left, top + r + arm)
      ..lineTo(left, top + r)
      ..arcToPoint(
        Offset(left + r, top),
        radius: const Radius.circular(r),
      )
      ..lineTo(left + r + arm, top)
      // Top-right
      ..moveTo(right - r - arm, top)
      ..lineTo(right - r, top)
      ..arcToPoint(
        Offset(right, top + r),
        radius: const Radius.circular(r),
      )
      ..lineTo(right, top + r + arm)
      // Bottom-right
      ..moveTo(right, bottom - r - arm)
      ..lineTo(right, bottom - r)
      ..arcToPoint(
        Offset(right - r, bottom),
        radius: const Radius.circular(r),
      )
      ..lineTo(right - r - arm, bottom)
      // Bottom-left
      ..moveTo(left + r + arm, bottom)
      ..lineTo(left + r, bottom)
      ..arcToPoint(
        Offset(left, bottom - r),
        radius: const Radius.circular(r),
      )
      ..lineTo(left, bottom - r - arm);

    canvas.drawPath(corners, cornerPaint);

    // 4. Soft flash glow inside guide on scan feedback
    if (flashStrength > 0) {
      final glowPaint = Paint()
        ..color = flashColor.withValues(alpha: 0.16 * flashStrength)
        ..style = PaintingStyle.fill;
      canvas.drawRRect(rrect, glowPaint);
    }
  }

  @override
  bool shouldRepaint(GuideOverlayPainter old) =>
      old.guideRect != guideRect ||
      old.flashColor != flashColor ||
      old.flashStrength != flashStrength ||
      old.isActive != isActive;
}
