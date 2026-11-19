import 'dart:io';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import '../models/dispatch_item_model.dart';

class ExcelExportService {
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
