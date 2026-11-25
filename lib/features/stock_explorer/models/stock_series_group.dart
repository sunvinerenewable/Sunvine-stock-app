import 'package:equatable/equatable.dart';
import 'package:sunvine_scanner/data/models/inventory_item_model.dart';

class StockSeriesGroup extends Equatable {
  final String startSerial;
  final String endSerial;
  final int count;
  final String itemType; // 'PANEL' or 'INVERTER'
  final String brand;
  final String wattageOrCapacity;
  final String dcrType; // 'DCR' or 'NON_DCR'
  final String status; // 'AVAILABLE', 'DISPATCHED', 'QUARANTINED', 'DAMAGED'
  final String inwardDate;
  final String? inwardSupplier;
  final String? inwardChallan;
  final String? operatorEmail;
  final String? outwardParty;
  final String? outwardDate;
  final String? outwardChallan;
  final String? outwardVehicle;
  final List<String> serials;

  const StockSeriesGroup({
    required this.startSerial,
    required this.endSerial,
    required this.count,
    required this.itemType,
    required this.brand,
    required this.wattageOrCapacity,
    required this.dcrType,
    required this.status,
    required this.inwardDate,
    this.inwardSupplier,
    this.inwardChallan,
    this.operatorEmail,
    this.outwardParty,
    this.outwardDate,
    this.outwardChallan,
    this.outwardVehicle,
    required this.serials,
  });

  bool get isRange => startSerial != endSerial;

  String get rangeLabel {
    if (count <= 1) return startSerial;
    return '$startSerial  …  $endSerial';
  }

  /// Builds high-level Inward Lot groups (groups all items sharing the same
  /// delivery batch, brand, wattage, DCR type, status and challan into one structured lot).
  /// This prevents 500 cards when 500 items arrive in a single delivery lot.
  static List<StockSeriesGroup> buildLotGroups(List<InventoryItemModel> items) {
    if (items.isEmpty) return const [];

    final Map<String, List<InventoryItemModel>> buckets = {};
    for (final item in items) {
      final key = [
        item.itemType,
        item.brand,
        item.wattageOrCapacity,
        item.dcrType,
        item.status,
        item.inwardDate,
        item.inwardSupplier ?? '',
        item.inwardChallan ?? '',
        item.operatorEmail ?? '',
        item.outwardParty ?? '',
        item.outwardDate ?? '',
        item.outwardChallan ?? '',
        item.outwardVehicle ?? '',
      ].join('||');
      buckets.putIfAbsent(key, () => []).add(item);
    }

    final groups = <StockSeriesGroup>[];

    for (final bucket in buckets.values) {
      bucket.sort((a, b) => a.serialRaw.compareTo(b.serialRaw));
      final serialList = bucket.map((e) => e.serialRaw).toList();

      final first = bucket.first;
      final last = bucket.last;

      groups.add(StockSeriesGroup(
        startSerial: first.serialRaw,
        endSerial: last.serialRaw,
        count: bucket.length,
        itemType: first.itemType,
        brand: first.brand,
        wattageOrCapacity: first.wattageOrCapacity,
        dcrType: first.dcrType,
        status: first.status,
        inwardDate: first.inwardDate,
        inwardSupplier: first.inwardSupplier,
        inwardChallan: first.inwardChallan,
        operatorEmail: first.operatorEmail,
        outwardParty: first.outwardParty,
        outwardDate: first.outwardDate,
        outwardChallan: first.outwardChallan,
        outwardVehicle: first.outwardVehicle,
        serials: serialList,
      ));
    }

    // Sort: most recent inward date first, then brand, then count desc
    groups.sort((a, b) {
      final d = b.inwardDate.compareTo(a.inwardDate);
      if (d != 0) return d;
      final br = a.brand.compareTo(b.brand);
      if (br != 0) return br;
      return b.count.compareTo(a.count);
    });

    return groups;
  }

  /// Builds series groups, optionally splitting whenever serials are discontinuous.
  static List<StockSeriesGroup> buildSeriesGroups(
    List<InventoryItemModel> items, {
    bool splitOnGaps = true,
  }) {
    if (!splitOnGaps) return buildLotGroups(items);
    if (items.isEmpty) return const [];

    final Map<String, List<InventoryItemModel>> buckets = {};
    for (final item in items) {
      final key = [
        item.itemType,
        item.brand,
        item.wattageOrCapacity,
        item.dcrType,
        item.status,
        item.inwardDate,
        item.inwardSupplier ?? '',
        item.inwardChallan ?? '',
        item.operatorEmail ?? '',
        item.outwardParty ?? '',
        item.outwardDate ?? '',
        item.outwardChallan ?? '',
        item.outwardVehicle ?? '',
      ].join('||');
      buckets.putIfAbsent(key, () => []).add(item);
    }

    final groups = <StockSeriesGroup>[];

    for (final bucket in buckets.values) {
      bucket.sort((a, b) => a.serialRaw.compareTo(b.serialRaw));

      var currentRun = <InventoryItemModel>[bucket.first];
      String? currentPrefix;
      int? currentNum;
      int? currentNumDigits;

      final firstParsed = _parseSerial(bucket.first.serialRaw);
      if (firstParsed != null) {
        currentPrefix = firstParsed.prefix;
        currentNum = firstParsed.number;
        currentNumDigits = firstParsed.digits;
      }

      for (int i = 1; i < bucket.length; i++) {
        final item = bucket[i];
        final parsed = _parseSerial(item.serialRaw);

        final isContiguous = parsed != null &&
            currentPrefix != null &&
            currentNum != null &&
            parsed.prefix == currentPrefix &&
            parsed.digits == currentNumDigits &&
            parsed.number == currentNum + 1;

        if (isContiguous) {
          currentRun.add(item);
          currentNum = parsed.number;
        } else {
          groups.add(_createSingleGroup(currentRun));
          currentRun = [item];
          if (parsed != null) {
            currentPrefix = parsed.prefix;
            currentNum = parsed.number;
            currentNumDigits = parsed.digits;
          } else {
            currentPrefix = null;
            currentNum = null;
            currentNumDigits = null;
          }
        }
      }

      if (currentRun.isNotEmpty) {
        groups.add(_createSingleGroup(currentRun));
      }
    }

    groups.sort((a, b) {
      final d = b.inwardDate.compareTo(a.inwardDate);
      if (d != 0) return d;
      final br = a.brand.compareTo(b.brand);
      if (br != 0) return br;
      return b.count.compareTo(a.count);
    });

    return groups;
  }

  static StockSeriesGroup _createSingleGroup(List<InventoryItemModel> run) {
    final first = run.first;
    final last = run.last;
    return StockSeriesGroup(
      startSerial: first.serialRaw,
      endSerial: last.serialRaw,
      count: run.length,
      itemType: first.itemType,
      brand: first.brand,
      wattageOrCapacity: first.wattageOrCapacity,
      dcrType: first.dcrType,
      status: first.status,
      inwardDate: first.inwardDate,
      inwardSupplier: first.inwardSupplier,
      inwardChallan: first.inwardChallan,
      operatorEmail: first.operatorEmail,
      outwardParty: first.outwardParty,
      outwardDate: first.outwardDate,
      outwardChallan: first.outwardChallan,
      outwardVehicle: first.outwardVehicle,
      serials: run.map((e) => e.serialRaw).toList(),
    );
  }

  static ({String prefix, int number, int digits})? _parseSerial(String serial) {
    final match = RegExp(r'^(.*?)(\d+)$').firstMatch(serial.trim());
    if (match == null) return null;
    final prefix = match.group(1) ?? '';
    final digitsStr = match.group(2) ?? '';
    final number = int.tryParse(digitsStr);
    if (number == null) return null;
    return (prefix: prefix, number: number, digits: digitsStr.length);
  }

  @override
  List<Object?> get props => [
        startSerial,
        endSerial,
        count,
        itemType,
        brand,
        wattageOrCapacity,
        dcrType,
        status,
        inwardDate,
        inwardSupplier,
        inwardChallan,
        operatorEmail,
        outwardParty,
      ];
}
