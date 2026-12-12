import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

/// ContentUnavailableView-style empty state used across Dashboard and Scanner.
class IosEmptyState extends StatelessWidget {
  const IosEmptyState({
    super.key,
    required this.icon,
    required this.title,
    this.subtitle,
    this.action,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(
        vertical: AppSpace.xl,
        horizontal: AppSpace.md,
      ),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 32, color: colors.labelSecondary),
            const SizedBox(height: AppSpace.sm),
            Text(
              title,
              textAlign: TextAlign.center,
              style: AppType.headline(color: colors.label),
            ),
            if (subtitle != null) ...[
              const SizedBox(height: AppSpace.xxs),
              Text(
                subtitle!,
                textAlign: TextAlign.center,
                style: AppType.footnote(color: colors.labelSecondary),
              ),
            ],
            if (action != null) ...[
              const SizedBox(height: AppSpace.md),
              action!,
            ],
          ],
        ),
      ),
    );
  }
}

/// LabeledContent-style row: leading label, trailing tabular value.
class IosLabeledRow extends StatelessWidget {
  const IosLabeledRow({
    super.key,
    required this.label,
    required this.value,
    this.highlight = false,
    this.valueColor,
  });

  final String label;
  final String value;
  final bool highlight;
  final Color? valueColor;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Expanded(
          child: Text(
            label,
            style: highlight
                ? AppType.subhead(
                    color: colors.label,
                    weight: FontWeight.w600,
                  )
                : AppType.subhead(color: colors.labelSecondary),
          ),
        ),
        const SizedBox(width: AppSpace.sm),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: highlight
                ? AppType.headline(
                    color: valueColor ?? colors.accentText,
                    tabular: true,
                  )
                : AppType.subhead(
                    color: valueColor ?? colors.label,
                    weight: FontWeight.w600,
                    tabular: true,
                  ),
          ),
        ),
      ],
    );
  }
}

/// Option descriptor for [IosSlidingSegmentedControl].
@immutable
class IosSegment<T> {
  const IosSegment({
    required this.value,
    required this.label,
    this.icon,
  });

  final T value;
  final String label;
  final IconData? icon;
}

/// CupertinoSlidingSegmentedControl-style pill track with elevated thumb.
class IosSlidingSegmentedControl<T> extends StatelessWidget {
  const IosSlidingSegmentedControl({
    super.key,
    required this.segments,
    required this.selectedValue,
    required this.onChanged,
    this.darkSurface = false,
    this.minHeight = 44,
  });

  final List<IosSegment<T>> segments;
  final T selectedValue;
  final ValueChanged<T> onChanged;
  final bool darkSurface;
  final double minHeight;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final isDark =
        darkSurface || Theme.of(context).brightness == Brightness.dark;
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final selectedIndex = segments
        .indexWhere((s) => s.value == selectedValue)
        .clamp(0, segments.length - 1);

    final trackColor = darkSurface
        ? Colors.white.withValues(alpha: 0.14)
        : (isDark
            ? const Color(0xFF2C2C2E)
            : const Color(0xFF767680).withValues(alpha: 0.14));
    final thumbColor =
        isDark ? const Color(0xFF636366) : const Color(0xFFFFFFFF);
    final selectedLabelColor = isDark ? Colors.white : colors.label;
    final unselectedLabelColor =
        darkSurface ? Colors.white.withValues(alpha: 0.8) : colors.labelSecondary;

    return Container(
      constraints: BoxConstraints(minHeight: minHeight),
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: trackColor,
        borderRadius: BorderRadius.circular(AppRadius.control),
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final count = segments.length;
          final thumbWidth = constraints.maxWidth / count;

          return Stack(
            children: [
              AnimatedPositioned(
                left: thumbWidth * selectedIndex,
                top: 0,
                bottom: 0,
                width: thumbWidth,
                duration: reduceMotion
                    ? Duration.zero
                    : const Duration(milliseconds: 220),
                curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    color: thumbColor,
                    borderRadius: BorderRadius.circular(AppRadius.segment - 1),
                    boxShadow: isDark
                        ? null
                        : [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.08),
                              blurRadius: 4,
                              offset: const Offset(0, 1),
                            ),
                          ],
                  ),
                ),
              ),
              Row(
                children: [
                  for (final segment in segments)
                    Expanded(
                      child: Semantics(
                        button: true,
                        selected: segment.value == selectedValue,
                        label: segment.label,
                        child: Material(
                          color: Colors.transparent,
                          child: InkWell(
                            enableFeedback: false,
                            borderRadius:
                                BorderRadius.circular(AppRadius.segment - 1),
                            onTap: () {
                              if (segment.value != selectedValue) {
                                onChanged(segment.value);
                              }
                            },
                            child: Container(
                              constraints: BoxConstraints(
                                minHeight: minHeight - 6,
                              ),
                              padding: const EdgeInsets.symmetric(
                                horizontal: AppSpace.xs,
                                vertical: AppSpace.xxs,
                              ),
                              child: ExcludeSemantics(
                                child: Row(
                                  mainAxisAlignment: MainAxisAlignment.center,
                                  children: [
                                    if (segment.icon != null) ...[
                                      Icon(
                                        segment.icon,
                                        size: 16,
                                        color: segment.value == selectedValue
                                            ? selectedLabelColor
                                            : unselectedLabelColor,
                                      ),
                                      const SizedBox(width: 6),
                                    ],
                                    Flexible(
                                      child: Text(
                                        segment.label,
                                        textAlign: TextAlign.center,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: AppType.footnote(
                                          weight: segment.value == selectedValue
                                              ? FontWeight.w600
                                              : FontWeight.w500,
                                          color: segment.value == selectedValue
                                              ? selectedLabelColor
                                              : unselectedLabelColor,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ],
          );
        },
      ),
    );
  }
}
