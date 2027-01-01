import 'dart:io';
import 'package:flutter/services.dart';
import 'package:flutter/foundation.dart';
import 'dart:ui' show Offset, PlatformDispatcher, Rect;
import 'package:sunvine_scanner/data/services/ios_master_workbook.dart';
import 'package:excel/excel.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:sunvine_scanner/data/models/dispatch_item_model.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';

class ExcelExportService {
  static String _fileNameComponent(String value) {
    final safe = value.trim().replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_');
    if (safe.isEmpty) return 'unknown';
    return safe.length > 64 ? safe.substring(0, 64) : safe;
  }
  static const _masterWorkbook = MethodChannel('sunvine/master-workbook');

  static Future<Uint8List?> populateMaster(Map<String, dynamic> snapshot) async {
    if (!Platform.isIOS) {
      return _masterWorkbook.invokeMethod<Uint8List>('populate', snapshot);
    }
    final template = await rootBundle.load('android/app/src/main/assets/SUNVINE_MASTER_STOCK.xlsm');
    return compute(populateIosMaster, (template.buffer.asUint8List(template.offsetInBytes, template.lengthInBytes), snapshot));
  }

  static Future<String?> saveMaster(Uint8List bytes) async {
    if (!Platform.isIOS) {
      return _masterWorkbook.invokeMethod<String>('save', bytes);
    }
    final directory = await getTemporaryDirectory();
    final name = 'Sunvine_Master_Stock_${DateTime.now().millisecondsSinceEpoch}.xlsm';
    final file = await File('${directory.path}/$name').writeAsBytes(bytes);
    await shareExcelFile(file, 'Sunvine Master Stock');
    return name;
  }

  // --- Design System Colors & Borders ---
  static final _emeraldHeaderBg = ExcelColor.fromHexString('FF15803D');
  static final _emeraldBorder = ExcelColor.fromHexString('FF166534');
  static final _mintSubBg = ExcelColor.fromHexString('FFE8F5E9');
  static final _mintSubText = ExcelColor.fromHexString('FF166534');
  static final _metaLabelBg = ExcelColor.fromHexString('FFF1F5F9');
  static final _metaLabelText = ExcelColor.fromHexString('FF0F172A');
  static final _metaValueText = ExcelColor.fromHexString('FF334155');
  static final _zebraBg = ExcelColor.fromHexString('FFF8FAFC');
  static final _cellBorder = ExcelColor.fromHexString('FFE2E8F0');

  static final _borderThin = Border(
    borderStyle: BorderStyle.Thin,
    borderColorHex: _cellBorder,
  );

  static final _borderHeader = Border(
    borderStyle: BorderStyle.Thin,
    borderColorHex: _emeraldBorder,
  );

  static CellStyle _bannerStyle() => CellStyle(
        backgroundColorHex: _emeraldHeaderBg,
        fontColorHex: ExcelColor.white,
        bold: true,
        fontSize: 14,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
      );

  static CellStyle _subtitleStyle() => CellStyle(
        backgroundColorHex: _mintSubBg,
        fontColorHex: _mintSubText,
        bold: true,
        fontSize: 10,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
      );

  static CellStyle _metaLabelStyle() => CellStyle(
        backgroundColorHex: _metaLabelBg,
        fontColorHex: _metaLabelText,
        bold: true,
        fontSize: 10,
        leftBorder: _borderThin,
        rightBorder: _borderThin,
        topBorder: _borderThin,
        bottomBorder: _borderThin,
        verticalAlign: VerticalAlign.Center,
      );

  static CellStyle _metaValueStyle() => CellStyle(
        backgroundColorHex: ExcelColor.white,
        fontColorHex: _metaValueText,
        fontSize: 10,
        leftBorder: _borderThin,
        rightBorder: _borderThin,
        topBorder: _borderThin,
        bottomBorder: _borderThin,
        verticalAlign: VerticalAlign.Center,
      );

  static CellStyle _headerStyle() => CellStyle(
        backgroundColorHex: _emeraldHeaderBg,
        fontColorHex: ExcelColor.white,
        bold: true,
        fontSize: 10,
        horizontalAlign: HorizontalAlign.Center,
        verticalAlign: VerticalAlign.Center,
        leftBorder: _borderHeader,
        rightBorder: _borderHeader,
        topBorder: _borderHeader,
        bottomBorder: _borderHeader,
      );

  static CellStyle _dataStyle({
    bool isOdd = false,
    bool isMonospace = false,
    HorizontalAlign align = HorizontalAlign.Center,
  }) =>
      CellStyle(
        backgroundColorHex: isOdd ? _zebraBg : ExcelColor.white,
        fontColorHex: isMonospace ? _metaLabelText : _metaValueText,
        bold: isMonospace,
        fontSize: 10,
        horizontalAlign: align,
        verticalAlign: VerticalAlign.Center,
        leftBorder: _borderThin,
        rightBorder: _borderThin,
        topBorder: _borderThin,
        bottomBorder: _borderThin,
      );

  static void _styleRow(
    Sheet sheet,
    int rowIndex,
    List<CellValue?> values,
    List<CellStyle?> styles,
  ) {
    for (int col = 0; col < values.length; col++) {
      final cell = sheet.cell(
        CellIndex.indexByColumnRow(columnIndex: col, rowIndex: rowIndex),
      );
      cell.value = values[col];
      if (col < styles.length && styles[col] != null) {
        cell.cellStyle = styles[col]!;
      }
    }
  }

  static void _applyColumnWidths(Sheet sheet) {
    const colWidths = [8.0, 32.0, 16.0, 18.0, 20.0, 18.0, 24.0];
    for (int col = 0; col < colWidths.length; col++) {
      sheet.setColumnWidth(col, colWidths[col]);
    }
  }

  static Future<File> generateDispatchExcel({
    required String dispatchId,
    required String partyName,
    required String dispatchDate,
    String? challanNo,
    String? vehicleNo,
    String? remarks,
    String? location,
    required List<DispatchItemModel> items,
    bool isMerged = false,
  }) async {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null) {
      excel.rename(defaultSheet, 'Dispatch Serials');
    }

    final sheet = excel['Dispatch Serials'];
    _applyColumnWidths(sheet);

    // Row 0: Company Title Banner
    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 0),
      customValue: TextCellValue('SUNVINE RENEWABLE ENERGY'),
    );
    for (int c = 0; c <= 6; c++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).cellStyle = _bannerStyle();
    }

    // Row 1: Subtitle
    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
      CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 1),
      customValue: TextCellValue('Mobile Barcode Scanner Dispatch Challan'),
    );
    for (int c = 0; c <= 6; c++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1)).cellStyle = _subtitleStyle();
    }

    // Row 3: Metadata - Party & Date
    _styleRow(
      sheet,
      3,
      [
        TextCellValue('Customer / Party Name:'),
        TextCellValue(partyName),
        TextCellValue(''),
        TextCellValue('Dispatch Date:'),
        TextCellValue(dispatchDate),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 4: Metadata - Challan & Vehicle
    _styleRow(
      sheet,
      4,
      [
        TextCellValue('Challan / Invoice No:'),
        TextCellValue(challanNo ?? 'N/A'),
        TextCellValue(''),
        TextCellValue('Vehicle Number:'),
        TextCellValue(vehicleNo ?? 'N/A'),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    final panels = items.where((i) => i.itemType == 'PANEL').toList();
    final inverters = items.where((i) => i.itemType == 'INVERTER').toList();

    // Row 5: Metadata - Panels & Inverters
    _styleRow(
      sheet,
      5,
      [
        TextCellValue('Total Panels:'),
        IntCellValue(panels.length),
        TextCellValue(''),
        TextCellValue('Total Inverters:'),
        IntCellValue(inverters.length),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 6: Metadata - Remarks & Status
    _styleRow(
      sheet,
      6,
      [
        TextCellValue('Remarks:'),
        TextCellValue(remarks ?? 'N/A'),
        TextCellValue(''),
        TextCellValue('Batch Status:'),
        TextCellValue(isMerged ? 'MERGED MULTI-BATCH DISPATCH' : 'SINGLE DISPATCH SESSION'),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 7: Metadata - Total Scanned & Location
    _styleRow(
      sheet,
      7,
      [
        TextCellValue('Total Scanned:'),
        IntCellValue(items.length),
        TextCellValue(''),
        TextCellValue('Location:'),
        TextCellValue(location ?? 'N/A'),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 9: Table Header
    _styleRow(
      sheet,
      9,
      [
        TextCellValue('Sr No.'),
        TextCellValue('Serial Number'),
        TextCellValue('Category'),
        TextCellValue('Brand'),
        TextCellValue('Wattage / Capacity'),
        TextCellValue('DCR Type'),
        TextCellValue('Scanned Time'),
      ],
      List.filled(7, _headerStyle()),
    );

    // Rows 10+: Line Items
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final isOdd = i.isOdd;
      _styleRow(
        sheet,
        10 + i,
        [
          IntCellValue(i + 1),
          TextCellValue(item.serialRaw),
          TextCellValue(item.itemType),
          TextCellValue(item.brand),
          TextCellValue(item.wattageOrCapacity),
          TextCellValue(item.itemType == 'INVERTER'
              ? 'N/A'
              : item.dcrType.replaceAll('_', '-')),
          TextCellValue(item.scannedAt.toLocal().toString().split('.').first),
        ],
        [
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, isMonospace: true, align: HorizontalAlign.Left),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
        ],
      );
    }

    // Save to temp file
    final tempDir = await getTemporaryDirectory();
    final fileName = 'Sunvine_Dispatch_${_fileNameComponent(partyName)}_'
        '${_fileNameComponent(dispatchDate)}_${_fileNameComponent(dispatchId)}.xlsx';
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
    _applyColumnWidths(sheet);

    // Row 0: Company Title Banner
    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 0),
      customValue: TextCellValue('SUNVINE RENEWABLE ENERGY'),
    );
    for (int c = 0; c <= 6; c++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0)).cellStyle = _bannerStyle();
    }

    // Row 1: Subtitle
    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
      CellIndex.indexByColumnRow(columnIndex: 6, rowIndex: 1),
      customValue: TextCellValue('Inward Purchase Stock Manifest'),
    );
    for (int c = 0; c <= 6; c++) {
      sheet.cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1)).cellStyle = _subtitleStyle();
    }

    // Row 3: Metadata - Batch & Date
    _styleRow(
      sheet,
      3,
      [
        TextCellValue('Batch Code:'),
        TextCellValue(batchCode),
        TextCellValue(''),
        TextCellValue('Inward Date:'),
        TextCellValue(inwardDate),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 4: Metadata - Supplier & Challan
    _styleRow(
      sheet,
      4,
      [
        TextCellValue('Supplier Name:'),
        TextCellValue(supplierName.isEmpty ? 'Direct Inward' : supplierName),
        TextCellValue(''),
        TextCellValue('Challan / PO No:'),
        TextCellValue(challanNo ?? 'N/A'),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 5: Metadata - Vehicle & Remarks
    _styleRow(
      sheet,
      5,
      [
        TextCellValue('Vehicle Number:'),
        TextCellValue(vehicleNo ?? 'N/A'),
        TextCellValue(''),
        TextCellValue('Remarks:'),
        TextCellValue(remarks ?? 'N/A'),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    final panels = items.where((i) => (i['itemType'] ?? 'PANEL') == 'PANEL').toList();
    final inverters = items.where((i) => (i['itemType'] ?? 'PANEL') == 'INVERTER').toList();

    // Row 6: Metadata - Totals
    _styleRow(
      sheet,
      6,
      [
        TextCellValue('Total Panels:'),
        IntCellValue(panels.length),
        TextCellValue(''),
        TextCellValue('Total Inverters:'),
        IntCellValue(inverters.length),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
        null,
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 7: Metadata - Total Scanned
    _styleRow(
      sheet,
      7,
      [
        TextCellValue('Total Scanned:'),
        IntCellValue(items.length),
      ],
      [
        _metaLabelStyle(),
        _metaValueStyle(),
      ],
    );

    // Row 9: Table Header
    _styleRow(
      sheet,
      9,
      [
        TextCellValue('Sr No.'),
        TextCellValue('Serial Number'),
        TextCellValue('Item Type'),
        TextCellValue('Brand'),
        TextCellValue('Wattage / Capacity'),
        TextCellValue('Classification'),
        TextCellValue('Scanned At'),
      ],
      List.filled(7, _headerStyle()),
    );

    // Rows 10+: Line Items
    for (int i = 0; i < items.length; i++) {
      final item = items[i];
      final isOdd = i.isOdd;
      _styleRow(
        sheet,
        10 + i,
        [
          IntCellValue(i + 1),
          TextCellValue(item['rawSerial']?.toString() ?? ''),
          TextCellValue(item['itemType']?.toString() ?? 'PANEL'),
          TextCellValue(item['brand']?.toString() ?? ''),
          TextCellValue(item['wattageOrCapacity']?.toString() ?? ''),
          TextCellValue(item['itemType'] == 'INVERTER'
              ? 'N/A'
              : (item['dcrType']?.toString().replaceAll('_', '-') ?? '')),
          TextCellValue(item['scannedAt']?.toString() ?? ''),
        ],
        [
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, isMonospace: true, align: HorizontalAlign.Left),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
          _dataStyle(isOdd: isOdd, align: HorizontalAlign.Center),
        ],
      );
    }

    // Save to temp file
    final tempDir = await getTemporaryDirectory();
    final fileName = 'Sunvine_Inward_${_fileNameComponent(supplierName)}_'
        '${_fileNameComponent(batchCode)}_${_fileNameComponent(inwardDate)}.xlsx';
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

  static Future<File> generateReturnsExcel({
    required List<InventoryItemModel> items,
    required String filterLabel,
  }) async {
    final excel = Excel.createExcel();
    final defaultSheet = excel.getDefaultSheet();
    if (defaultSheet != null) {
      excel.rename(defaultSheet, 'Returns');
    }
    final sheet = excel['Returns'];
    const widths = [8.0, 24.0, 14.0, 18.0, 12.0, 12.0, 14.0, 22.0, 14.0, 16.0];
    for (var col = 0; col < widths.length; col++) {
      sheet.setColumnWidth(col, widths[col]);
    }

    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0),
      CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: 0),
    );
    final titleCell =
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 0));
    titleCell.value = TextCellValue('SUNVINE RETURNS & DAMAGED REPORT');
    titleCell.cellStyle = _bannerStyle();
    for (var c = 1; c < 10; c++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 0))
          .cellStyle = _bannerStyle();
    }

    sheet.merge(
      CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1),
      CellIndex.indexByColumnRow(columnIndex: 9, rowIndex: 1),
    );
    final subCell =
        sheet.cell(CellIndex.indexByColumnRow(columnIndex: 0, rowIndex: 1));
    subCell.value =
        TextCellValue('Filter: $filterLabel  ·  Total Units: ${items.length}');
    subCell.cellStyle = _subtitleStyle();
    for (var c = 1; c < 10; c++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: c, rowIndex: 1))
          .cellStyle = _subtitleStyle();
    }

    _styleRow(
      sheet,
      3,
      [
        TextCellValue('Sr No.'),
        TextCellValue('Serial Number'),
        TextCellValue('Item Type'),
        TextCellValue('Brand'),
        TextCellValue('Capacity'),
        TextCellValue('DCR Type'),
        TextCellValue('Status'),
        TextCellValue('Outward Party'),
        TextCellValue('Outward Date'),
        TextCellValue('Outward Challan'),
      ],
      List.filled(10, _headerStyle()),
    );

    for (var i = 0; i < items.length; i++) {
      final item = items[i];
      final rowStyle = _dataStyle(isOdd: i.isOdd);
      _styleRow(
        sheet,
        4 + i,
        [
          IntCellValue(i + 1),
          TextCellValue(item.serialRaw),
          TextCellValue(item.itemType),
          TextCellValue(item.brand),
          TextCellValue(item.wattageOrCapacity),
          TextCellValue(item.dcrType),
          TextCellValue(item.status),
          TextCellValue(item.outwardParty ?? ''),
          TextCellValue(item.outwardDate ?? ''),
          TextCellValue(item.outwardChallan ?? ''),
        ],
        List.filled(10, rowStyle),
      );
    }

    final bytes = excel.save();
    if (bytes == null) {
      throw Exception('Failed to generate Returns Excel file bytes');
    }
    final tempDir = await getTemporaryDirectory();
    final safeFilter = filterLabel.replaceAll(RegExp(r'[^A-Za-z0-9_-]+'), '_');
    final file = File(
      '${tempDir.path}/Sunvine_Returns_${safeFilter}_${DateTime.now().millisecondsSinceEpoch}.xlsx',
    );
    await file.writeAsBytes(bytes);
    return file;
  }

  static Future<void> shareExcelFile(File file, String summaryText) async {
    final xFile = XFile(file.path, mimeType: 'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet');
    Rect? origin;
    if (Platform.isIOS) {
      final view = PlatformDispatcher.instance.views.first;
      final size = view.physicalSize / view.devicePixelRatio;
      origin = Rect.fromCenter(center: size.center(Offset.zero), width: 1, height: 1);
    }
    await Share.shareXFiles(
      [xFile],
      text: summaryText,
      subject: 'Sunvine Dispatch Challan',
      sharePositionOrigin: origin,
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
