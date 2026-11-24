import 'dart:io';
import 'package:flutter/services.dart';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sunvine_scanner/data/models/dispatch_item_model.dart';

class ExcelExportService {
  static const _masterWorkbook = MethodChannel('sunvine/master-workbook');

  static Future<Uint8List?> populateMaster(Map<String, dynamic> snapshot) =>
      _masterWorkbook.invokeMethod<Uint8List>('populate', snapshot);

  static Future<String?> saveMaster(Uint8List bytes) =>
      _masterWorkbook.invokeMethod<String>('save', bytes);

  static Future<void> shareMaster(List<int> bytes) async {
    final cache = await getTemporaryDirectory();
    final directory = await cache.createTemp('sunvine-master-');
    final file = File('${directory.path}/Sunvine_Master_Stock.xlsx');
    await file.writeAsBytes(bytes, flush: true);
    await Share.shareXFiles([
      XFile(file.path, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
    ], subject: 'Sunvine Master Stock');
  }

  static Future<File> generateDispatchExcel({
    required String dispatchId,
    required String partyName,
    required String dispatchDate,
    String? challanNo,
    String? vehicleNo,
    required List<DispatchItemModel> items,
    bool isMerged = false,
  }) async {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null) {
      excel.rename(defaultSheet, 'Dispatch Serials');
    }

    final sheet = excel['Dispatch Serials'];

    // Company Header
    sheet.appendRow([TextCellValue('SUNVINE RENEWABLE ENERGY')]);
    sheet.appendRow([TextCellValue('Mobile Barcode Scanner Dispatch Challan')]);
    sheet.appendRow([]);

    // Metadata
    sheet.appendRow([
      TextCellValue('Customer / Party Name:'),
      TextCellValue(partyName),
      TextCellValue(''),
      TextCellValue('Dispatch Date:'),
      TextCellValue(dispatchDate),
    ]);
    sheet.appendRow([
      TextCellValue('Challan / Invoice No:'),
      TextCellValue(challanNo ?? 'N/A'),
      TextCellValue(''),
      TextCellValue('Vehicle Number:'),
      TextCellValue(vehicleNo ?? 'N/A'),
    ]);

    final panels = items.where((i) => i.itemType == 'PANEL').toList();
    final inverters = items.where((i) => i.itemType == 'INVERTER').toList();

    sheet.appendRow([
      TextCellValue('Total Panels:'),
      IntCellValue(panels.length),
      TextCellValue(''),
      TextCellValue('Total Inverters:'),
      IntCellValue(inverters.length),
    ]);
    sheet.appendRow([
      TextCellValue('Batch Status:'),
      TextCellValue(isMerged ? 'MERGED MULTI-BATCH DISPATCH' : 'SINGLE DISPATCH SESSION'),
    ]);
    sheet.appendRow([]);

    // Serial Columns
    final tableHeader = [
      TextCellValue('Sr No.'),
      TextCellValue('Serial Number'),
      TextCellValue('Category'),
      TextCellValue('Brand'),
      TextCellValue('Wattage / Capacity'),
      TextCellValue('DCR Type'),
      TextCellValue('Scanned Time'),
    ];
    sheet.appendRow(tableHeader);

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      sheet.appendRow([
        IntCellValue(i + 1),
        TextCellValue(item.serialRaw),
        TextCellValue(item.itemType),
        TextCellValue(item.brand),
        TextCellValue(item.wattageOrCapacity),
        TextCellValue(item.dcrType),
        TextCellValue(item.scannedAt.toLocal().toString().split('.').first),
      ]);
    }

    // Save to temp file
    final tempDir = await getTemporaryDirectory();
    final cleanParty = partyName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final fileName = 'Sunvine_Dispatch_${cleanParty}_${dispatchDate}_$dispatchId.xlsx';
    final filePath = '${tempDir.path}/$fileName';

    final bytes = excel.save();
    if (bytes != null) {
      final file = File(filePath);
      await file.writeAsBytes(bytes);
      return file;
    } else {
      throw Exception('Failed to generate Excel file bytes');
    }
  }

  static Future<File> generateInwardExcel({
    required String batchCode,
    required String supplierName,
    required String inwardDate,
    String? challanNo,
    String? vehicleNo,
    String? remarks,
    required List<Map<String, dynamic>> items,
  }) async {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null) {
      excel.rename(defaultSheet, 'Inward Stock');
    }

    final sheet = excel['Inward Stock'];

    // Header
    sheet.appendRow([TextCellValue('SUNVINE RENEWABLE ENERGY')]);
    sheet.appendRow([TextCellValue('Inward Purchase Stock Manifest')]);
    sheet.appendRow([]);

    // Metadata
    sheet.appendRow([
      TextCellValue('Batch Code:'),
      TextCellValue(batchCode),
      TextCellValue(''),
      TextCellValue('Inward Date:'),
      TextCellValue(inwardDate),
    ]);
    sheet.appendRow([
      TextCellValue('Supplier Name:'),
      TextCellValue(supplierName.isEmpty ? 'Direct Inward' : supplierName),
      TextCellValue(''),
      TextCellValue('Challan / PO No:'),
      TextCellValue(challanNo ?? 'N/A'),
    ]);
    sheet.appendRow([
      TextCellValue('Vehicle Number:'),
      TextCellValue(vehicleNo ?? 'N/A'),
      TextCellValue(''),
      TextCellValue('Remarks:'),
      TextCellValue(remarks ?? 'N/A'),
    ]);

    final panels = items.where((i) => (i['itemType'] ?? 'PANEL') == 'PANEL').toList();
    final inverters = items.where((i) => (i['itemType'] ?? 'PANEL') == 'INVERTER').toList();

    sheet.appendRow([
      TextCellValue('Total Panels:'),
      IntCellValue(panels.length),
      TextCellValue(''),
      TextCellValue('Total Inverters:'),
      IntCellValue(inverters.length),
    ]);
    sheet.appendRow([
      TextCellValue('Total Scanned:'),
      IntCellValue(items.length),
    ]);
    sheet.appendRow([]);

    // Serial Columns
    final tableHeader = [
      TextCellValue('Sr No.'),
      TextCellValue('Serial Number'),
      TextCellValue('Item Type'),
      TextCellValue('Brand'),
      TextCellValue('Wattage / Capacity'),
      TextCellValue('Classification'),
      TextCellValue('Scanned At'),
    ];
    sheet.appendRow(tableHeader);

    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      sheet.appendRow([
        IntCellValue(i + 1),
        TextCellValue(item['rawSerial']?.toString() ?? ''),
        TextCellValue(item['itemType']?.toString() ?? 'PANEL'),
        TextCellValue(item['brand']?.toString() ?? ''),
        TextCellValue(item['wattageOrCapacity']?.toString() ?? ''),
        TextCellValue(item['dcrType']?.toString() ?? 'NON_DCR'),
        TextCellValue(item['scannedAt']?.toString() ?? ''),
      ]);
    }

    // Save to temp file
    final tempDir = await getTemporaryDirectory();
    final cleanSupplier = supplierName.replaceAll(RegExp(r'[^a-zA-Z0-9_\-]'), '_');
    final fileName = 'Sunvine_Inward_${cleanSupplier}_${batchCode}_$inwardDate.xlsx';
    final filePath = '${tempDir.path}/$fileName';

    final bytes = excel.save();
    if (bytes != null) {
      final file = File(filePath);
      await file.writeAsBytes(bytes);
      return file;
    } else {
      throw Exception('Failed to generate Excel file bytes');
    }
  }

  static Future<void> shareExcelFile(File file, String summaryText) async {
    final xFile = XFile(file.path, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    await Share.shareXFiles(
      [xFile],
      text: summaryText,
      subject: 'Sunvine Dispatch Challan',
    );
  }
}

String masterCoverage(Map<String, dynamic> snapshot) {
  final from = snapshot['verified_from'];
  final to = snapshot['verified_to'];
  final period = from == null ? 'No verified inward period' : 'Verified inward period $from to $to';
  final excludedFrom = snapshot['excluded_receipts_from'];
  final excludedPeriod = excludedFrom == null ? '' : ' ($excludedFrom to ${snapshot['excluded_receipts_to']})';
  final legacy = snapshot['unlinked_inward_serials'] ?? 0;
  return '$period. Excluded unverified receipts: ${snapshot['excluded_receipts']}$excludedPeriod. '
      'Serial count on unverified receipts: ${snapshot['excluded_receipt_serials'] ?? 0}. '
      'Actual stock serials included without receipt links: $legacy. '
      'Excluded mismatched dispatches: ${snapshot['excluded_dispatches']}.';
}
