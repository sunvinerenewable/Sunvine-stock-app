import 'package:material_ui/material_ui.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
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
    return LayoutBuilder(
      builder: (context, constraints) {
        final isCompact = constraints.maxWidth < 390;
        final dashboardLabel = isCompact ? 'Dashboard' : 'Stock Dashboard';
        final scannerLabel = isCompact ? 'Scanner' : 'Continuous Scanner';

        return Align(
          alignment: Alignment.bottomCenter,
          heightFactor: 1,
          child: Padding(
            padding: EdgeInsets.only(
              top: 6,
              bottom: 8,
              left: isCompact ? 14 : 20,
              right: isCompact ? 14 : 20,
            ),
            child: Container(
              constraints: const BoxConstraints(minHeight: 58),
              padding: const EdgeInsets.all(4),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(34),
                border: Border.all(
                  color: Colors.black.withValues(alpha: 0.12),
                  width: 1.5,
                ),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.10),
                    blurRadius: 28,
                    offset: const Offset(0, 10),
                  ),
                  BoxShadow(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.06),
                    blurRadius: 14,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: LayoutBuilder(
                builder: (context, boxConstraints) {
                  final totalWidth = boxConstraints.maxWidth;
                  final pillWidth = totalWidth / 2;

                  return Stack(
                    children: [
                      // Smooth sliding green active capsule
                      AnimatedPositioned(
                        left: activeIndex == 0 ? 0 : pillWidth,
                        top: 0,
                        bottom: 0,
                        width: pillWidth,
                        duration: const Duration(milliseconds: 250),
                        curve: const Cubic(0.22, 1.0, 0.36, 1.0),
                        child: Container(
                          decoration: BoxDecoration(
                            color: AppTheme.primaryGreen,
                            borderRadius: BorderRadius.circular(26),
                            border: Border.all(
                              color: AppTheme.darkGreen,
                              width: 1.2,
                            ),
                            boxShadow: [
                              BoxShadow(
                                color: AppTheme.primaryGreen
                                    .withValues(alpha: 0.38),
                                blurRadius: 12,
                                offset: const Offset(0, 4),
                              ),
                            ],
                          ),
                        ),
                      ),
                      // Interactive tab buttons
                      Row(
                        children: [
                          Expanded(
                            child: _NavButton(
                              label: dashboardLabel,
                              icon: LucideIcons.layoutDashboard,
                              isSelected: activeIndex == 0,
                              onTap: () => onIndexChanged(0),
                            ),
                          ),
                          Expanded(
                            child: _NavButton(
                              label: scannerLabel,
                              icon: LucideIcons.scanLine,
                              isSelected: activeIndex == 1,
                              badgeCount: stagingCount,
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
  final VoidCallback onTap;

  const _NavButton({
    required this.label,
    required this.icon,
    required this.isSelected,
    this.badgeCount = 0,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        enableFeedback: false,
        onTap: onTap,
        borderRadius: BorderRadius.circular(26),
        child: Container(
          constraints: const BoxConstraints(minHeight: 48),
          padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Stack(
                clipBehavior: Clip.none,
                children: [
                  TweenAnimationBuilder<Color?>(
                    tween: ColorTween(
                      end: isSelected ? Colors.white : AppTheme.textMuted,
                    ),
                    duration: const Duration(milliseconds: 200),
                    builder: (_, color, __) =>
                        Icon(icon, size: 18, color: color),
                  ),
                  if (badgeCount > 0)
                    Positioned(
                      top: -6,
                      right: -10,
                      child: Container(
                        padding: const EdgeInsets.symmetric(
                            horizontal: 5, vertical: 1.5),
                        decoration: BoxDecoration(
                          color: Colors.amber,
                          borderRadius: BorderRadius.circular(10),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: 0.2),
                              blurRadius: 4,
                            ),
                          ],
                        ),
                        child: Text(
                          '$badgeCount',
                          style: const TextStyle(
                            color: Colors.black,
                            fontSize: 9,
                            fontWeight: FontWeight.w900,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              const SizedBox(width: 6),
              Flexible(
                child: TweenAnimationBuilder<Color?>(
                  tween: ColorTween(
                    end: isSelected ? Colors.white : AppTheme.textMuted,
                  ),
                  duration: const Duration(milliseconds: 200),
                  builder: (_, color, __) => Text(
                    label,
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight:
                          isSelected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
