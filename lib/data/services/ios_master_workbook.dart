import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:xml/xml.dart';

const _templateHash =
    'b19f0530138fa6b6566452d45bcff16dda716986741524ae65e128a4fc8fcbf1';

Uint8List populateIosMaster((Uint8List, Map<String, dynamic>) input) {
  final (template, snapshot) = input;
  if (sha256.convert(template).toString() != _templateHash) {
    throw const FormatException('Invalid master workbook template.');
  }
  final inward = snapshot['inward'] as List;
  final outward = snapshot['outward'] as List;
  final outwardFirst = inward.isEmpty && outward.isNotEmpty;
  final source = ZipDecoder().decodeBytes(template, verify: true);
  final output = Archive();
  for (final part in source.files) {
    final name = part.name;
    if (name == 'xl/worksheets/sheet1.xml' ||
        name == 'xl/worksheets/sheet2.xml' ||
        (outwardFirst && name == 'xl/workbook.xml')) {
      final document =
          XmlDocument.parse(utf8.decode(part.content as List<int>));
      if (name == 'xl/workbook.xml') {
        _first(document, 'workbookView').setAttribute('activeTab', '1');
      } else {
        final isInward = name.endsWith('sheet1.xml');
        _populateSheet(document, isInward ? inward : outward, isInward);
        if (outwardFirst) {
          _first(document, 'sheetView')
              .setAttribute('tabSelected', isInward ? null : '1');
        }
      }
      final bytes = utf8.encode(document.toXmlString());
      output.addFile(ArchiveFile(name, bytes.length, bytes));
    } else {
      output.addFile(part);
    }
  }
  return Uint8List.fromList(ZipEncoder().encode(output)!);
}

XmlElement _first(XmlNode node, String name) =>
    node.findAllElements(name).first;

List<XmlElement> _cells(XmlElement row) => row.findElements('c').toList();

XmlElement _shallow(XmlElement element) => XmlElement(element.name.copy(),
    element.attributes.map((attribute) => attribute.copy()));

void _inline(XmlElement cell, Object value) {
  final text = value.toString();
  for (final rune in text.runes) {
    if (rune < 32 && rune != 9 && rune != 10 && rune != 13 ||
        rune == 0xfffe ||
        rune == 0xffff ||
        rune >= 0xd800 && rune <= 0xdfff) {
      throw const FormatException('Invalid workbook text.');
    }
  }
  cell.children.clear();
  cell.setAttribute('t', 'inlineStr');
  cell.children.add(XmlElement(XmlName('is'), [], [
    XmlElement(XmlName('t'),
        [XmlAttribute(XmlName('space', 'xml'), 'preserve')], [XmlText(text)])
  ]));
}

String _columnName(int index) {
  var name = '';
  for (var value = index + 1; value > 0; value = (value - 1) ~/ 26) {
    name = String.fromCharCode(65 + (value - 1) % 26) + name;
  }
  return name;
}

int _excelDate(Object? raw) {
  final text = raw.toString();
  final date = DateTime.tryParse(text);
  if (date == null || date.toIso8601String().substring(0, 10) != text) {
    throw const FormatException('Invalid movement date.');
  }
  return DateTime.utc(date.year, date.month, date.day)
      .difference(DateTime.utc(1899, 12, 30))
      .inDays;
}

void _populateSheet(XmlDocument document, List movements, bool inward) {
  if (movements.length > 16383) {
    throw const FormatException('Too many batch columns.');
  }
  final data = _first(document, 'sheetData');
  final rows = data.findElements('row').toList();
  final inserted = rows[10].copy();
  data.children.insert(data.children.indexOf(rows[11]), inserted);
  rows.insert(11, inserted);
  for (var i = 11; i < rows.length; i++) {
    rows[i].setAttribute('r', '${i + 1}');
    final cells = _cells(rows[i]);
    for (var j = 0; j < cells.length; j++) {
      cells[j].setAttribute('r', '${_columnName(j)}${i + 1}');
    }
  }
  if (inward) {
    _inline(_cells(rows[3]).first, 'Invoice / Challan No.');
    _inline(_cells(inserted).first, 'Vehicle No.');
  } else {
    _inline(_cells(inserted).first, 'Location');
  }
  const totalRow = 13;
  final templateRows = rows.length;
  final lastTemplate = rows.last;
  final styles = rows.map((row) => _cells(row).last).toList();
  final width = movements.length > 14 ? movements.length : 14;
  final lastColDef = document.findAllElements('col').last;
  lastColDef.setAttribute('max', '${width + 1}');
  if (!inward) {
    lastColDef.setAttribute('width', '38');
  }
  for (var i = 0; i < width; i++) {
    final column = _columnName(i + 1);
    final movement = i < movements.length ? movements[i] as Map : null;
    final serials = movement == null
        ? const []
        : ((!inward && movement['serial_labels'] is List)
            ? movement['serial_labels']
            : movement['serials']) as List;
    if (serials.length > 1048576 - totalRow) {
      throw const FormatException('Too many serials in a batch.');
    }
    final headers = <Object?>[];
    if (movement != null) {
      headers.addAll([
        _excelDate(movement['date']),
        ...movement['metadata'] as List,
        movement[inward ? 'pallet_id' : 'brand'],
        movement[inward ? 'warehouse_name' : 'capacity'],
        movement['remarks'],
      ]);
      if (inward) {
        if (headers[3] == 'INVERTER') {
          headers[6] = 'INVERTER';
        } else if (headers[6] == 'NON_DCR') {
          headers[6] = 'NON-DCR';
        }
        headers.add(movement['vehicle_no']);
      } else {
        headers.add(movement['location']);
      }
    }
    for (var r = 2; r <= totalRow + serials.length; r++) {
      if (r > rows.length) {
        final row = _shallow(lastTemplate)..setAttribute('r', '$r');
        final label = _shallow(_cells(lastTemplate).first)
          ..setAttribute('r', 'A$r');
        _inline(label, 'Serial No. ${r - totalRow}');
        row.children.add(label);
        data.children.add(row);
        rows.add(row);
      }
      final row = rows[r - 1];
      final XmlElement cell;
      if (r <= templateRows && i < 14) {
        cell = _cells(row)[i + 1];
      } else {
        cell = _shallow(styles[(r < templateRows ? r : templateRows) - 1])
          ..setAttribute('r', '$column$r');
        row.children.add(cell);
      }
      cell.children.clear();
      cell.setAttribute('t', null);
      if (r == totalRow) {
        final end = totalRow + serials.length > templateRows
            ? totalRow + serials.length
            : templateRows;
        cell.children.addAll([
          XmlElement(XmlName('f'), [],
              [XmlText('COUNTA($column${totalRow + 1}:$column$end)')]),
          XmlElement(XmlName('v'), [], [XmlText('${serials.length}')]),
        ]);
      } else if (movement != null) {
        final value = r < totalRow ? headers[r - 2] : serials[r - totalRow - 1];
        if (r == 2) {
          cell.setAttribute('s', '40');
          cell.children.add(XmlElement(XmlName('v'), [], [XmlText('$value')]));
        } else if (value != null) {
          _inline(cell, value);
        }
      }
    }
  }
  _first(document, 'dimension')
      .setAttribute('ref', 'A1:${_columnName(width)}${rows.length}');
}
