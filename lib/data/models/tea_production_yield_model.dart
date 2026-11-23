class TeaYieldConsumedItem {
  final int id;
  final DateTime? date;
  final String materialCode;
  final String description;
  final String? teaType;
  final double consumedQty;
  final String unit;
  final String shift;
  final String? operatorName;
  final String? notes;

  const TeaYieldConsumedItem({
    required this.id,
    this.date,
    required this.materialCode,
    required this.description,
    this.teaType,
    required this.consumedQty,
    required this.unit,
    required this.shift,
    this.operatorName,
    this.notes,
  });

  factory TeaYieldConsumedItem.fromJson(Map<String, dynamic> json) {
    return TeaYieldConsumedItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      date: json['date'] != null ? DateTime.tryParse(json['date'].toString()) : null,
      materialCode: json['material_code']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      teaType: json['tea_type']?.toString(),
      consumedQty: (json['consumed_qty'] as num?)?.toDouble() ?? 0.0,
      unit: json['unit']?.toString() ?? 'KG',
      shift: json['shift']?.toString() ?? 'Day Shift',
      operatorName: json['operator_name']?.toString(),
      notes: json['notes']?.toString(),
    );
  }
}

class TeaYieldStorageBatch {
  final int id;
  final String batchNo;
  final String materialCode;
  final String description;
  final double receivedQuantity;
  final double availableQuantity;
  final String uom;
  final double unitWeightKg;
  final double totalWeightKg;
  final String? rackLocation;
  final DateTime? batchDate;

  const TeaYieldStorageBatch({
    required this.id,
    required this.batchNo,
    required this.materialCode,
    required this.description,
    required this.receivedQuantity,
    required this.availableQuantity,
    required this.uom,
    required this.unitWeightKg,
    required this.totalWeightKg,
    this.rackLocation,
    this.batchDate,
  });

  factory TeaYieldStorageBatch.fromJson(Map<String, dynamic> json) {
    return TeaYieldStorageBatch(
      id: (json['id'] as num?)?.toInt() ?? 0,
      batchNo: json['batch_no']?.toString() ?? '',
      materialCode: json['material_code']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      receivedQuantity: (json['received_quantity'] as num?)?.toDouble() ?? 0.0,
      availableQuantity: (json['available_quantity'] as num?)?.toDouble() ?? 0.0,
      uom: json['uom']?.toString() ?? 'PKT',
      unitWeightKg: (json['unit_weight_kg'] as num?)?.toDouble() ?? 1.0,
      totalWeightKg: (json['total_weight_kg'] as num?)?.toDouble() ?? 0.0,
      rackLocation: json['rack_location']?.toString(),
      batchDate: json['batch_date'] != null ? DateTime.tryParse(json['batch_date'].toString()) : null,
    );
  }
}

class TeaProductionYieldModel {
  final String lotNo;
  final DateTime? productionDate;
  final List<String> shifts;
  final double totalInputKg;
  final double totalOutputPackets;
  final double totalOutputKg;
  final double varianceKg;
  final double yieldPercentage;
  final String status;
  final List<TeaYieldConsumedItem> consumedItems;
  final List<TeaYieldStorageBatch> storageBatches;

  const TeaProductionYieldModel({
    required this.lotNo,
    this.productionDate,
    required this.shifts,
    required this.totalInputKg,
    required this.totalOutputPackets,
    required this.totalOutputKg,
    required this.varianceKg,
    required this.yieldPercentage,
    required this.status,
    required this.consumedItems,
    required this.storageBatches,
  });

  bool get isPendingPackaging => status == 'PENDING_PACKAGING';
  bool get isHighLoss => status == 'HIGH_LOSS';
  bool get isUnmatchedStorage => status == 'UNMATCHED_STORAGE';
  bool get isReconciled => status == 'RECONCILED';

  String get displayStatus {
    switch (status) {
      case 'PENDING_PACKAGING':
        return 'Pending Packaging';
      case 'HIGH_LOSS':
        return 'High Process Loss';
      case 'UNMATCHED_STORAGE':
        return 'Storage Only (No Consumption)';
      case 'RECONCILED':
      default:
        return 'Reconciled';
    }
  }

  factory TeaProductionYieldModel.fromJson(Map<String, dynamic> json) {
    final rawConsumed = json['consumed_items'] as List<dynamic>? ?? [];
    final rawBatches = json['storage_batches'] as List<dynamic>? ?? [];
    final rawShifts = json['shifts'] as List<dynamic>? ?? [];

    return TeaProductionYieldModel(
      lotNo: json['lot_no']?.toString() ?? '',
      productionDate: json['production_date'] != null ? DateTime.tryParse(json['production_date'].toString()) : null,
      shifts: rawShifts.map((s) => s.toString()).toList(),
      totalInputKg: (json['total_input_kg'] as num?)?.toDouble() ?? 0.0,
      totalOutputPackets: (json['total_output_packets'] as num?)?.toDouble() ?? 0.0,
      totalOutputKg: (json['total_output_kg'] as num?)?.toDouble() ?? 0.0,
      varianceKg: (json['variance_kg'] as num?)?.toDouble() ?? 0.0,
      yieldPercentage: (json['yield_percentage'] as num?)?.toDouble() ?? 0.0,
      status: json['status']?.toString() ?? 'PENDING_PACKAGING',
      consumedItems: rawConsumed
          .map((i) => TeaYieldConsumedItem.fromJson(Map<String, dynamic>.from(i as Map)))
          .toList(),
      storageBatches: rawBatches
          .map((b) => TeaYieldStorageBatch.fromJson(Map<String, dynamic>.from(b as Map)))
          .toList(),
    );
  }
}
