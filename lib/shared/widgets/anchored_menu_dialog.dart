import 'dart:math' as math;

import 'package:flutter/gestures.dart';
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
  final bool glass;

  const AnchoredMenuDialog({
    super.key,
    required this.targetOffset,
    required this.targetSize,
    required this.screenSize,
    required this.items,
    required this.selectedValue,
    required this.isSearchable,
    required this.searchHint,
    this.glass = false,
  });

  @override
  State<AnchoredMenuDialog<T>> createState() => _AnchoredMenuDialogState<T>();
}

class _AnchoredMenuDialogState<T> extends State<AnchoredMenuDialog<T>> {
  final TextEditingController _searchCtrl = TextEditingController();
  String _query = '';

  void _dismiss() {
    if (ModalRoute.of(context)?.isCurrent == true) {
      Navigator.of(context).pop();
    }
  }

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
    final colors = AppColors.of(context);
    final highContrast = MediaQuery.highContrastOf(context);
    final media = MediaQuery.of(context);
    final safeTop = margin + media.padding.top;
    final safeBottom = widget.screenSize.height -
        math.max(media.viewInsets.bottom, media.padding.bottom) -
        margin;
    final filtered = _filteredItems;
    final contentHeight = 18.0 +
        (widget.isSearchable ? 49.0 : 0.0) +
        math.max(1, filtered.length) * 46.0;
    final estimatedMaxHeight = widget.glass
        ? math.min(
            math.min(340.0, contentHeight), math.max(1.0, safeBottom - safeTop))
        : 240.0;
    const double minMenuWidth = 224.0;

    // Anchor calculation with 224px min-width
    final availableWidth = widget.screenSize.width - (margin * 2);
    final maxWidth =
        widget.glass ? math.min(320.0, availableWidth) : availableWidth;
    final width = widget.targetSize.width
        .clamp(math.min(minMenuWidth, maxWidth), maxWidth)
        .toDouble();

    final anchorLeft = widget.glass
        ? widget.targetOffset.dx + widget.targetSize.width - width
        : widget.targetOffset.dx;
    final left = anchorLeft.clamp(
      margin,
      widget.screenSize.width - width - margin,
    );

    // Determine if open downwards or upwards (top-[calc(100%+6px)])
    final availableBelow =
        (widget.glass ? safeBottom : widget.screenSize.height) -
            (widget.targetOffset.dy + widget.targetSize.height + 6);
    final openUpwards = availableBelow < estimatedMaxHeight &&
        widget.targetOffset.dy > availableBelow;

    final anchoredTop = openUpwards
        ? (widget.targetOffset.dy - estimatedMaxHeight - 6)
            .clamp(margin + 40, widget.screenSize.height)
        : (widget.targetOffset.dy + widget.targetSize.height + 6);
    final top = widget.glass
        ? anchoredTop
            .clamp(safeTop, math.max(safeTop, safeBottom - estimatedMaxHeight))
            .toDouble()
        : anchoredTop;

    final radius = BorderRadius.circular(widget.glass ? 26 : 11);

    return Stack(
      children: [
        Positioned.fill(
          child: Listener(
            behavior: HitTestBehavior.opaque,
            onPointerSignal: (event) {
              if (event is PointerScrollEvent) _dismiss();
            },
            child: GestureDetector(
              behavior: HitTestBehavior.opaque,
              excludeFromSemantics: true,
              onTap: _dismiss,
              onPanStart: (_) => _dismiss(),
            ),
          ),
        ),
        Positioned(
          left: left,
          top: top,
          width: width,
          child: Material(
            color: Colors.transparent,
            child: AppGlass(
              borderRadius: radius,
              enabled: widget.glass,
              showShadow: true,
              padding: EdgeInsets.all(widget.glass ? 8 : 5),
              child: ConstrainedBox(
                constraints: BoxConstraints(maxHeight: estimatedMaxHeight),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (widget.isSearchable) ...[
                      Padding(
                        padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                        child: Container(
                          height: widget.glass ? 44 : 36,
                          decoration: BoxDecoration(
                            color: highContrast
                                ? colors.bgSubtle
                                : colors.bgSubtle.withValues(alpha: 0.7),
                            borderRadius: BorderRadius.circular(
                              widget.glass ? AppRadius.control : AppRadius.chip,
                            ),
                            border: Border.all(
                              color: colors.separator,
                              width: 0.75,
                            ),
                          ),
                          child: TextField(
                            controller: _searchCtrl,
                            autofocus: false,
                            style: widget.glass
                                ? AppType.subhead(color: colors.label)
                                : AppType.footnote(color: colors.label),
                            decoration: InputDecoration(
                              hintText: widget.searchHint,
                              hintStyle: widget.glass
                                  ? AppType.subhead(
                                      color: colors.labelSecondary)
                                  : AppType.caption1(
                                      color: colors.labelSecondary),
                              prefixIcon: Icon(
                                LucideIcons.search,
                                size: 15,
                                color: colors.labelSecondary,
                              ),
                              prefixIconConstraints:
                                  const BoxConstraints(minWidth: 32),
                              isDense: true,
                              border: InputBorder.none,
                              enabledBorder: InputBorder.none,
                              focusedBorder: InputBorder.none,
                              filled: false,
                              contentPadding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 10,
                              ),
                              suffixIcon: _query.isNotEmpty
                                  ? IconButton(
                                      tooltip: 'Clear search',
                                      constraints: const BoxConstraints(
                                        minWidth: 32,
                                        minHeight: 32,
                                      ),
                                      padding: EdgeInsets.zero,
                                      onPressed: () {
                                        _searchCtrl.clear();
                                        setState(() => _query = '');
                                      },
                                      icon: Icon(
                                        LucideIcons.x,
                                        size: 14,
                                        color: colors.labelSecondary,
                                      ),
                                    )
                                  : null,
                            ),
                            onChanged: (q) => setState(() => _query = q),
                          ),
                        ),
                      ),
                      Divider(
                        height: 1,
                        thickness: 0.5,
                        color: colors.separator,
                      ),
                    ],
                    Flexible(
                      child: filtered.isEmpty
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                vertical: 18,
                                horizontal: 12,
                              ),
                              child: Text(
                                'No matching options',
                                textAlign: TextAlign.center,
                                style: AppType.footnote(
                                  color: colors.labelSecondary,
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
                                    borderRadius: BorderRadius.circular(
                                      widget.glass
                                          ? AppRadius.control
                                          : AppRadius.chip,
                                    ),
                                    enableFeedback: false,
                                    onTap: item.disabled
                                        ? null
                                        : () => Navigator.of(ctx)
                                            .pop(item.value),
                                    child: Container(
                                      height: widget.glass ? 46 : 36,
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: 10,
                                      ),
                                      decoration: BoxDecoration(
                                        color: isSelected
                                            ? colors.accentTint
                                            : Colors.transparent,
                                        borderRadius: BorderRadius.circular(
                                          widget.glass
                                              ? AppRadius.control
                                              : AppRadius.chip,
                                        ),
                                      ),
                                      child: Row(
                                        children: [
                                          if (item.icon != null) ...[
                                            item.icon!,
                                            const SizedBox(width: 8),
                                          ],
                                          Expanded(
                                            child: Text(
                                              item.label,
                                              style: (widget.glass
                                                      ? AppType.subhead()
                                                      : AppType.footnote())
                                                  .copyWith(
                                                fontWeight: isSelected
                                                    ? FontWeight.w600
                                                    : FontWeight.w400,
                                                color: item.disabled
                                                    ? colors.labelSecondary
                                                        .withValues(alpha: 0.5)
                                                    : (isSelected
                                                        ? colors.accentText
                                                        : colors.label),
                                              ),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                            ),
                                          ),
                                          if (item.hint != null) ...[
                                            const SizedBox(width: 8),
                                            Text(
                                              item.hint!,
                                              style: serialTextStyle(
                                                fontSize: 11,
                                                fontWeight: FontWeight.w600,
                                                color: colors.labelSecondary,
                                              ),
                                            ),
                                          ],
                                          if (isSelected) ...[
                                            const SizedBox(width: 8),
                                            Icon(
                                              LucideIcons.check,
                                              size: widget.glass ? 18 : 14,
                                              color: colors.accentText,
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
