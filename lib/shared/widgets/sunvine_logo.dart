import 'package:material_ui/material_ui.dart';

/// Adaptive brand wordmark using the official transparent `sunvine-logo.png`.
///
/// Preserves the exact brand mark, typography, and lime-green wordmark color:
/// - Light mode: renders the original asset unmodified.
/// - Dark mode: maps black ink (`#000000`) to pure white (`#FFFFFF`) while
///   keeping the lime-green (`RGB 175, 203, 31`) wordmark identical — no white
///   background pill required.
class SunvineLogo extends StatelessWidget {
  final double height;
  final bool? dark;

  const SunvineLogo({
    super.key,
    this.height = 30,
    this.dark,
  });

  // Exact linear map calibrated to assets/branding/sunvine-logo.png:
  //   Black (0, 0, 0)       -> White (255, 255, 255)
  //   Lime  (175, 203, 31)  -> Lime  (175, 203, 31)
  //   Alpha                 -> unchanged (transparent background preserved)
  static const ColorFilter _darkModeFilter = ColorFilter.matrix(<double>[
    0, -0.3941, 0, 0, 255, // R'
    0, -0.2562, 0, 0, 255, // G'
    0, -1.1034, 0, 0, 255, // B'
    0, 0, 0, 1, 0, // A'
  ]);

  @override
  Widget build(BuildContext context) {
    final isDark = dark ?? (Theme.of(context).brightness == Brightness.dark);

    final image = Image.asset(
      'assets/branding/sunvine-logo.png',
      height: height,
      alignment: Alignment.centerLeft,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.high,
      semanticLabel: 'Sunvine Renewable Energy',
    );

    if (!isDark) return image;

    return ColorFiltered(
      colorFilter: _darkModeFilter,
      child: image,
    );
  }
}
