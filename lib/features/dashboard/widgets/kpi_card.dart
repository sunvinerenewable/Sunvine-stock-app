import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

/// Apple Health / iOS Summary-inspired KPI card.
///
/// Features a squircle icon badge, live stock-ratio chip, `largeTitle` tabular
/// hero count, proportional stock capsule bar, and a compact hairline-divided
/// two-column footer (`Total Inward` | `Dispatched`).
class KpiCard extends StatelessWidget {
  final String title;
  final String heroCount;
  final String heroUnit;
  final String totalInwardCount;
  final String soldCount;
  final IconData icon;
  final Color? accentColor;
  final Widget? subDetail;

  const KpiCard({
    super.key,
    required this.title,
    required this.heroCount,
    this.heroUnit = 'in stock',
    required this.totalInwardCount,
    required this.soldCount,
    required this.icon,
    this.accentColor,
    this.subDetail,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final accent = accentColor ?? colors.accentText;
    final parsedHero = int.tryParse(heroCount);
    final parsedTotal = int.tryParse(totalInwardCount);
    final availRatio = (parsedHero != null &&
            parsedTotal != null &&
            parsedTotal > 0)
        ? (parsedHero / parsedTotal).clamp(0.0, 1.0)
        : null;
    final availPercent =
        availRatio != null ? (availRatio * 100).round() : null;
    final animDuration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 220);

    return StockCard(
      padding: const EdgeInsets.all(AppSpace.md),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Header: Squircle icon + title + availability % pill
          LayoutBuilder(
            builder: (context, constraints) {
              final largeText =
                  MediaQuery.textScalerOf(context).scale(12) >= 18;
              final badge = availPercent == null
                  ? null
                  : Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 9,
                        vertical: 4,
                      ),
                      decoration: BoxDecoration(
                        color: accent.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Text(
                        '$availPercent% avail',
                        maxLines: 1,
                        style: AppType.caption1(color: accent, tabular: true)
                            .copyWith(fontWeight: FontWeight.w600),
                      ),
                    );

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Container(
                        width: 32,
                        height: 32,
                        alignment: Alignment.center,
                        decoration: BoxDecoration(
                          color: accent.withValues(alpha: 0.14),
                          borderRadius: BorderRadius.circular(10),
                        ),
                        child: Icon(icon, size: 17, color: accent),
                      ),
                      const SizedBox(width: AppSpace.sm),
                      Expanded(
                        child: Text(
                          title,
                          maxLines: largeText ? 2 : 1,
                          overflow: TextOverflow.ellipsis,
                          style: AppType.headline(color: colors.label),
                        ),
                      ),
                      if (badge != null && !largeText) ...[
                        const SizedBox(width: AppSpace.xs),
                        Flexible(
                          flex: 0,
                          child: FittedBox(fit: BoxFit.scaleDown, child: badge),
                        ),
                      ],
                    ],
                  ),
                  if (badge != null && largeText) ...[
                    const SizedBox(height: AppSpace.xs),
                    badge,
                  ],
                ],
              );
            },
          ),

          const SizedBox(height: AppSpace.md),

          // Hero metric (Apple Health large tabular figure + baseline unit)
          if (parsedHero != null)
            TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: parsedHero.toDouble()),
              duration: animDuration,
              curve: Curves.easeOutCubic,
              builder: (context, val, _) => _heroText(
                '${val.toInt()}',
                heroUnit,
                colors,
              ),
            )
          else
            _heroText(heroCount, heroUnit, colors),

          if (subDetail != null) ...[
            const SizedBox(height: AppSpace.xs),
            subDetail!,
          ],

          // Proportional stock progress capsule (available vs total inward)
          if (availRatio != null) ...[
            const SizedBox(height: AppSpace.sm + 2),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: Container(
                height: 6,
                color: colors.bgSubtle,
                alignment: Alignment.centerLeft,
                child: TweenAnimationBuilder<double>(
                  tween: Tween(begin: 0, end: availRatio),
                  duration: animDuration,
                  curve: Curves.easeOutCubic,
                  builder: (_, ratio, __) => FractionallySizedBox(
                    widthFactor: ratio,
                    child: Container(
                      decoration: BoxDecoration(
                        color: accent,
                        borderRadius: BorderRadius.circular(99),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],

          const SizedBox(height: AppSpace.sm + 2),
          Divider(height: 1, thickness: 0.5, color: colors.separator),
          const SizedBox(height: AppSpace.sm),

          // Compact 2-column iOS metric footer
          IntrinsicHeight(
            child: Row(
              children: [
                Expanded(
                  child: _FooterMetric(
                    label: 'Total Inward',
                    value: totalInwardCount,
                    valueColor: colors.label,
                    labelColor: colors.labelSecondary,
                  ),
                ),
                VerticalDivider(
                  width: 24,
                  thickness: 0.5,
                  color: colors.separator,
                ),
                Expanded(
                  child: _FooterMetric(
                    label: 'Dispatched',
                    value: soldCount,
                    valueColor: colors.danger,
                    labelColor: colors.labelSecondary,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _heroText(
    String count,
    String unit,
    AppColors colors,
  ) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        Flexible(
          child: Text(
            count,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: AppType.largeTitle(color: colors.label).copyWith(
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ),
        const SizedBox(width: AppSpace.xs),
        Text(
          unit,
          style: AppType.subhead(color: colors.labelSecondary),
        ),
      ],
    );
  }
}

class _FooterMetric extends StatelessWidget {
  final String label;
  final String value;
  final Color valueColor;
  final Color labelColor;

  const _FooterMetric({
    required this.label,
    required this.value,
    required this.valueColor,
    required this.labelColor,
  });

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          label,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.caption1(color: labelColor),
        ),
        const SizedBox(height: 2),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: AppType.headline(color: valueColor, tabular: true),
        ),
      ],
    );
  }
}
