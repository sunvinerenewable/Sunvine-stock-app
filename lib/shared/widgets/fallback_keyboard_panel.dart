import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/app/theme.dart';

class FallbackKeyboardPanel extends StatelessWidget {
  const FallbackKeyboardPanel({
    super.key,
    required this.editor,
    required this.rows,
    required this.rowHeight,
    required this.maxWidth,
    required this.numeric,
    required this.letters,
    required this.symbols,
    required this.upper,
    required this.onToggleShift,
    required this.onToggleSymbols,
    required this.onEdit,
    required this.onDelete,
    required this.onStartDeleting,
    required this.onStopDeleting,
    required this.onSubmit,
    required this.onDismiss,
  });

  final EditableTextState editor;
  final List<String> rows;
  final double rowHeight;
  final double maxWidth;
  final bool numeric;
  final bool letters;
  final bool symbols;
  final bool upper;
  final VoidCallback onToggleShift;
  final VoidCallback onToggleSymbols;
  final ValueChanged<String> onEdit;
  final VoidCallback onDelete;
  final VoidCallback onStartDeleting;
  final VoidCallback onStopDeleting;
  final VoidCallback onSubmit;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    return TextFieldTapRegion(
      groupId: editor.widget.groupId,
      child: ExcludeFocus(
        child: Material(
          color: const Color(0xff202a26),
          child: SafeArea(
            top: false,
            bottom: false,
            child: Padding(
              padding: EdgeInsets.only(
                bottom: AppTheme.bottomBarClearance(
                  context,
                  extra: 6.0,
                  minClearance: 16.0,
                ),
              ),
              child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final row in rows)
                  _row(
                    rowHeight,
                    [
                      if (letters && row == rows.last)
                        _key(
                          'Shift',
                          onToggleShift,
                          icon: Icons.arrow_upward,
                          accent: upper,
                        ),
                      for (final char in row.characters)
                        _characterKey(
                          upper ? char.toUpperCase() : char,
                          hint: letters && row == rows.first
                              ? '1234567890'[row.indexOf(char)]
                              : null,
                        ),
                      if (letters && row == rows.last) _deleteKey(),
                    ],
                    inset: letters && row != rows.last
                        ? (10 - row.length) * maxWidth / 20
                        : 0,
                  ),
                _row(rowHeight, [
                  if (!numeric) ...[
                    _key(symbols ? 'ABC' : '#+=', onToggleSymbols,
                        accent: symbols),
                    _key('Space', () => onEdit(' '),
                        icon: Icons.space_bar, flex: 3),
                  ],
                  if (!letters) _deleteKey(),
                  _key('Done', onSubmit, icon: Icons.check, accent: true),
                  _key('Hide', onDismiss, icon: Icons.keyboard_hide_outlined),
                ]),
              ],
            ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(double height, List<Widget> keys, {double inset = 0}) => SizedBox(
        height: height,
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: inset + 4),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: keys,
          ),
        ),
      );

  Widget _characterKey(String char, {String? hint}) =>
      _key(char, () => onEdit(char), hint: hint);

  Widget _deleteKey() =>
      _key('Delete', onDelete, icon: Icons.backspace_outlined, repeat: true);

  Widget _key(
    String label,
    VoidCallback onTap, {
    int flex = 1,
    IconData? icon,
    bool accent = false,
    String? hint,
    bool repeat = false,
  }) {
    const radius = BorderRadius.all(Radius.circular(6));
    final foreground =
        accent ? const Color(0xff10291d) : const Color(0xfff1f5f2);
    return Expanded(
      flex: flex,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 2),
        child: Semantics(
          key: ValueKey('fallback-key:$label'),
          button: true,
          label: label,
          hint: hint == null ? null : 'Long press for $hint',
          child: Listener(
            onPointerUp: repeat ? (_) => onStopDeleting() : null,
            onPointerCancel: repeat ? (_) => onStopDeleting() : null,
            child: Material(
              color: accent ? const Color(0xff9bdfb1) : const Color(0xff303d36),
              borderRadius: radius,
              child: InkWell(
                canRequestFocus: false,
                borderRadius: radius,
                onTap: onTap,
                onLongPress: repeat
                    ? onStartDeleting
                    : (hint == null ? null : () => onEdit(hint)),
                child: ExcludeSemantics(
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      if (hint != null)
                        Positioned(
                          top: 2,
                          right: 4,
                          child: Text(hint,
                              style: const TextStyle(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w500,
                                  color: Color(0xffc9d8cf))),
                        ),
                      Center(
                        child: icon == null
                            ? Text(label,
                                maxLines: 1,
                                style: TextStyle(
                                  color: foreground,
                                  fontSize: label.length == 1 ? 16 : 12,
                                  fontWeight: FontWeight.w600,
                                ))
                            : Icon(icon, color: foreground, size: 18),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
