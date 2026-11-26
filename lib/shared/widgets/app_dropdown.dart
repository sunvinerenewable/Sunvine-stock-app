import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';

import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/shared/widgets/anchored_menu_dialog.dart';

/// Represents a single option inside [AppDropdown].
class AppDropdownItem<T> {
  final T value;
  final String label;
  final String? subtitle;
  final String? hint;
  final Widget? icon;
  final bool disabled;

  const AppDropdownItem({
    required this.value,
    required this.label,
    this.subtitle,
    this.hint,
    this.icon,
    this.disabled = false,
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
/// Matches Framer Motion spring physics with Sunvine emerald theme colors:
/// - Trigger button: h-9 (36px), rounded-[9px], stone-200 border, spring rotating chevron
/// - Floating menu: rounded-[11px], p-[5px] padding, 32px row height, rounded-[7px] items,
///   right-aligned monospace hints, and emerald checkmark indicator.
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
  final bool allowClear;
  final bool? isExpanded;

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
    this.height = 36,
    this.prefixIcon,
    this.allowClear = false,
    this.isExpanded,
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
        final label =
            widget.itemLabel != null ? widget.itemLabel!(opt) : opt.toString();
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

  Future<void> _openMenu(BuildContext context, {required bool glass}) async {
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
      barrierColor: Colors.black.withValues(alpha: glass ? 0.04 : 0.14),
      transitionDuration: Duration(milliseconds: glass ? 220 : 140),
      pageBuilder: (dialogCtx, anim1, anim2) {
        return AnchoredMenuDialog<T>(
          targetOffset: targetOffset,
          targetSize: targetSize,
          screenSize: screenSize,
          items: items,
          selectedValue: widget.value,
          isSearchable: isSearchable,
          searchHint: widget.searchHint,
          glass: glass,
        );
      },
      transitionBuilder: (dialogCtx, anim, _, child) {
        final curved = CurvedAnimation(
          parent: anim,
          curve: const Cubic(0.23, 1.0, 0.32, 1.0),
        );
        return FadeTransition(
          opacity: curved,
          child: ScaleTransition(
            scale: Tween<double>(begin: 0.95, end: 1.0).animate(curved),
            alignment: Alignment.topCenter,
            child: child,
          ),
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
    final hasValue = selected != null;
    final shouldExpand = widget.isExpanded ?? (widget.label != null);
    final platform = Theme.of(context).platform;
    final glass =
        platform == TargetPlatform.iOS || platform == TargetPlatform.android;

    return Column(
      crossAxisAlignment:
          shouldExpand ? CrossAxisAlignment.stretch : CrossAxisAlignment.start,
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
            onTap:
                isInteractive ? () => _openMenu(context, glass: glass) : null,
            borderRadius: BorderRadius.circular(glass ? 18 : 9),
            enableFeedback: false,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              curve: const Cubic(0.23, 1.0, 0.32, 1.0),
              height: glass && widget.height < 44 ? 44 : widget.height,
              width: shouldExpand ? double.infinity : null,
              padding: const EdgeInsets.symmetric(horizontal: 10),
              decoration: BoxDecoration(
                color: hasValue
                    ? const Color(0xFFF0FDF4)
                    : (isInteractive ? Colors.white : AppTheme.surfaceLight),
                borderRadius: BorderRadius.circular(glass ? 18 : 9),
                border: Border.all(
                  color: _isOpen || hasValue
                      ? AppTheme.primaryGreen
                      : const Color(0xFFE2E8F0),
                  width: _isOpen || hasValue ? 1.2 : 1.0,
                ),
                boxShadow: _isOpen
                    ? [
                        BoxShadow(
                          color: AppTheme.primaryGreen.withValues(alpha: 0.12),
                          blurRadius: 8,
                          offset: const Offset(0, 2),
                        ),
                      ]
                    : [
                        BoxShadow(
                          color:
                              const Color(0xFF1C1917).withValues(alpha: 0.05),
                          blurRadius: 2,
                          offset: const Offset(0, 1),
                        ),
                        BoxShadow(
                          color:
                              const Color(0xFF1C1917).withValues(alpha: 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
              ),
              child: Row(
                mainAxisSize:
                    shouldExpand ? MainAxisSize.max : MainAxisSize.min,
                mainAxisAlignment: shouldExpand
                    ? MainAxisAlignment.spaceBetween
                    : MainAxisAlignment.start,
                children: [
                  if (widget.prefixIcon != null) ...[
                    widget.prefixIcon!,
                    const SizedBox(width: 6),
                  ],
                  shouldExpand
                      ? Expanded(
                          child: Text(
                            selected?.label ?? widget.hint ?? 'Select option',
                            style: TextStyle(
                              fontSize: glass ? 15 : 13,
                              fontWeight:
                                  hasValue ? FontWeight.w700 : FontWeight.w500,
                              color: hasValue
                                  ? AppTheme.darkGreen
                                  : (isInteractive
                                      ? const Color(0xFF334155)
                                      : AppTheme.textMuted),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        )
                      : Flexible(
                          child: Text(
                            selected?.label ?? widget.hint ?? 'Select option',
                            style: TextStyle(
                              fontSize: glass ? 15 : 13,
                              fontWeight:
                                  hasValue ? FontWeight.w700 : FontWeight.w500,
                              color: hasValue
                                  ? AppTheme.darkGreen
                                  : (isInteractive
                                      ? const Color(0xFF334155)
                                      : AppTheme.textMuted),
                            ),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                  if (hasValue && widget.allowClear) ...[
                    const SizedBox(width: 5),
                    GestureDetector(
                      onTap: () => widget.onChanged?.call(null),
                      behavior: HitTestBehavior.opaque,
                      child: Container(
                        padding: const EdgeInsets.all(2),
                        decoration: BoxDecoration(
                          color: AppTheme.primaryGreen.withValues(alpha: 0.15),
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          LucideIcons.x,
                          size: 10,
                          color: AppTheme.darkGreen,
                        ),
                      ),
                    ),
                  ],
                  const SizedBox(width: 5),
                  AnimatedRotation(
                    turns: _isOpen ? 0.5 : 0.0,
                    duration: const Duration(milliseconds: 200),
                    curve: const Cubic(0.23, 1.0, 0.32, 1.0),
                    child: Icon(
                      LucideIcons.chevronDown,
                      size: 13,
                      color: _isOpen || hasValue
                          ? AppTheme.darkGreen
                          : const Color(0xFF64748B),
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
