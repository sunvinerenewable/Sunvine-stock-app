import 'dart:math' as math;
import 'dart:ui';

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
            child: DecoratedBox(
              decoration: BoxDecoration(
                borderRadius: radius,
                boxShadow: [
                  BoxShadow(
                    color: const Color(0xFF1C1917).withValues(alpha: 0.06),
                    blurRadius: 2,
                    offset: const Offset(0, 1),
                  ),
                  BoxShadow(
                    color: const Color(0xFF1C1917)
                        .withValues(alpha: widget.glass ? 0.20 : 0.15),
                    blurRadius: 36,
                    offset: const Offset(0, 16),
                  ),
                ],
              ),
              child: ClipRRect(
                borderRadius: radius,
                child: BackdropFilter(
                  enabled: widget.glass,
                  filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                  child: Container(
                    constraints: BoxConstraints(maxHeight: estimatedMaxHeight),
                    padding: EdgeInsets.all(widget.glass ? 8 : 5),
                    decoration: BoxDecoration(
                      color: widget.glass
                          ? Colors.white.withValues(alpha: 0.72)
                          : Colors.white,
                      borderRadius: radius,
                      border: Border.all(
                        color: widget.glass
                            ? Colors.white.withValues(alpha: 0.88)
                            : const Color(0xFFE2E8F0),
                        width: 1,
                      ),
                    ),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (widget.isSearchable) ...[
                          Padding(
                            padding: const EdgeInsets.fromLTRB(6, 4, 6, 4),
                            child: Container(
                              height: widget.glass ? 40 : 32,
                              decoration: BoxDecoration(
                                color: widget.glass
                                    ? Colors.white.withValues(alpha: 0.45)
                                    : const Color(0xFFF8FAFC),
                                borderRadius: BorderRadius.circular(
                                    widget.glass ? 16 : 7),
                                border: Border.all(
                                    color: const Color(0xFFE2E8F0), width: 1.0),
                              ),
                              child: TextField(
                                controller: _searchCtrl,
                                autofocus: false,
                                style: TextStyle(
                                  fontSize: widget.glass ? 15 : 12,
                                  color: const Color(0xFF1E293B),
                                  fontWeight: FontWeight.w500,
                                ),
                                decoration: InputDecoration(
                                  hintText: widget.searchHint,
                                  hintStyle: TextStyle(
                                    fontSize: widget.glass ? 14 : 11.5,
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
                              height: 1,
                              thickness: 1,
                              color: Color(0xFFF1F5F9)),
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
                                        borderRadius: BorderRadius.circular(
                                            widget.glass ? 16 : 7),
                                        enableFeedback: false,
                                        onTap: item.disabled
                                            ? null
                                            : () => Navigator.of(ctx)
                                                .pop(item.value),
                                        child: Container(
                                          height: widget.glass ? 46 : 32,
                                          padding: const EdgeInsets.symmetric(
                                              horizontal: 10),
                                          decoration: BoxDecoration(
                                            color: isSelected
                                                ? AppTheme.primaryGreen
                                                    .withValues(alpha: 0.10)
                                                : Colors.transparent,
                                            borderRadius: BorderRadius.circular(
                                                widget.glass ? 16 : 7),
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
                                                    fontSize:
                                                        widget.glass ? 16 : 13,
                                                    fontWeight: isSelected
                                                        ? FontWeight.w700
                                                        : FontWeight.w500,
                                                    color: item.disabled
                                                        ? Colors.grey.shade400
                                                        : (isSelected
                                                            ? AppTheme.darkGreen
                                                            : const Color(
                                                                0xFF334155)),
                                                  ),
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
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
                                                Icon(
                                                  LucideIcons.check,
                                                  size: widget.glass ? 18 : 13,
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
          ),
        ),
      ],
    );
  }
}
