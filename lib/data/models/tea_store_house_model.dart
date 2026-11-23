import 'package:flutter/foundation.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';

@immutable
class TeaStoreHouseMaterialItem {
  final String code;
  final String name;
  final String unit;

  const TeaStoreHouseMaterialItem({
    required this.code,
    required this.name,
    this.unit = 'KG',
  });

  factory TeaStoreHouseMaterialItem.fromJson(Map<String, dynamic> json) {
    return TeaStoreHouseMaterialItem(
      code: (json['code'] ?? '').toString().trim(),
      name: (json['name'] ?? '').toString().trim(),
      unit: (json['unit'] ?? 'KG').toString().trim().toUpperCase(),
    );
  }
}

@immutable
class TeaStoreHouseSummary {
  final String materialCode;
  final String materialName;
  final String uom;
  final double availableStock;
  final double totalReceived;
  final double totalTaken;
  final DateTime? latestTransactionAt;
  final int transactionCount;
  final List<TeaStoreHouseMaterialItem> materialsList;

  const TeaStoreHouseSummary({
    required this.materialCode,
    required this.materialName,
    required this.uom,
    required this.availableStock,
    required this.totalReceived,
    required this.totalTaken,
    this.latestTransactionAt,
    this.transactionCount = 0,
    this.materialsList = const [],
  });

  bool get hasStock => availableStock > 0.0001;

  String get formattedAvailableStock => QuantityFormatter.formatClean(availableStock);
  String get formattedTotalReceived => QuantityFormatter.formatClean(totalReceived);
  String get formattedTotalTaken => QuantityFormatter.formatClean(totalTaken);

  String get formattedLatestTx {
    if (latestTransactionAt == null) return '—';
    return AppDateFormatter.formatWithTime(latestTransactionAt!);
  }

  factory TeaStoreHouseSummary.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic val) {
      if (val == null || val.toString().trim().isEmpty) return null;
      try {
        return DateTime.parse(val.toString()).toLocal();
      } catch (_) {
        return null;
      }
    }

    final rawList = json['materials_list'];
    final List<TeaStoreHouseMaterialItem> parsedMaterials = [];
    if (rawList is List) {
      for (final item in rawList) {
        if (item is Map) {
          parsedMaterials.add(TeaStoreHouseMaterialItem.fromJson(Map<String, dynamic>.from(item)));
        }
      }
    }

    return TeaStoreHouseSummary(
      materialCode: (json['material_code'] ?? 'ASSAM-TEA').toString().trim(),
      materialName: (json['material_name'] ?? 'Assam Tea').toString().trim(),
      uom: (json['uom'] ?? 'KG').toString().trim().toUpperCase(),
      availableStock: (json['available_stock'] as num?)?.toDouble() ?? 0.0,
      totalReceived: (json['total_received'] as num?)?.toDouble() ?? 0.0,
      totalTaken: (json['total_taken'] as num?)?.toDouble() ?? 0.0,
      latestTransactionAt: parseDate(json['latest_transaction_at']),
      transactionCount: (json['transaction_count'] as num?)?.toInt() ?? 0,
      materialsList: parsedMaterials,
    );
  }
}

@immutable
class TeaStoreHouseTransaction {
  final int id;
  final String transactionType; // 'RECEIVED' or 'TAKEN'
  final String materialCode;
  final String materialName;
  final double quantity;
  final String uom;
  final double balanceAfter;
  final int? transferId;
  final String transferRef;
  final String performedBy;
  final String notes;
  final DateTime createdAt;
  final DateTime? date;

  const TeaStoreHouseTransaction({
    required this.id,
    required this.transactionType,
    required this.materialCode,
    required this.materialName,
    required this.quantity,
    required this.uom,
    required this.balanceAfter,
    this.transferId,
    required this.transferRef,
    required this.performedBy,
    this.notes = '',
    required this.createdAt,
    this.date,
  });

  bool get isReceived => transactionType.toUpperCase() == 'RECEIVED';
  bool get isTaken => transactionType.toUpperCase() == 'TAKEN';

  String get formattedQuantity =>
      '${isReceived ? '+' : '−'}${QuantityFormatter.formatClean(quantity)} $uom';

  String get formattedBalanceAfter => '${QuantityFormatter.formatClean(balanceAfter)} $uom';

  String get formattedDateTime => AppDateFormatter.formatWithTime(createdAt);

  factory TeaStoreHouseTransaction.fromJson(Map<String, dynamic> json) {
    DateTime? parseDate(dynamic val) {
      if (val == null || val.toString().trim().isEmpty) return null;
      try {
        return DateTime.parse(val.toString()).toLocal();
      } catch (_) {
        return null;
      }
    }

    final idVal = json['id'];
    final idInt = idVal is num ? idVal.toInt() : (int.tryParse(idVal?.toString() ?? '') ?? 0);

    final trfIdVal = json['transfer_id'];
    final trfIdInt = trfIdVal is num ? trfIdVal.toInt() : (int.tryParse(trfIdVal?.toString() ?? ''));

    final createdParsed = parseDate(json['created_at']) ?? DateTime.now();

    return TeaStoreHouseTransaction(
      id: idInt,
      transactionType: (json['transaction_type'] ?? 'RECEIVED').toString().trim().toUpperCase(),
      materialCode: (json['material_code'] ?? '').toString().trim(),
      materialName: (json['material_name'] ?? 'Assam Tea').toString().trim(),
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0.0,
      uom: (json['uom'] ?? 'KG').toString().trim().toUpperCase(),
      balanceAfter: (json['balance_after'] as num?)?.toDouble() ?? 0.0,
      transferId: trfIdInt,
      transferRef: (json['transfer_ref'] ?? '').toString().trim(),
      performedBy: (json['performed_by'] ?? 'Unknown').toString().trim(),
      notes: (json['notes'] ?? '').toString().trim(),
      createdAt: createdParsed,
      date: parseDate(json['date']),
    );
  }
}

