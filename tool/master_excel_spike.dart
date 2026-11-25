import 'dart:io';
import 'dart:isolate';

import 'package:excel/excel.dart';
import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart' hide Border, BorderStyle;

// Standalone debug entry point. The scanner entry point never imports it.
void main() {
  if (!kDebugMode) throw UnsupportedError('Debug benchmark only.');
  runApp(const MaterialApp(home: _SpikeScreen()));
}

({int encodeMs, int peakRss, int bytes}) _runSpike() {
  final workbook = Excel.createExcel();
  workbook.rename('Sheet1', 'INWARD');
  for (final name in ['INWARD', 'OUTWARD']) {
    final sheet = workbook[name];
    sheet.cell(CellIndex.indexByString('A1')).value = TextCellValue(name);
    final style = CellStyle(
      fontFamily: 'Consolas',
      bottomBorder: Border(borderStyle: BorderStyle.Thin),
    );
    for (var column = 1; column <= 100; column++) {
      sheet
          .cell(CellIndex.indexByColumnRow(columnIndex: column, rowIndex: 1))
          .value = const DateCellValue(year: 2026, month: 1, day: 1);
      for (var row = 9; row < 109; row++) {
        final cell = sheet.cell(CellIndex.indexByColumnRow(
          columnIndex: column,
          rowIndex: row,
        ));
        cell.value = TextCellValue('00Ab-$column-$row');
        cell.cellStyle = style;
      }
    }
  }
  final timer = Stopwatch()..start();
  final bytes = workbook.encode();
  timer.stop();
  if (bytes == null) throw StateError('Workbook encoding failed.');
  return (
    encodeMs: timer.elapsedMilliseconds,
    peakRss: ProcessInfo.maxRss,
    bytes: bytes.length,
  );
}

class _SpikeScreen extends StatefulWidget {
  const _SpikeScreen();

  @override
  State<_SpikeScreen> createState() => _SpikeScreenState();
}

class _SpikeScreenState extends State<_SpikeScreen> {
  bool _running = false;
  String? _result;
  int _baselineRss = ProcessInfo.currentRss;

  String _mib(int bytes) => (bytes / (1024 * 1024)).toStringAsFixed(1);

  Future<void> _benchmark() async {
    setState(() {
      _baselineRss = ProcessInfo.currentRss;
      _running = true;
      _result = null;
    });
    String result;
    try {
      final measured = await Isolate.run(_runSpike);
      result = 'Encode time: ${measured.encodeMs} ms\n'
          'Peak process RSS: ${_mib(measured.peakRss)} MiB\n'
          'Peak above baseline: ${_mib(measured.peakRss - _baselineRss)} MiB\n'
          'Workbook size: ${measured.bytes} bytes\n'
          'Use a fresh app launch for each comparison.';
    } catch (error) {
      result = 'Benchmark failed: $error';
    }
    if (!mounted) return;
    setState(() {
      _running = false;
      _result = result;
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Master Excel benchmark')),
        body: ListView(
          padding: const EdgeInsets.all(24),
          children: [
            Text('Baseline RSS: ${_mib(_baselineRss)} MiB'),
            FilledButton(
              onPressed: _running ? null : _benchmark,
              child: const Text('Build 20,000-serial workbook'),
            ),
            if (_running) const LinearProgressIndicator(),
            if (_result case final result?) SelectableText(result),
          ],
        ),
      );
}
