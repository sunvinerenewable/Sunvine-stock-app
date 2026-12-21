import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

class BottomNavDock extends StatelessWidget {
  final int activeIndex;
  final ValueChanged<int> onIndexChanged;
  final int stagingCount;

  const BottomNavDock({
    super.key,
    required this.activeIndex,
    required this.onIndexChanged,
    this.stagingCount = 0,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final dockRadius = BorderRadius.circular(AppRadius.dock);

    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 390;
        final dashboardLabel = isCompact ? 'Dashboard' : 'Stock Dashboard';
        final scannerLabel = isCompact ? 'Scanner' : 'Batch Scanner';

        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Padding(
            padding: EdgeInsets.only(
              top: 6,
              bottom: 6,
              left: isCompact ? 14 : 20,
              right: isCompact ? 14 : 20,
            ),
            child: AppGlass(
              borderRadius: dockRadius,
              showShadow: true,
              padding: const EdgeInsets.all(4),
              child: ConstrainedBox(
                constraints: const BoxConstraints(minHeight: 50),
                child: LayoutBuilder(
                  builder: (context, boxConstraints) {
                    final totalWidth = boxConstraints.maxWidth;
                    final pillWidth = totalWidth / 2;

                    return Stack(
                      children: [
                        AnimatedPositioned(
                          left: activeIndex == 0 ? 0 : pillWidth,
                          top: 0,
                          bottom: 0,
                          width: pillWidth,
                          duration: reduceMotion
                              ? Duration.zero
                              : const Duration(milliseconds: 240),
                          curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: colors.accentFill,
                              borderRadius: BorderRadius.circular(
                                AppRadius.dockPill,
                              ),
                            ),
                          ),
                        ),
                        Row(
                          children: [
                            Expanded(
                              child: _NavButton(
                                label: dashboardLabel,
                                icon: LucideIcons.layoutDashboard,
                                isSelected: activeIndex == 0,
                                reduceMotion: reduceMotion,
                                onTap: () => onIndexChanged(0),
                              ),
                            ),
                            Expanded(
                              child: _NavButton(
                                label: scannerLabel,
                                icon: LucideIcons.scanLine,
                                isSelected: activeIndex == 1,
                                badgeCount: stagingCount,
                                reduceMotion: reduceMotion,
                                onTap: () => onIndexChanged(1),
                              ),
                            ),
                          ],
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

class _NavButton extends StatelessWidget {
  final String label;
  final IconData icon;
  final bool isSelected;
  final int badgeCount;
  final bool reduceMotion;
  final VoidCallback onTap;

  const _NavButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    this.badgeCount = 0,
    required this.reduceMotion,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final duration =
        reduceMotion ? Duration.zero : const Duration(milliseconds: 180);

    return Semantics(
      button: true,
      selected: isSelected,
      label: badgeCount > 0 ? '$label, $badgeCount scanned items' : label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          enableFeedback: false,
          onTap: onTap,
          borderRadius: BorderRadius.circular(AppRadius.dockPill),
          child: Container(
            constraints: const BoxConstraints(minHeight: 48),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 6),
            child: ExcludeSemantics(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Stack(
                    clipBehavior: Clip.none,
                    children: [
                      TweenAnimationBuilder<Color?>(
                        tween: ColorTween(
                          end:
                              isSelected ? Colors.white : colors.labelSecondary,
                        ),
                        duration: duration,
                        builder: (_, color, __) =>
                            Icon(icon, size: 19, color: color),
                      ),
                      if (badgeCount > 0)
                        Positioned(
                          top: -8,
                          right: -12,
                          child: Container(
                            constraints: const BoxConstraints(minWidth: 18),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 5,
                              vertical: 1,
                            ),
                            decoration: BoxDecoration(
                              color: colors.danger,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: isSelected
                                    ? colors.accentFill
                                    : colors.bgCell,
                                width: 1.5,
                              ),
                            ),
                            child: Text(
                              '$badgeCount',
                              textAlign: TextAlign.center,
                              style: AppType.caption2(
                                color: Colors.white,
                                weight: FontWeight.w700,
                                tabular: true,
                              ),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const SizedBox(width: 8),
                  Flexible(
                    child: TweenAnimationBuilder<Color?>(
                      tween: ColorTween(
                        end: isSelected ? Colors.white : colors.labelSecondary,
                      ),
                      duration: duration,
                      builder: (_, color, __) => Text(
                        label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: AppType.footnote(
                          color: color,
                          weight: isSelected
                              ? FontWeight.w600
                              : FontWeight.w500,
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
