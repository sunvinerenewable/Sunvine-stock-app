import 'dart:async';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path_provider/path_provider.dart';

/// Active theme mode shared across the app. Persisted locally via [saveThemeMode].
final ValueNotifier<ThemeMode> appThemeMode =
    ValueNotifier<ThemeMode>(ThemeMode.system);

const _themePrefsFileName = 'theme_mode.json';

/// Best-effort restore of the operator's preferred theme mode.
Future<void> loadSavedThemeMode() async {
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/$_themePrefsFileName');
    if (!await file.exists()) return;
    final raw = (await file.readAsString()).trim();
    appThemeMode.value = switch (raw) {
      'light' => ThemeMode.light,
      'dark' => ThemeMode.dark,
      _ => ThemeMode.system,
    };
  } catch (_) {
    // Ignore read errors and fall back to system appearance.
  }
}

/// Switches and persists the app's [ThemeMode].
Future<void> setAppThemeMode(ThemeMode mode) async {
  if (appThemeMode.value == mode) return;
  appThemeMode.value = mode;
  try {
    final dir = await getApplicationSupportDirectory();
    final file = File('${dir.path}/$_themePrefsFileName');
    await file.writeAsString(mode.name);
  } catch (_) {
    // Best-effort local preference persistence.
  }
}

/// Flips between light and dark based on the currently rendered brightness.
void toggleDarkMode(BuildContext context) {
  final isDark = Theme.of(context).brightness == Brightness.dark;
  unawaited(setAppThemeMode(isDark ? ThemeMode.light : ThemeMode.dark));
}

/// Semantic spacing scale (4 pt base grid).
abstract final class AppSpace {
  static const double xxs = 4;
  static const double xs = 8;
  static const double sm = 12;
  static const double md = 16;
  static const double lg = 20;
  static const double xl = 24;
  static const double xxl = 32;
}

/// Concentric corner radius scale aligned with iOS rounded surfaces.
abstract final class AppRadius {
  static const double chip = 8;
  static const double segment = 10;
  static const double control = 12;
  static const double card = 16;
  static const double sheet = 24;
  static const double dock = 30;
  static const double dockPill = 26;
}

/// Exact iOS Dynamic Type default scale (pt/sp), respecting system textScaler.
/// Hard floor is 11 (caption2); prefer footnote (13) or caption1 (12) in prose.
abstract final class AppType {
  static TextStyle largeTitle({Color? color}) => TextStyle(
        fontSize: 34,
        height: 41 / 34,
        letterSpacing: 0.37,
        fontWeight: FontWeight.w700,
        color: color,
      );

  static TextStyle title1({Color? color, bool tabular = false}) => TextStyle(
        fontSize: 28,
        height: 34 / 28,
        letterSpacing: 0.36,
        fontWeight: FontWeight.w700,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle title2({Color? color, bool tabular = false}) => TextStyle(
        fontSize: 22,
        height: 28 / 22,
        letterSpacing: -0.26,
        fontWeight: FontWeight.w700,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle title3({Color? color, bool tabular = false}) => TextStyle(
        fontSize: 20,
        height: 25 / 20,
        letterSpacing: -0.45,
        fontWeight: FontWeight.w600,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle headline({Color? color, bool tabular = false}) => TextStyle(
        fontSize: 17,
        height: 22 / 17,
        letterSpacing: -0.43,
        fontWeight: FontWeight.w600,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle body({Color? color, FontWeight weight = FontWeight.w400}) =>
      TextStyle(
        fontSize: 17,
        height: 22 / 17,
        letterSpacing: -0.43,
        fontWeight: weight,
        color: color,
      );

  static TextStyle callout({
    Color? color,
    FontWeight weight = FontWeight.w400,
    bool tabular = false,
  }) =>
      TextStyle(
        fontSize: 16,
        height: 21 / 16,
        letterSpacing: -0.31,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle subhead({
    Color? color,
    FontWeight weight = FontWeight.w400,
    bool tabular = false,
  }) =>
      TextStyle(
        fontSize: 15,
        height: 20 / 15,
        letterSpacing: -0.23,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle footnote({
    Color? color,
    FontWeight weight = FontWeight.w400,
    bool tabular = false,
  }) =>
      TextStyle(
        fontSize: 13,
        height: 18 / 13,
        letterSpacing: -0.08,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle caption1({
    Color? color,
    FontWeight weight = FontWeight.w500,
    bool tabular = false,
  }) =>
      TextStyle(
        fontSize: 12,
        height: 16 / 12,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );

  static TextStyle caption2({
    Color? color,
    FontWeight weight = FontWeight.w600,
    bool tabular = false,
  }) =>
      TextStyle(
        fontSize: 11,
        height: 13 / 11,
        letterSpacing: 0.06,
        fontWeight: weight,
        color: color,
        fontFeatures: tabular ? const [FontFeature.tabularFigures()] : null,
      );
}

/// Verified semantic colors for light and dark iOS-style appearances.
@immutable
class AppColors extends ThemeExtension<AppColors> {
  const AppColors({
    required this.bgGrouped,
    required this.bgCell,
    required this.bgSubtle,
    required this.separator,
    required this.separatorOpaque,
    required this.label,
    required this.labelSecondary,
    required this.accentFill,
    required this.accentText,
    required this.accentTint,
    required this.accentBorder,
    required this.inwardFill,
    required this.inwardText,
    required this.inwardTint,
    required this.inwardBorder,
    required this.warning,
    required this.warningTint,
    required this.warningBorder,
    required this.danger,
    required this.dangerTint,
    required this.dangerBorder,
  });

  final Color bgGrouped;
  final Color bgCell;
  final Color bgSubtle;
  final Color separator;
  final Color separatorOpaque;
  final Color label;
  final Color labelSecondary;
  final Color accentFill;
  final Color accentText;
  final Color accentTint;
  final Color accentBorder;
  final Color inwardFill;
  final Color inwardText;
  final Color inwardTint;
  final Color inwardBorder;
  final Color warning;
  final Color warningTint;
  final Color warningBorder;
  final Color danger;
  final Color dangerTint;
  final Color dangerBorder;

  static const light = AppColors(
    bgGrouped: Color(0xFFF2F2F7),
    bgCell: Color(0xFFFFFFFF),
    bgSubtle: Color(0xFFF2F2F7),
    separator: Color(0xFFE5E5EA),
    separatorOpaque: Color(0xFFC6C6C8),
    label: Color(0xFF000000),
    labelSecondary: Color(0xFF475569),
    accentFill: Color(0xFF15803D),
    accentText: Color(0xFF166534),
    accentTint: Color(0xFFF0FDF4),
    accentBorder: Color(0xFFBBF7D0),
    inwardFill: Color(0xFF1D4ED8),
    inwardText: Color(0xFF1E40AF),
    inwardTint: Color(0xFFEFF6FF),
    inwardBorder: Color(0xFFBFDBFE),
    warning: Color(0xFF92400E),
    warningTint: Color(0xFFFEF3C7),
    warningBorder: Color(0xFFFDE68A),
    danger: Color(0xFFBE123C),
    dangerTint: Color(0xFFFFF1F2),
    dangerBorder: Color(0xFFFECDD3),
  );

  static const dark = AppColors(
    bgGrouped: Color(0xFF000000),
    bgCell: Color(0xFF1C1C1E),
    bgSubtle: Color(0xFF2C2C2E),
    separator: Color(0xFF38383A),
    separatorOpaque: Color(0xFF38383A),
    label: Color(0xFFFFFFFF),
    labelSecondary: Color(0xFFB8C0CC),
    accentFill: Color(0xFF15803D),
    accentText: Color(0xFF4ADE80),
    accentTint: Color(0xFF052E16),
    accentBorder: Color(0xFF166534),
    inwardFill: Color(0xFF2563EB),
    inwardText: Color(0xFF60A5FA),
    inwardTint: Color(0xFF172554),
    inwardBorder: Color(0xFF1D4ED8),
    warning: Color(0xFFFBBF24),
    warningTint: Color(0xFF451A03),
    warningBorder: Color(0xFF92400E),
    danger: Color(0xFFFB7185),
    dangerTint: Color(0xFF4C0519),
    dangerBorder: Color(0xFF9F1239),
  );

  static AppColors of(BuildContext context) {
    final ext = Theme.of(context).extension<AppColors>();
    if (ext != null) return ext;
    return Theme.of(context).brightness == Brightness.dark ? dark : light;
  }

  @override
  AppColors copyWith({
    Color? bgGrouped,
    Color? bgCell,
    Color? bgSubtle,
    Color? separator,
    Color? separatorOpaque,
    Color? label,
    Color? labelSecondary,
    Color? accentFill,
    Color? accentText,
    Color? accentTint,
    Color? accentBorder,
    Color? inwardFill,
    Color? inwardText,
    Color? inwardTint,
    Color? inwardBorder,
    Color? warning,
    Color? warningTint,
    Color? warningBorder,
    Color? danger,
    Color? dangerTint,
    Color? dangerBorder,
  }) {
    return AppColors(
      bgGrouped: bgGrouped ?? this.bgGrouped,
      bgCell: bgCell ?? this.bgCell,
      bgSubtle: bgSubtle ?? this.bgSubtle,
      separator: separator ?? this.separator,
      separatorOpaque: separatorOpaque ?? this.separatorOpaque,
      label: label ?? this.label,
      labelSecondary: labelSecondary ?? this.labelSecondary,
      accentFill: accentFill ?? this.accentFill,
      accentText: accentText ?? this.accentText,
      accentTint: accentTint ?? this.accentTint,
      accentBorder: accentBorder ?? this.accentBorder,
      inwardFill: inwardFill ?? this.inwardFill,
      inwardText: inwardText ?? this.inwardText,
      inwardTint: inwardTint ?? this.inwardTint,
      inwardBorder: inwardBorder ?? this.inwardBorder,
      warning: warning ?? this.warning,
      warningTint: warningTint ?? this.warningTint,
      warningBorder: warningBorder ?? this.warningBorder,
      danger: danger ?? this.danger,
      dangerTint: dangerTint ?? this.dangerTint,
      dangerBorder: dangerBorder ?? this.dangerBorder,
    );
  }

  @override
  AppColors lerp(ThemeExtension<AppColors>? other, double t) {
    if (other is! AppColors) return this;
    return AppColors(
      bgGrouped: Color.lerp(bgGrouped, other.bgGrouped, t)!,
      bgCell: Color.lerp(bgCell, other.bgCell, t)!,
      bgSubtle: Color.lerp(bgSubtle, other.bgSubtle, t)!,
      separator: Color.lerp(separator, other.separator, t)!,
      separatorOpaque: Color.lerp(separatorOpaque, other.separatorOpaque, t)!,
      label: Color.lerp(label, other.label, t)!,
      labelSecondary: Color.lerp(labelSecondary, other.labelSecondary, t)!,
      accentFill: Color.lerp(accentFill, other.accentFill, t)!,
      accentText: Color.lerp(accentText, other.accentText, t)!,
      accentTint: Color.lerp(accentTint, other.accentTint, t)!,
      accentBorder: Color.lerp(accentBorder, other.accentBorder, t)!,
      inwardFill: Color.lerp(inwardFill, other.inwardFill, t)!,
      inwardText: Color.lerp(inwardText, other.inwardText, t)!,
      inwardTint: Color.lerp(inwardTint, other.inwardTint, t)!,
      inwardBorder: Color.lerp(inwardBorder, other.inwardBorder, t)!,
      warning: Color.lerp(warning, other.warning, t)!,
      warningTint: Color.lerp(warningTint, other.warningTint, t)!,
      warningBorder: Color.lerp(warningBorder, other.warningBorder, t)!,
      danger: Color.lerp(danger, other.danger, t)!,
      dangerTint: Color.lerp(dangerTint, other.dangerTint, t)!,
      dangerBorder: Color.lerp(dangerBorder, other.dangerBorder, t)!,
    );
  }
}

/// Liquid Glass functional-layer variant.
enum AppGlassVariant { regular, clear }

/// Shared Flutter Liquid Glass surface for the functional layer ONLY:
/// floating tab dock, scroll-edge nav bars, popovers/menus, and camera HUD.
/// Automatically falls back to opaque surfaces when highContrast is enabled.
class AppGlass extends StatelessWidget {
  const AppGlass({
    super.key,
    required this.child,
    this.borderRadius = BorderRadius.zero,
    this.border,
    this.padding,
    this.variant = AppGlassVariant.regular,
    this.darkSurface = false,
    this.showShadow = false,
    this.enabled = true,
  });

  final Widget child;
  final BorderRadius borderRadius;
  final BoxBorder? border;
  final EdgeInsetsGeometry? padding;
  final AppGlassVariant variant;
  final bool darkSurface;
  final bool showShadow;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark = darkSurface || Theme.of(context).brightness == Brightness.dark;
    final highContrast = MediaQuery.highContrastOf(context);
    final useGlass = enabled && !highContrast;
    final blurSigma = variant == AppGlassVariant.clear ? 14.0 : 24.0;

    final Color fillColor;
    if (!useGlass) {
      fillColor = darkSurface ? const Color(0xFF0F172A) : colors.bgCell;
    } else if (variant == AppGlassVariant.clear) {
      fillColor = Colors.black.withValues(alpha: 0.42);
    } else {
      fillColor =
          (darkSurface ? const Color(0xFF1C1C1E) : colors.bgCell).withValues(
        alpha: isDark ? 0.78 : 0.80,
      );
    }

    final resolvedBorder = border ??
        Border.all(
          color: useGlass
              ? (isDark
                  ? Colors.white.withValues(alpha: 0.16)
                  : Colors.white.withValues(alpha: 0.85))
              : colors.separator,
          width: highContrast ? 1.5 : 1.0,
        );

    final content = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fillColor,
        borderRadius: borderRadius,
        border: resolvedBorder,
      ),
      child: child,
    );

    final clipped = ClipRRect(
      borderRadius: borderRadius,
      child: useGlass
          ? BackdropFilter(
              filter: ImageFilter.blur(sigmaX: blurSigma, sigmaY: blurSigma),
              child: content,
            )
          : content,
    );

    if (!showShadow) return clipped;
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.42 : 0.08),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: clipped,
    );
  }
}

/// Shared tabular-figure monospace style for serial numbers and codes.
TextStyle serialTextStyle({
  double fontSize = 15,
  FontWeight fontWeight = FontWeight.w600,
  Color? color,
  double? height,
}) {
  return TextStyle(
    fontFamily: 'monospace',
    fontSize: fontSize,
    fontWeight: fontWeight,
    color: color,
    height: height,
    fontFeatures: const [FontFeature.tabularFigures()],
  );
}

/// Global scroll behavior giving the entire app authentic iOS rubber-band bounce.
class AppScrollBehavior extends MaterialScrollBehavior {
  const AppScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) =>
      const BouncingScrollPhysics(parent: AlwaysScrollableScrollPhysics());
}

class _IosSlidePageTransitionsBuilder extends PageTransitionsBuilder {
  const _IosSlidePageTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    if (MediaQuery.disableAnimationsOf(context)) return child;
    final slideIn = Tween<Offset>(
      begin: const Offset(1.0, 0.0),
      end: Offset.zero,
    ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic));
    final parallaxOut = Tween<Offset>(
      begin: Offset.zero,
      end: const Offset(-0.28, 0.0),
    ).animate(
      CurvedAnimation(parent: secondaryAnimation, curve: Curves.easeOutCubic),
    );
    return SlideTransition(
      position: parallaxOut,
      child: SlideTransition(position: slideIn, child: child),
    );
  }
}

class AppTheme {
  // Legacy static aliases kept during migration; prefer AppColors.of(context).
  static const Color primaryGreen = Color(0xFF15803D);
  static const Color darkGreen = Color(0xFF166534);
  static const Color accentLime = Color(0xFF84CC16);
  static const Color surfaceLight = Color(0xFFF2F2F7);
  static const Color textDark = Color(0xFF000000);
  static const Color textMuted = Color(0xFF475569);
  static const Color cardBorder = Color(0xFFE5E5EA);
  static const Color warningRed = Color(0xFFBE123C);

  /// Clears system navigation bars (gesture pill, 2-button, or 3-button)
  /// even when `MediaQuery.padding.bottom` is consumed or reported as zero.
  static double bottomBarClearance(
    BuildContext context, {
    double extra = 16.0,
    double minClearance = 28.0,
  }) {
    final media = MediaQuery.of(context);
    final systemBottom =
        math.max(media.viewPadding.bottom, media.padding.bottom);
    return math.max(systemBottom + extra, minClearance);
  }

  /// Opaque status and navigation bar style matching the active app theme.
  ///
  /// Android 15+ enforces edge-to-edge and ignores native bar colors, so
  /// callers must also paint opaque themed surfaces behind `SafeArea` insets.
  static SystemUiOverlayStyle systemOverlayStyle(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final palette = isDark ? AppColors.dark : AppColors.light;
    final iconBrightness = isDark ? Brightness.light : Brightness.dark;
    return SystemUiOverlayStyle(
      statusBarColor: palette.bgGrouped,
      statusBarIconBrightness: iconBrightness,
      statusBarBrightness: brightness,
      systemNavigationBarColor: palette.bgGrouped,
      systemNavigationBarDividerColor: palette.separator,
      systemNavigationBarIconBrightness: iconBrightness,
      systemNavigationBarContrastEnforced: false,
      systemStatusBarContrastEnforced: false,
    );
  }

  /// Bottom scroll clearance for content above the bottom navigation dock.
  ///
  /// When `extendBody` is false, the dock already consumes the bottom safe area
  /// inset, so only a small breathing margin is needed inside scroll views.
  static double floatingDockClearance(BuildContext context) {
    final media = MediaQuery.of(context);
    if (media.padding.bottom > 0) {
      return media.padding.bottom + AppSpace.md;
    }
    return AppSpace.lg;
  }

  static ThemeData get lightTheme => _buildTheme(Brightness.light);
  static ThemeData get darkTheme => _buildTheme(Brightness.dark);

  static ThemeData _buildTheme(Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    final palette = isDark ? AppColors.dark : AppColors.light;

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: palette.accentFill,
      onPrimary: Colors.white,
      primaryContainer: palette.accentTint,
      onPrimaryContainer: palette.accentText,
      secondary: palette.inwardFill,
      onSecondary: Colors.white,
      secondaryContainer: palette.inwardTint,
      onSecondaryContainer: palette.inwardText,
      error: palette.danger,
      onError: Colors.white,
      errorContainer: palette.dangerTint,
      onErrorContainer: palette.danger,
      surface: palette.bgCell,
      onSurface: palette.label,
      surfaceContainerLowest: palette.bgGrouped,
      surfaceContainerLow: palette.bgCell,
      surfaceContainer: palette.bgSubtle,
      surfaceContainerHigh: palette.bgSubtle,
      surfaceContainerHighest: palette.separator,
      onSurfaceVariant: palette.labelSecondary,
      outline: palette.separator,
      outlineVariant: palette.separator,
    );

    final textTheme = TextTheme(
      displayMedium: AppType.largeTitle(color: palette.label),
      displaySmall: AppType.title1(color: palette.label, tabular: true),
      headlineSmall: AppType.title2(color: palette.label),
      titleLarge: AppType.title3(color: palette.label),
      titleMedium: AppType.headline(color: palette.label),
      bodyLarge: AppType.body(color: palette.label),
      bodyMedium: AppType.subhead(color: palette.label),
      bodySmall: AppType.footnote(color: palette.labelSecondary),
      labelLarge: AppType.callout(color: palette.label, weight: FontWeight.w600),
      labelMedium: AppType.caption1(
        color: palette.labelSecondary,
        weight: FontWeight.w600,
      ),
      labelSmall: AppType.caption2(color: palette.labelSecondary),
    );

    final inputBorder = OutlineInputBorder(
      borderRadius: BorderRadius.circular(AppRadius.control),
      borderSide: BorderSide(color: palette.separator, width: 1),
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      extensions: [palette],
      textTheme: textTheme,
      scaffoldBackgroundColor: palette.bgGrouped,
      dividerColor: palette.separator,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: _IosSlidePageTransitionsBuilder(),
          TargetPlatform.iOS: _IosSlidePageTransitionsBuilder(),
        },
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: palette.bgCell,
        foregroundColor: palette.label,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        scrolledUnderElevation: 0,
        centerTitle: false,
        titleTextStyle: AppType.headline(color: palette.label),
        iconTheme: IconThemeData(color: palette.label, size: 22),
      ),
      drawerTheme: DrawerThemeData(
        backgroundColor: palette.bgCell,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: palette.bgCell,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.card),
          side: BorderSide(color: palette.separator, width: 1),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: palette.bgSubtle,
        hintStyle: AppType.subhead(color: palette.labelSecondary),
        labelStyle: AppType.footnote(
          color: palette.labelSecondary,
          weight: FontWeight.w500,
        ),
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpace.sm + 2,
          vertical: AppSpace.sm + 1,
        ),
        border: inputBorder,
        enabledBorder: inputBorder,
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: palette.accentFill, width: 1.5),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: palette.danger, width: 1.2),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(AppRadius.control),
          borderSide: BorderSide(color: palette.danger, width: 1.5),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: palette.bgCell,
        elevation: 0,
        shadowColor: Colors.black.withValues(alpha: isDark ? 0.45 : 0.12),
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.sheet),
          side: BorderSide(color: palette.separator, width: 1),
        ),
        titleTextStyle: AppType.title3(color: palette.label),
        contentTextStyle: AppType.subhead(color: palette.labelSecondary),
        actionsPadding: const EdgeInsets.fromLTRB(
          AppSpace.md,
          0,
          AppSpace.md,
          AppSpace.md,
        ),
      ),
      snackBarTheme: SnackBarThemeData(
        behavior: SnackBarBehavior.floating,
        backgroundColor: isDark ? const Color(0xFF2C2C2E) : palette.label,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.control + 2),
          side: BorderSide(color: palette.separator, width: 1),
        ),
        contentTextStyle: AppType.footnote(
          color: Colors.white,
          weight: FontWeight.w600,
        ),
        insetPadding: const EdgeInsets.symmetric(
          horizontal: AppSpace.lg,
          vertical: AppSpace.sm + 2,
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: palette.bgCell,
        modalBackgroundColor: palette.bgCell,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: Radius.circular(AppRadius.sheet),
          ),
        ),
        showDragHandle: true,
        dragHandleColor:
            isDark ? const Color(0xFF636366) : const Color(0xFFC7C7CC),
        dragHandleSize: const Size(36, 4),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          enableFeedback: false,
          elevation: 0,
          minimumSize: const Size(48, 48),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: AppType.headline(),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          enableFeedback: false,
          minimumSize: const Size(48, 48),
          backgroundColor: palette.accentFill,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: AppType.headline(),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          enableFeedback: false,
          minimumSize: const Size(48, 48),
          foregroundColor: palette.label,
          side: BorderSide(color: palette.separator, width: 1),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(AppRadius.control),
          ),
          textStyle: AppType.callout(weight: FontWeight.w600),
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          enableFeedback: false,
          minimumSize: const Size(44, 44),
          foregroundColor: palette.accentText,
          textStyle: AppType.callout(weight: FontWeight.w600),
        ),
      ),
      iconButtonTheme: IconButtonThemeData(
        style: IconButton.styleFrom(
          enableFeedback: false,
          minimumSize: const Size(44, 44),
        ),
      ),
      dividerTheme: DividerThemeData(
        color: palette.separator,
        thickness: 0.5,
        space: 1,
      ),
    );
  }
}
