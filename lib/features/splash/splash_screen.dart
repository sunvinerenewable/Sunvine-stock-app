import 'dart:ui' show lerpDouble;

import 'package:material_ui/material_ui.dart';

import 'package:sunvine_scanner/app/theme.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({
    super.key,
    required this.onReady,
    required this.onComplete,
  });

  final VoidCallback onReady;
  final VoidCallback onComplete;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen>
    with SingleTickerProviderStateMixin {
  static const _mark = AssetImage(
    'android/app/src/main/res/drawable-nodpi/sunvine_launcher_foreground.png',
  );
  static const _background = Color(0xFFF2F2F7);

  late final _motion = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 1040),
  );
  bool _started = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    _playIntro(reduceMotion);
  }

  Future<void> _playIntro(bool reduceMotion) async {
    await precacheImage(_mark, context);
    if (!mounted) return;
    // Release the Android splash once Flutter can paint the same complete mark.
    widget.onReady();
    await WidgetsBinding.instance.endOfFrame;
    if (!mounted) return;
    try {
      if (!reduceMotion) await _motion.forward().orCancel;
    } on TickerCanceled {
      return;
    }
    if (mounted) widget.onComplete();
  }

  @override
  void dispose() {
    _motion.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final bg = isDark ? const Color(0xFF000000) : _background;
    return ColoredBox(
      color: bg,
      child: Center(
        child: Semantics(
          label: 'Sunvine Scanner is starting',
          child: FittedBox(
            fit: BoxFit.scaleDown,
            child: SizedBox.square(
              dimension: 288,
              child: RepaintBoundary(
                child: AnimatedBuilder(
                  animation: _motion,
                  child: const Image(image: _mark, excludeFromSemantics: true),
                  builder: (context, mark) {
                    final time = _motion.value;
                    if (time == 0 || time == 1) return mark!;
                    final open = const Interval(0, .24, curve: Curves.easeInOut)
                            .transform(time) *
                        (1 -
                            const Interval(.68, 1, curve: Curves.easeInOut)
                                .transform(time));
                    return Stack(
                      fit: StackFit.expand,
                      clipBehavior: Clip.none,
                      children: [
                        CustomPaint(painter: _ScanPainter(time, open)),
                        Opacity(
                          opacity: 1 -
                              const Interval(.35, .85, curve: Curves.easeInOut)
                                  .transform(open),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              for (final side in [
                                Alignment.centerLeft,
                                Alignment.centerRight
                              ])
                                Transform.translate(
                                  offset: Offset(
                                      side.x * 56 * open, side.x * 51 * open),
                                  child: Transform.scale(
                                    scale: lerpDouble(1, .25, open)!,
                                    alignment: Alignment(-side.x, 0),
                                    child: ClipRect(
                                      child: Align(
                                        alignment: side,
                                        widthFactor: .5,
                                        child: SizedBox.square(
                                            dimension: 288, child: mark),
                                      ),
                                    ),
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanPainter extends CustomPainter {
  _ScanPainter(this.time, this.open);

  final double time;
  final double open;

  static final Path _modules = _buildModules();

  // A decorative scan target keeps the launch artwork independent of the camera.
  static Path _buildModules() {
    final path = Path();
    const size = 21;
    const module = 4.5;
    for (var y = 0; y < size; y++) {
      for (var x = 0; x < size; x++) {
        final finder = (x < 8 && (y < 8 || y >= 13)) || (x >= 13 && y < 8);
        if (finder || (x * 13 + y * 17 + x * y * 7) % 11 >= 5) continue;
        path.addRect(Rect.fromLTWH(x * module, y * module, module, module));
      }
    }
    for (final origin in [
      Offset.zero,
      const Offset(63, 0),
      const Offset(0, 63)
    ]) {
      final outer = origin & const Size.square(31.5);
      path
        ..addRect(outer)
        ..addRect(outer.deflate(4.5))
        ..addRect(outer.deflate(9));
    }
    return path..fillType = PathFillType.evenOdd;
  }

  @override
  void paint(Canvas canvas, Size size) {
    if (open == 0) return;
    final center = size.center(Offset.zero);
    final half = lerpDouble(47, 73, open)!;
    final scan =
        const Interval(.19, .66, curve: Curves.easeInOut).transform(time);
    final success =
        const Interval(.61, .71, curve: Curves.easeOut).transform(time);
    final frameColor = Color.lerp(
      AppTheme.darkGreen,
      AppTheme.accentLime,
      success,
    )!;
    final corners = Paint()
      ..color = frameColor.withValues(alpha: open)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round;
    for (final dx in [-1, 1]) {
      for (final dy in [-1, 1]) {
        final x = center.dx + dx * half;
        final y = center.dy + dy * half;
        canvas.drawPath(
          Path()
            ..moveTo(x - dx * 22, y)
            ..lineTo(x, y)
            ..lineTo(x, y - dy * 22),
          corners,
        );
      }
    }

    canvas.save();
    canvas.translate(center.dx, center.dy);
    final targetScale = lerpDouble(.45, 1, open)!;
    canvas.scale(targetScale);
    canvas.translate(-47.25, -47.25);
    canvas.drawPath(
      _modules,
      Paint()..color = AppTheme.darkGreen.withValues(alpha: .74 * open),
    );
    canvas.restore();

    final opacity = 4 * scan * (1 - scan) * open;
    if (opacity == 0) return;
    final y = center.dy + lerpDouble(-59, 59, scan)!;
    final beam = Rect.fromCenter(
      center: Offset(center.dx, y),
      width: 130,
      height: 3,
    );
    const color = AppTheme.primaryGreen;
    final shader = LinearGradient(
      colors: [
        color.withValues(alpha: 0),
        color.withValues(alpha: opacity),
        color.withValues(alpha: 0),
      ],
    ).createShader(beam);
    canvas.drawRect(
      beam,
      Paint()
        ..shader = shader
        ..maskFilter = const MaskFilter.blur(BlurStyle.normal, 4),
    );
    canvas.drawRect(beam, Paint()..shader = shader);
  }

  @override
  bool shouldRepaint(_ScanPainter oldDelegate) =>
      time != oldDelegate.time || open != oldDelegate.open;
}
