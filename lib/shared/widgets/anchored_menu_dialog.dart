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
          (it.subtitle?.toLowerCase().contains(q) ?? false) ||
          (it.hint?.toLowerCase().contains(q) ?? false);
    }).toList();
  }

  @override
  Widget build(BuildContext context) {
    const double margin = 10.0;
    const double estimatedMaxHeight = 240.0;
    const double minMenuWidth = 224.0;

    // Anchor calculation with 224px min-width
    final width = widget.targetSize.width.clamp(
      minMenuWidth,
      widget.screenSize.width - (margin * 2),
    );

    final left = widget.targetOffset.dx.clamp(
      margin,
      widget.screenSize.width - width - margin,
    );

    // Determine if open downwards or upwards (top-[calc(100%+6px)])
    final availableBelow =
        widget.screenSize.height - (widget.targetOffset.dy + widget.targetSize.height + 6);
    final openUpwards = availableBelow < estimatedMaxHeight &&
        widget.targetOffset.dy > availableBelow;

    final top = openUpwards
        ? (widget.targetOffset.dy - estimatedMaxHeight - 6).clamp(margin + 40, widget.screenSize.height)
        : (widget.targetOffset.dy + widget.targetSize.height + 6);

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
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(11),
                border: Border.all(color: const Color(0xFFE2E8F0), width: 1.0),
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1C1917).withValues(alpha: 0.06),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                  BoxShadow(
                    color: const Color(0xFF1C1917).withValues(alpha: 0.15),
                    blurRadius: 36,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(8),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.isSearchable) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                        child: Container(
                          height: 32,
                          decoration: BoxDecoration(
                            color: const Color(0xFFF8FAFC),
                            borderRadius: BorderRadius.circular(7),
                            border: Border.all(
                                color: const Color(0xFFE2E8F0), width: 1.0),
                          ),
                          child: TextField(
                            controller: _searchCtrl,
                            autofocus: false,
                            style: const TextStyle(
                              fontSize: 12,
                              color: Color(0xFF1E293B),
                              fontWeight: FontWeight.w500,
                            ),
                            decoration: InputDecoration(
                              hintText: widget.searchHint,
                              hintStyle: TextStyle(
                                fontSize: 11.5,
                                color: Colors.grey.shade400,
                              ),
                              prefixIcon: Icon(
                                LucideIcons.search,
                                size: 13,
                                color: Colors.grey.shade400,
                              ),
                              prefixIconConstraints:
                                  const BoxConstraints(minWidth: 28),
                              isDense: true,
                              border: InputBorder.none,
                              contentPadding: const EdgeInsets.symmetric(
                                  horizontal: 6, vertical: 7),
                              suffixIcon: _query.isNotEmpty
                                  ? GestureDetector(
                                      onTap: () {
                                        _searchCtrl.clear();
                                        setState(() => _query = '');
                                      },
                                      child: const Icon(
                                        LucideIcons.x,
                                        size: 12,
                                        color: Color(0xFF64748B),
                                      ),
                                    )
                                  : null,
                            ),
                            onChanged: (q) => setState(() => _query = q),
                          ),
                        ),
                      ),
                      const Divider(
                          height: 1, thickness: 1, color: Color(0xFFF1F5F9)),
                    ],
                    Flexible(
                      child: filtered.isEmpty
                          ? const Padding(
                              padding: EdgeInsets.symmetric(
                                  vertical: 18, horizontal: 12),
                              child: Text(
                                'No matching options',
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  fontSize: 12,
                                  color: Color(0xFF94A3B8),
                                ),
                              ),
                            )
                          : ListView.builder(
                              shrinkWrap: true,
                              padding: EdgeInsets.zero,
                              itemCount: filtered.length,
                              itemBuilder: (ctx, index) {
                                final item = filtered[index];
                                final isSelected =
                                    item.value == widget.selectedValue;

                                return Material(
                                  color: Colors.transparent,
                                  child: InkWell(
                                    borderRadius: BorderRadius.circular(7),
                                    enableFeedback: false,
                                    onTap: item.disabled
                                        ? null
                                        : () => Navigator.of(ctx).pop(item.value),
                                    child: Container(
                                      height: 32, // ROW_H = 32
                                      padding: const EdgeInsets.symmetric(horizontal: 10),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? AppTheme.primaryGreen.withValues(alpha: 0.10)
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(7),
                                      ),
                                      child: Row(
                                        children: [
                                          if (item.icon != null) ...[
                                            item.icon!,
                                            const SizedBox(width: 6),
                                          ],
                                          Expanded(
                                            child: Text(
                                              item.label,
                                              style: TextStyle(
                                                fontSize: 13,
                                                fontWeight: isSelected
                                                    ? FontWeight.w700
                                                    : FontWeight.w500,
                                                color: item.disabled
                                                    ? Colors.grey.shade400
                                                    : (isSelected
                                                        ? AppTheme.darkGreen
                                                        : const Color(0xFF334155)),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (item.hint != null) ...[
                                            const SizedBox(width: 8),
                                            Text(
                                              item.hint!,
                                              style: TextStyle(
                                                fontSize: 10.5,
                                                fontFamily: 'monospace',
                                                fontWeight: FontWeight.w600,
                                                color: Colors.grey.shade500,
                                              ),
                                            ),
                                          ],
                                          if (isSelected) ...[
                                            const SizedBox(width: 8),
                                            const Icon(
                                              LucideIcons.check,
                                              size: 13,
                                              color: AppTheme.primaryGreen,
                                            ),
                                          ],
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
