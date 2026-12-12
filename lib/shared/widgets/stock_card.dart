import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

/// Flat iOS inset-grouped content surface (content layer — no glass, no shadow).
class StockCard extends StatelessWidget {
  const StockCard({
    super.key,
    this.width,
    this.shadowOpacity = 0,
    this.shadowBlurRadius = 0,
    this.padding = const EdgeInsets.all(AppSpace.md),
    required this.child,
  });

  final double? width;
  final double shadowOpacity;
  final double shadowBlurRadius;
  final EdgeInsetsGeometry padding;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Container(
      width: width,
      padding: padding,
      decoration: BoxDecoration(
        color: colors.bgCell,
        borderRadius: BorderRadius.circular(AppRadius.card),
        border: Border.all(color: colors.separator, width: 0.75),
      ),
      child: child,
    );
  }
}
