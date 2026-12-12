import 'dart:io';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:sunvine_scanner/app/theme.dart';
import 'package:sunvine_scanner/data/services/excel_export_service.dart';
import 'package:sunvine_scanner/data/services/supabase_service.dart';
import 'package:sunvine_scanner/shared/widgets/app_toast.dart';

class MasterExcelDownload extends StatefulWidget {
  const MasterExcelDownload({super.key, required this.scope});
  final SupabaseService scope;

  @override
  State<MasterExcelDownload> createState() => _MasterExcelDownloadState();
}

class _MasterExcelDownloadState extends State<MasterExcelDownload> {
  bool _busy = false;

  Future<void> _download() async {
    if (_busy) return;
    setState(() => _busy = true);
    String message;
    try {
      final client = Supabase.instance.client;
      if (client.auth.currentUser?.id != widget.scope.operatorId) {
        throw const FormatException('Sign in again to export stock.');
      }
      final result = await client
          .rpc('master_excel_snapshot', params: {'p_preview': false});
      final snapshot = Map<String, dynamic>.from(result as Map);
      if (snapshot['over_limit'] == true) {
        throw const FormatException(
            'Stock history exceeds the Excel worksheet limit.');
      }
      if ((snapshot['inward'] as List).isEmpty &&
          (snapshot['outward'] as List).isEmpty) {
        throw const FormatException('No stock movements to export.');
      }
      final bytes = await ExcelExportService.populateMaster(snapshot);
      if (bytes == null) {
        throw const FormatException('Could not generate the workbook.');
      }
      final filename = await ExcelExportService.saveMaster(bytes);
      if (filename == null) {
        throw const FormatException('Workbook was not saved.');
      }
      message = Platform.isIOS ? 'Workbook ready to share.' : 'Saved to Downloads/$filename';
    } on FormatException catch (e) {
      message = e.message;
    } on PlatformException catch (e) {
      message = e.message ?? 'Could not save the workbook.';
    } catch (_) {
      message = 'Export failed. Check your connection and try again.';
    }
    if (!mounted) return;
    setState(() => _busy = false);
    if (message.startsWith('Saved') || message == 'Workbook ready to share.') {
      AppToast.success(context, message);
    } else {
      AppToast.error(context, message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = AppColors.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: OutlinedButton.icon(
        style: OutlinedButton.styleFrom(
          backgroundColor: colors.bgCell,
          foregroundColor: colors.accentText,
          side: BorderSide(color: colors.accentBorder, width: 1.2),
        ),
        onPressed: _busy ? null : _download,
        icon: _busy
            ? SizedBox(
                width: 16,
                height: 16,
                child: CircularProgressIndicator(
                  strokeWidth: 2,
                  color: colors.accentText,
                ),
              )
            : const Icon(Icons.download, size: 18),
        label: Text(_busy ? 'Preparing workbook…' : 'Download Master Excel'),
      ),
    );
  }
}
