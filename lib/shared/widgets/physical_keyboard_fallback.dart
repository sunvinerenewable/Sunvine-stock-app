import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:sunvine_scanner/shared/widgets/fallback_keyboard_panel.dart';

Widget buildPhysicalKeyboardFallback(BuildContext context, Widget? child) {
  if (kIsWeb || (defaultTargetPlatform != TargetPlatform.android && defaultTargetPlatform != TargetPlatform.iOS)) {
    return child ?? const SizedBox.shrink();
  }
  return PhysicalKeyboardFallback(child: child ?? const SizedBox.shrink());
}

class ScannerKeyboardButton extends StatelessWidget {
  const ScannerKeyboardButton({super.key});

  Element? _fieldOf(BuildContext context) {
    Element? field;
    context.visitAncestorElements((ancestor) {
      if (ancestor.widget is! TextField) return true;
      field = ancestor;
      return false;
    });
    return field;
  }

  @override
  Widget build(BuildContext context) {
    final scope =
        context.dependOnInheritedWidgetOfExactType<_ScannerKeyboardScope>();
    final editor = scope?.editor;
    final field = _fieldOf(context);
    if (editor == null ||
        field == null ||
        !identical(_fieldOf(editor.context), field)) {
      return const SizedBox.shrink();
    }
    return ExcludeFocus(
      child: IconButton(
        tooltip: 'Open virtual keyboard',
        icon: const Icon(Icons.keyboard_outlined, size: 20),
        onPressed: () => scope!.show(editor),
      ),
    );
  }
}

class _ScannerKeyboardScope extends InheritedWidget {
  const _ScannerKeyboardScope({
    required this.editor,
    required this.show,
    required super.child,
  });

  final EditableTextState? editor;
  final ValueChanged<EditableTextState> show;

  @override
  bool updateShouldNotify(_ScannerKeyboardScope oldWidget) =>
      oldWidget.editor != editor;
}

class PhysicalKeyboardFallback extends StatefulWidget {
  const PhysicalKeyboardFallback({super.key, required this.child});

  final Widget child;

  @override
  State<PhysicalKeyboardFallback> createState() =>
      _PhysicalKeyboardFallbackState();
}

class _PhysicalKeyboardFallbackState extends State<PhysicalKeyboardFallback>
    with WidgetsBindingObserver {
  static const _platform = MethodChannel('sunvine/keyboard');
  EditableTextState? _editor;
  Timer? _timer;
  Timer? _deleteRepeat;
  bool _scannerConnected = false;
  bool _open = false;
  bool _upper = false;
  bool _symbols = false;
  int _focusSession = 0;

  // The physical-keyboard language menu can be visible without a typing IME.
  bool get _systemKeyboardVisible => View.of(context).viewInsets.bottom > 0;

  @override
  void initState() {
    super.initState();
    FocusManager.instance.addListener(_focusChanged);
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) _focusChanged();
    });
  }

  @override
  void dispose() {
    _timer?.cancel();
    _stopDeleting();
    FocusManager.instance.removeListener(_focusChanged);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    _timer?.cancel();
    _focusSession++;
    if (state == AppLifecycleState.resumed) {
      _focusChanged();
    } else if (_scannerConnected) {
      setState(() {
        _scannerConnected = false;
        _open = false;
      });
    }
  }

  @override
  void didChangeMetrics() {
    final editor = _editor;
    if (editor != null &&
        _systemKeyboardVisible &&
        editor.widget.focusNode.hasPrimaryFocus) {
      _dismiss();
    }
  }

  void _focusChanged() {
    _stopDeleting();
    _timer?.cancel();
    final session = ++_focusSession;
    final node = FocusManager.instance.primaryFocus;
    final editor = node?.context?.findAncestorStateOfType<EditableTextState>();
    final field = editor?.widget;
    if (field == null ||
        field.focusNode != node ||
        field.readOnly ||
        field.keyboardType == TextInputType.none) {
      if (_editor != null) setState(() => _editor = null);
      return;
    }
    final activeEditor = editor!;
    setState(() {
      if (_editor != activeEditor) {
        _open = false;
        _upper = field.textCapitalization == TextCapitalization.characters;
        _symbols = false;
      }
      _editor = activeEditor;
      _scannerConnected = false;
    });
    // Give the system IME the first opportunity to open.
    _timer = Timer(const Duration(milliseconds: 400),
        () => _checkKeyboard(activeEditor, session));
  }

  Future<void> _checkKeyboard(EditableTextState editor, int session) async {
    if (!_isActive(editor)) return;
    try {
      final connected =
          await _platform.invokeMethod<bool>('hasScannerKeyboard') == true;
      if (!mounted || session != _focusSession || !_isActive(editor)) {
        return;
      }
      if (connected != _scannerConnected) {
        setState(() {
          _scannerConnected = connected;
          if (!connected) _open = false;
        });
      }
      // Recheck while editing so a scanner can connect or disconnect in place.
      _timer = Timer(
          const Duration(seconds: 1), () => _checkKeyboard(editor, session));
    } on PlatformException {
      // The platform keyboard remains available if detection fails.
    } on MissingPluginException {
      // A full native rebuild installs the platform channel.
    }
  }

  bool _isActive(EditableTextState editor) =>
      editor.mounted &&
      editor.widget.focusNode.hasPrimaryFocus &&
      !editor.widget.readOnly &&
      ModalRoute.of(editor.context)?.isCurrent != false;

  void _dismiss() {
    _stopDeleting();
    if (_open) setState(() => _open = false);
  }

  void _delete() => _edit('', delete: true);

  void _startDeleting() {
    _stopDeleting();
    _delete();
    _deleteRepeat = Timer.periodic(const Duration(milliseconds: 55), (timer) {
      final editor = _editor;
      if (!_open ||
          editor == null ||
          !_isActive(editor) ||
          editor.widget.controller.selection.extentOffset == 0 &&
              editor.widget.controller.selection.isCollapsed ||
          editor.widget.controller.text.isEmpty) {
        _stopDeleting();
        return;
      }
      _delete();
    });
  }

  void _stopDeleting() {
    _deleteRepeat?.cancel();
    _deleteRepeat = null;
  }

  void _show(EditableTextState editor) {
    if (!_isActive(editor) || _systemKeyboardVisible) return;
    setState(() => _open = true);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted && _open && _editor == editor && _isActive(editor)) {
        Scrollable.ensureVisible(editor.context);
      }
    });
  }

  void _edit(String replacement, {bool delete = false}) {
    final editor = _editor;
    if (editor == null || !_isActive(editor)) {
      return;
    }
    final value = editor.widget.controller.value;
    final selection = value.selection;
    final text = value.text;
    var start =
        selection.isValid ? selection.start.clamp(0, text.length) : text.length;
    final end =
        selection.isValid ? selection.end.clamp(0, text.length) : text.length;
    if (delete && start == end && start > 0) {
      start -= text.substring(0, start).characters.last.length;
    }
    editor.userUpdateTextEditingValue(
      TextEditingValue(
        text: text.replaceRange(start, end, replacement),
        selection: TextSelection.collapsed(offset: start + replacement.length),
      ),
      SelectionChangedCause.keyboard,
    );
  }

  void _submit(EditableTextState editor) {
    if (!_isActive(editor)) return;
    final action = editor.widget.textInputAction;
    _dismiss();
    editor.performAction(
      action == null || action == TextInputAction.newline
          ? TextInputAction.done
          : action,
    );
  }

  @override
  Widget build(BuildContext context) {
    final editor = _editor;
    final canShowKeyboard = editor != null &&
        _scannerConnected &&
        _isActive(editor) &&
        MediaQuery.viewInsetsOf(context).bottom == 0;

    final inputType = editor?.widget.keyboardType;
    final numeric = inputType == TextInputType.phone ||
        inputType == TextInputType.number ||
        inputType == const TextInputType.numberWithOptions(decimal: true) ||
        inputType == const TextInputType.numberWithOptions(signed: true) ||
        inputType ==
            const TextInputType.numberWithOptions(signed: true, decimal: true);
    final rows = numeric
        ? const ['123', '456', '789', '-0.+']
        : _symbols
            ? const ['1234567890', r'!@#$%^&*()', '-_+=[]{}', ':;"/\\,?.\'']
            : const ['qwertyuiop', 'asdfghjkl', 'zxcvbnm'];
    final letters = !numeric && !_symbols;
    return LayoutBuilder(
      builder: (context, constraints) {
        final rowHeight = (constraints.maxHeight * 0.44 / (rows.length + 1))
            .clamp(22.0, 54.0);
        return Column(
          children: [
            Expanded(
              child: _ScannerKeyboardScope(
                editor: canShowKeyboard && !_open ? editor : null,
                show: _show,
                child: widget.child,
              ),
            ),
            if (canShowKeyboard && _open)
              _buildKeyboardPanel(
                editor: editor,
                rows: rows,
                rowHeight: rowHeight,
                maxWidth: constraints.maxWidth,
                numeric: numeric,
                letters: letters,
              ),
          ],
        );
      },
    );
  }

  Widget _buildKeyboardPanel({
    required EditableTextState editor,
    required List<String> rows,
    required double rowHeight,
    required double maxWidth,
    required bool numeric,
    required bool letters,
  }) =>
      FallbackKeyboardPanel(
        editor: editor,
        rows: rows,
        rowHeight: rowHeight,
        maxWidth: maxWidth,
        numeric: numeric,
        letters: letters,
        symbols: _symbols,
        upper: _upper,
        onToggleShift: () => setState(() => _upper = !_upper),
        onToggleSymbols: () => setState(() => _symbols = !_symbols),
        onEdit: _edit,
        onDelete: _delete,
        onStartDeleting: _startDeleting,
        onStopDeleting: _stopDeleting,
        onSubmit: () => _submit(editor),
        onDismiss: _dismiss,
      );
}
