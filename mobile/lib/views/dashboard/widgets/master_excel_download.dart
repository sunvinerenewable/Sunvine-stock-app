import 'package:collection/collection.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../services/excel_export_service.dart';
import '../../../services/supabase_service.dart';

class MasterExcelDownload extends StatefulWidget {
  const MasterExcelDownload({super.key, required this.scope});
  final SupabaseService scope;

  @override
  State<MasterExcelDownload> createState() => _MasterExcelDownloadState();
}

class _MasterExcelDownloadState extends State<MasterExcelDownload> {
  String? get _accessMessage {
    if (!SupabaseService.scopedMode) {
      return 'This build opens without sign-in. Open the signed-in Excel build to export stock.';
    }
    if (!SupabaseService.masterExcelEnabled) {
      return 'Master Excel is disabled in this build.';
    }
    return null;
  }

  late var _availability = _snapshot(true, {});
  bool _open = false;

  Future<Map<String, dynamic>> _snapshot(
      bool preview, Map<String, String> filters) async {
    final client = Supabase.instance.client;
    if (client.auth.currentUser?.id != widget.scope.operatorId) {
      throw StateError('Sign in to export warehouse stock.');
    }
    final json = await client.rpc('master_excel_snapshot', params: {
      'p_warehouse_id': null,
      'p_preview': preview,
      ...filters,
    });
    return Map<String, dynamic>.from(json as Map);
  }

  @override
  Widget build(BuildContext context) => FutureBuilder<Map<String, dynamic>?>(
        future: _accessMessage == null ? _availability : null,
        builder: (context, snapshot) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: OutlinedButton.icon(
              icon: const Icon(Icons.download),
              label: const Text('Download Master Excel'),
              onPressed: _open ||
                      snapshot.connectionState == ConnectionState.waiting
                  ? null
                  : () async {
                      setState(() => _open = true);
                      try {
                        if (!snapshot.hasData) {
                          await showDialog<void>(
                            context: context,
                            builder: (context) => AlertDialog(
                              title: const Text('Master Excel unavailable'),
                              content: Text(_accessMessage ??
                                  'The server could not verify export access. Check your session and warehouse membership, then retry.'),
                              actions: [
                                if (_accessMessage == null)
                                  TextButton(
                                    onPressed: () {
                                      Navigator.pop(context);
                                      setState(() =>
                                          _availability = _snapshot(true, {}));
                                    },
                                    child: const Text('Retry'),
                                  ),
                                TextButton(
                                    onPressed: () => Navigator.pop(context),
                                    child: const Text('Close')),
                              ],
                            ),
                          );
                          return;
                        }
                        await showDialog<void>(
                          context: context,
                          barrierDismissible: false,
                          builder: (_) => _ExportDialog(
                              snapshot: _snapshot, initial: snapshot.data!),
                        );
                      } finally {
                        if (mounted) setState(() => _open = false);
                      }
                    },
            ),
          );
        },
      );
}

class _ExportDialog extends StatefulWidget {
  const _ExportDialog({required this.snapshot, required this.initial});
  final Future<Map<String, dynamic>> Function(bool, Map<String, String>)
      snapshot;
  final Map<String, dynamic> initial;

  @override
  State<_ExportDialog> createState() => _ExportDialogState();
}

class _ExportDialogState extends State<_ExportDialog> {
  static const _fields = {
    'p_from': 'From date (YYYY-MM-DD)',
    'p_to': 'To date (YYYY-MM-DD)',
    'p_brand': 'Brand',
    'p_serial': 'Serial (exact)',
  };
  static const _equality = MapEquality();
  final _filters = <String, String>{};
  late Map<String, dynamic> _preview = widget.initial;
  Map<String, String>? _reviewed = const {};
  bool _busy = false;
  String? _message;

  Future<void> _export(bool filtered) async {
    final filters =
        filtered ? Map<String, String>.from(_filters) : <String, String>{};
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final preview = await widget.snapshot(true, filters);
      if (!mounted) return;
      final changed = !_equality.equals(_reviewed, filters) ||
          !_equality.equals(_preview, preview);
      setState(() {
        _preview = preview;
        _reviewed = filters;
      });
      if (preview['over_limit'] == true ||
          (preview['inward_columns'] as num) > 14 ||
          (preview['outward_columns'] as num) > 14) {
        setState(() => _message =
            'The template fits 14 batches per sheet. Select a narrower date range.');
        return;
      }
      if (changed) {
        setState(() => _message =
            'Review the updated details, then tap the same export action again.');
        return;
      }
      final full = await widget.snapshot(false, filters);
      final summary = Map<String, dynamic>.from(full)
        ..remove('inward')
        ..remove('outward');
      final reviewed = Map<String, dynamic>.from(preview)
        ..remove('inward')
        ..remove('outward');
      if (!_equality.equals(summary, reviewed) || full['over_limit'] == true) {
        if (mounted)
          setState(() {
            _preview = summary;
            _reviewed = null;
            _message =
                'Stock history changed. Review the updated details and retry.';
          });
        return;
      }
      final inwardCount = _serialCount(full['inward'] as List);
      final outwardCount = _serialCount(full['outward'] as List);
      if (inwardCount == 0 && outwardCount == 0) {
        if (mounted) {
          setState(() => _message = 'No verified movements match this export.');
        }
        return;
      }
      final bytes = await ExcelExportService.populateMaster(full);
      if (!mounted) return;
      if (bytes == null) return;
      final filename = await ExcelExportService.saveMaster(bytes);
      if (!mounted) return;
      if (filename == null) await ExcelExportService.shareMaster(bytes);
      if (mounted) {
        setState(() => _message = filename == null
            ? 'Workbook ready to share. INWARD: $inwardCount. OUTWARD: $outwardCount.'
            : 'Saved to Downloads/$filename\nINWARD: $inwardCount. OUTWARD: $outwardCount.');
      }
    } on PlatformException catch (error) {
      if (mounted) {
        setState(() => _message =
            error.message ?? 'Could not fill the selected workbook.');
      }
    } catch (_) {
      if (mounted)
        setState(() => _message =
            'Export failed. Check your connection and filters, then retry.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  int _serialCount(List movements) => movements.fold<int>(
        0,
        (total, movement) => total + (movement['serials'] as List).length,
      );

  @override
  Widget build(BuildContext context) {
    final sizeKiB = ((_preview['estimated_bytes'] as num) / 1024).ceil();
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: const Text('Download Master Excel'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(masterCoverage(_preview)),
              Text('Estimated size $sizeKiB KiB'),
              for (final field in _fields.entries)
                TextField(
                  enabled: !_busy,
                  decoration: InputDecoration(labelText: field.value),
                  onChanged: (value) {
                    if (value.trim().isEmpty) {
                      _filters.remove(field.key);
                    } else {
                      _filters[field.key] = value.trim();
                    }
                  },
                ),
              if (_busy) const LinearProgressIndicator(),
              if (_message case final text?) Text(text),
            ],
          ),
        ),
        actions: [
          TextButton(
              onPressed: _busy ? null : () => Navigator.pop(context),
              child: const Text('Close')),
          TextButton(
              onPressed: _busy ? null : () => _export(true),
              child: const Text('Export Filtered')),
          FilledButton(
              onPressed: _busy ? null : () => _export(false),
              child: const Text('Export Full Master')),
        ],
      ),
    );
  }
}
