import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/ios_patterns.dart';
import 'package:sunvine_scanner/shared/widgets/stock_card.dart';

class BrandMatrixTable extends StatefulWidget {
  final Map<String, dynamic> brandBreakdown;

  const BrandMatrixTable({super.key, required this.brandBreakdown});

  @override
  State<BrandMatrixTable> createState() => _BrandMatrixTableState();
}

class _BrandMatrixTableState extends State<BrandMatrixTable> {
  String _selectedBrand = 'ALL';

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    final brands = widget.brandBreakdown.keys.toList();

    return StockCard(
      width: double.infinity,
      shadowOpacity: 0.02,
      shadowBlurRadius: 8,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Flexible(
                child: Text(
                  'Stock by Brand & Capacity',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: colors.label,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: colors.bgSubtle,
                  borderRadius: BorderRadius.circular(AppRadius.chip),
                  border: Border.all(color: colors.separator),
                ),
                child: Text(
                  '${brands.length} ${brands.length == 1 ? 'Brand' : 'Brands'}',
                  style: TextStyle(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: colors.labelSecondary,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          if (brands.isNotEmpty)
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              physics: const BouncingScrollPhysics(),
              child: Row(
                children: [
                  _buildFilterChip(context, 'ALL', 'All Brands'),
                  ...brands.map((b) => _buildFilterChip(context, b, b)),
                ],
              ),
            ),
          const SizedBox(height: 12),
          if (brands.isEmpty)
            const IosEmptyState(
              icon: LucideIcons.boxes,
              title: 'No Stock Records',
              subtitle: 'Start scanning inward batches to populate this list.',
            )
          else
            ...brands
                .where((b) => _selectedBrand == 'ALL' || _selectedBrand == b)
                .map((brandName) {
              final rawData = widget.brandBreakdown[brandName];
              final data = rawData is Map ? rawData : const {};
              final avail = (data['available'] as num?)?.toInt() ?? 0;
              final total = (data['total'] as num?)?.toInt() ?? 0;
              final rawCaps = data['capacities'];
              final caps = rawCaps is Map ? rawCaps : const {};

              return Container(
                width: double.infinity,
                margin: const EdgeInsets.only(bottom: 10),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: colors.bgSubtle,
                  borderRadius: BorderRadius.circular(AppRadius.control),
                  border: Border.all(color: colors.separator),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Text(
                            brandName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 14,
                              fontWeight: FontWeight.w700,
                              color: colors.label,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(
                              horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: colors.accentTint,
                            borderRadius: BorderRadius.circular(AppRadius.chip),
                            border: Border.all(color: colors.accentBorder),
                          ),
                          child: Text(
                            '$avail / $total avail',
                            style: TextStyle(
                              fontSize: 11,
                              fontWeight: FontWeight.w700,
                              color: colors.accentText,
                              fontFeatures: const [
                                FontFeature.tabularFigures(),
                              ],
                            ),
                          ),
                        ),
                      ],
                    ),
                    if (caps.isNotEmpty) ...[
                      const SizedBox(height: 8),
                      Wrap(
                        spacing: 6,
                        runSpacing: 6,
                        children: caps.entries.map((e) {
                          return Container(
                            padding: const EdgeInsets.symmetric(
                                horizontal: 8, vertical: 4),
                            decoration: BoxDecoration(
                              color: colors.bgCell,
                              borderRadius:
                                  BorderRadius.circular(AppRadius.chip),
                              border: Border.all(color: colors.separator),
                            ),
                            child: Text(
                              '${e.key}: ${e.value} in stock',
                              style: TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: colors.labelSecondary,
                                fontFeatures: const [
                                  FontFeature.tabularFigures(),
                                ],
                              ),
                            ),
                          );
                        }).toList(),
                      ),
                    ],
                  ],
                ),
              );
            }),
        ],
      ),
    );
  }

  Widget _buildFilterChip(BuildContext context, String key, String label) {
    final colors = AppColors.of(context);
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    final isSelected = _selectedBrand == key;

    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: Semantics(
        button: true,
        selected: isSelected,
        child: Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: () => setState(() => _selectedBrand = key),
            borderRadius: BorderRadius.circular(10),
            enableFeedback: false,
            child: AnimatedContainer(
              duration: reduceMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 160),
              constraints: const BoxConstraints(minHeight: 38),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? colors.accentFill : colors.bgSubtle,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(
                  color: isSelected ? colors.accentFill : colors.separator,
                  width: 1,
                ),
              ),
              child: Text(
                label,
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.w700 : FontWeight.w500,
                  color: isSelected ? Colors.white : colors.labelSecondary,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
