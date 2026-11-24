import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/app_dropdown.dart';

class AnchoredMenuDialog<T> extends StatefulWidget {
  final Offset targetOffset;
  final Size targetSize;
  final Size screenSize;
  final List<AppDropdownItem<T>> items;
  final T? selectedValue;
  final bool isSearchable;
  final String searchHint;

  const AnchoredMenuDialog({
    super.key,
    required this.targetOffset,
    required this.targetSize,
    required this.screenSize,
    required this.items,
    required this.selectedValue,
    required this.isSearchable,
    required this.searchHint,
  });

  @override
  State<AnchoredMenuDialog<T>> createState() => _AnchoredMenuDialogState<T>();
}

class _AnchoredMenuDialogState<T> extends State<AnchoredMenuDialog<T>> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  List<AppDropdownItem<T>> get _filteredItems {
    if (_query.trim().isEmpty) return widget.items;
    final q = _query.trim().toLowerCase();
    return widget.items.where((it) {
      return it.label.toLowerCase().contains(q) ||
          (it.subtitle?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    const double margin = 12.0;
    const double estimatedMaxHeight = 270.0;

    // Anchor calculation
    final left = widget.targetOffset.dx.clamp(
      margin,
      widget.screenSize.width - widget.targetSize.width - margin,
    );
    final width = widget.targetSize.width.clamp(
      220.0,
      widget.screenSize.width - (margin * 2),
    );

    // Determine if open downwards or upwards
    final availableBelow =
        widget.screenSize.height - (widget.targetOffset.dy + widget.targetSize.height + 4);
    final openUpwards = availableBelow < estimatedMaxHeight &&
        widget.targetOffset.dy > availableBelow;

    final top = openUpwards
        ? (widget.targetOffset.dy - estimatedMaxHeight - 4).clamp(margin + 40, widget.screenSize.height)
        : (widget.targetOffset.dy + widget.targetSize.height + 4);

    final filtered = _filteredItems;

    return Stack(
      children: [
        Positioned(
          left: left,
          top: top,
          width: width,
          child: Material(
            color: Colors.transparent,
            child: Container(
              constraints: const BoxConstraints(maxHeight: estimatedMaxHeight),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppTheme.cardBorder, width: 1.2),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withValues(alpha: 0.12),
                    blurRadius: 18,
                    offset: const Offset(0, 8),
                  ),
                  BoxShadow(
                    color: AppTheme.primaryGreen.withValues(alpha: 0.05),
                    blurRadius: 6,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(16),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.isSearchable) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(10, 10, 10, 6),
                        child: Container(
                          height: 36,
                          decoration: BoxDecoration(
                            color: AppTheme.surfaceLight,
                            borderRadius: BorderRadius.circular(10),
                            border: Border.all(
                                color: AppTheme.cardBorder, width: 1.0),
                          ),
                          child: TextField(
                            controller: _searchCtrl,
                            autofocus: true,
                            style: const TextStyle(
                              fontSize: 12,
                              color: AppTheme.textDark,
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              hintText: widget.searchHint,
                              hintStyle: const TextStyle(
                                fontSize: 11.5,
                                color: AppTheme.textMuted,
                              ),
                              prefixIcon: const Icon(
                                LucideIcons.search,
                                size: 14,
                                color: AppTheme.textMuted,
                              ),
                              prefixIconConstraints:
                                  const BoxConstraints(minWidth: 32),
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 8, vertical: 8),
                              suffixIcon: _query.isNotEmpty
                                  ? GestureDetector(
                                      onTap: () {
                                        _searchCtrl.clear();
                                        setState(() => _query = '');
                                      },
                                      child: const Icon(
                                        LucideIcons.x,
                                        size: 13,
                                        color: AppTheme.textMuted,
                                      ),
                                    )
                                  : null,
                            ),
                            onChanged: (q) => setState(() => _query = q),
                          ),
                        ),
                      ),
                      const Divider(
                          height: 1, thickness: 1, color: AppTheme.cardBorder),
                    ],
                    Flexible(
                      child: filtered.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.symmetric(
                                  vertical: 24, horizontal: 16),
                              child: Text(
                                'No matching options',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: AppTheme.textMuted,
                                ),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              padding: const EdgeInsets.symmetric(
                                  vertical: 6, horizontal: 6),
                              itemCount: filtered.length,
                              itemBuilder: (ctx, index) {
                                final item = filtered[index];
                                final isSelected =
                                    item.value == widget.selectedValue;

                                return Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(10),
                                    enableFeedback: false,
                                    onTap: () =>
                                        Navigator.of(ctx).pop(item.value),
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(
                                           horizontal: 12, vertical: 9.5),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppTheme.primaryGreen
                                                .withValues(alpha: 0.08)
                                            : Colors.transparent,
                                        borderRadius:
                                            BorderRadius.circular(10),
                                      ),
                                      child: Row(
                                        children: [
                                          if (item.icon != null) ...[
                                            item.icon!,
                                            const SizedBox(width: 8),
                                          ],
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Text(
                                                  item.label,
                                                  style: TextStyle(
                                                    fontSize: 12.5,
                                                    fontWeight: isSelected
                                                        ? FontWeight.w700
                                                        : FontWeight.w600,
                                                    color: isSelected
                                                        ? AppTheme.darkGreen
                                                        : AppTheme.textDark,
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                ),
                                                if (item.subtitle != null) ...[
                                                  const SizedBox(height: 2),
                                                  Text(
                                                    item.subtitle!,
                                                    style: const TextStyle(
                                                      fontSize: 10,
                                                      color:
                                                          AppTheme.textMuted,
                                                    ),
                                                    maxLines: 1,
                                                    overflow: TextOverflow
                                                        .ellipsis,
                                                  ),
                                                ],
                                              ],
                                            ),
                                          ),
                                          if (isSelected)
                                            const Icon(
                                              LucideIcons.check,
                                              size: 15,
                                              color: AppTheme.primaryGreen,
                                            ),
                                        ],
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
