import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:sunvine_scanner/app/theme.dart';

/// Represents a single option inside [AppDropdown].
class AppDropdownItem<T> {
  final T value;
  final String label;
  final String? subtitle;
  final Widget? icon;

  const AppDropdownItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.icon,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is AppDropdownItem<T> &&
          runtimeType == other.runtimeType &&
          value == other.value;

  @override
  int get hashCode => value.hashCode;
}

/// A modern, reusable anchored dropdown component.
/// Replaces raw Flutter [DropdownButton] with a clean, branded floating card
/// with rounded corners, subtle shadows, checkmark indicators, and optional search.
class AppDropdown<T> extends StatefulWidget {
  final String? label;
  final Widget? headerTrailing;
  final T? value;
  final List<AppDropdownItem<T>>? items;
  final List<T>? options;
  final String Function(T item)? itemLabel;
  final ValueChanged<T?>? onChanged;
  final String? hint;
  final bool enabled;
  final bool? searchable;
  final String searchHint;
  final double height;
  final Widget? prefixIcon;

  const AppDropdown({
    super.key,
    this.label,
    this.headerTrailing,
    required this.value,
    this.items,
    this.options,
    this.itemLabel,
    required this.onChanged,
    this.hint,
    this.enabled = true,
    this.searchable,
    this.searchHint = 'Search...',
    this.height = 46,
    this.prefixIcon,
  }) : assert(items != null || options != null,
            'Either items or options must be provided to AppDropdown');

  @override
  State<AppDropdown<T>> createState() => _AppDropdownState<T>();
}

class _AppDropdownState<T> extends State<AppDropdown<T>> {
  bool _isOpen = false;

  List<AppDropdownItem<T>> get _effectiveItems {
    if (widget.items != null) return widget.items!;
    if (widget.options != null) {
      return widget.options!.map((opt) {
        final label = widget.itemLabel != null
            ? widget.itemLabel!(opt)
            : opt.toString();
        return AppDropdownItem<T>(value: opt, label: label);
      }).toList();
    }
    return const [];
  }

  AppDropdownItem<T>? get _selectedItem {
    final items = _effectiveItems;
    try {
      return items.firstWhere((it) => it.value == widget.value);
    } catch (_) {
      return null;
    }
  }

  Future<void> _openMenu(BuildContext context) async {
    final items = _effectiveItems;
    if (!widget.enabled || items.isEmpty) return;

    final renderBox = context.findRenderObject() as RenderBox?;
    if (renderBox == null) return;

    final targetOffset = renderBox.localToGlobal(Offset.zero);
    final targetSize = renderBox.size;
    final mediaQuery = MediaQuery.of(context);
    final screenSize = mediaQuery.size;

    setState(() => _isOpen = true);

    final isSearchable = widget.searchable ?? (items.length > 5);

    final selected = await showGeneralDialog<T>(
      context: context,
      barrierDismissible: true,
      barrierLabel: 'Dismiss Dropdown',
      barrierColor: Colors.black.withValues(alpha: 0.18),
      transitionDuration: const Duration(milliseconds: 160),
      pageBuilder: (dialogCtx, anim1, anim2) {
        return _AnchoredMenuDialog<T>(
          targetOffset: targetOffset,
          targetSize: targetSize,
          screenSize: screenSize,
          items: items,
          selectedValue: widget.value,
          isSearchable: isSearchable,
          searchHint: widget.searchHint,
        );
      },
      transitionBuilder: (dialogCtx, anim, _, child) {
        final curved = CurvedAnimation(parent: anim, curve: Curves.easeOutCubic);
        return FadeTransition(
          opacity: curved,
          child: child,
        );
      },
    );

    if (mounted) {
      setState(() => _isOpen = false);
    }

    if (selected != null && selected != widget.value) {
      HapticFeedback.lightImpact();
      widget.onChanged?.call(selected);
    }
  }

  @override
  Widget build(BuildContext context) {
    final selected = _selectedItem;
    final items = _effectiveItems;
    final isInteractive = widget.enabled && items.isNotEmpty;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (widget.label != null || widget.headerTrailing != null) ...[
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              if (widget.label != null)
                Expanded(
                  child: Text(
                    widget.label!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppTheme.textDark,
                    ),
                  ),
                )
              else
                const Spacer(),
              if (widget.headerTrailing != null) ...[
                const SizedBox(width: 6),
                widget.headerTrailing!,
              ],
            ],
          ),
          const SizedBox(height: 5),
        ],
        Material(
          color: Colors.transparent,
          child: InkWell(
            onTap: isInteractive ? () => _openMenu(context) : null,
            borderRadius: BorderRadius.circular(12),
            enableFeedback: false,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              height: widget.height,
              padding: const EdgeInsets.symmetric(horizontal: 12),
              decoration: BoxDecoration(
                color: isInteractive ? Colors.white : AppTheme.surfaceLight,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: _isOpen
                      ? AppTheme.primaryGreen
                      : AppTheme.cardBorder,
                  width: _isOpen ? 1.5 : 1.2,
                ),
                boxShadow: _isOpen
                    ? [
                        BoxShadow(
                          color: AppTheme.primaryGreen.withValues(alpha: 0.10),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : null,
              ),
              child: Row(
                children: [
                  if (widget.prefixIcon != null) ...[
                    widget.prefixIcon!,
                    const SizedBox(width: 8),
                  ],
                  Expanded(
                    child: Text(
                      selected?.label ?? widget.hint ?? 'Select option',
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: selected != null
                            ? FontWeight.w600
                            : FontWeight.w400,
                        color: selected != null
                            ? AppTheme.textDark
                            : AppTheme.textMuted,
                      ),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 6),
                  AnimatedRotation(
                    turns: _isOpen ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 180),
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 15,
                      color: _isOpen
                          ? AppTheme.primaryGreen
                          : (isInteractive
                              ? AppTheme.textMuted
                              : AppTheme.cardBorder),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ],
    );
  }
}

class _AnchoredMenuDialog<T> extends StatefulWidget {
  final Offset targetOffset;
  final Size targetSize;
  final Size screenSize;
  final List<AppDropdownItem<T>> items;
  final T? selectedValue;
  final bool isSearchable;
  final String searchHint;

  const _AnchoredMenuDialog({
    required this.targetOffset,
    required this.targetSize,
    required this.screenSize,
    required this.items,
    required this.selectedValue,
    required this.isSearchable,
    required this.searchHint,
  });

  @override
  State<_AnchoredMenuDialog<T>> createState() => _AnchoredMenuDialogState<T>();
}

class _AnchoredMenuDialogState<T> extends State<_AnchoredMenuDialog<T>> {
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
