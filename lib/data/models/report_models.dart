class MaterialDirectoryRow {
  final String materialCode;
  final String description;
  final String category;
  final String unit;
  final double currentStock;
  final double reorderLevel;
  final String shelfLocation;

  MaterialDirectoryRow({
    required this.materialCode,
    required this.description,
    required this.category,
    required this.unit,
    required this.currentStock,
    required this.reorderLevel,
    required this.shelfLocation,
  });

  factory MaterialDirectoryRow.fromJson(Map<String, dynamic> json) {
    return MaterialDirectoryRow(
      materialCode: json['material_code']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      category: json['category']?.toString() ?? 'General',
      unit: json['unit']?.toString() ?? 'kg',
      currentStock: (json['current_stock'] as num?)?.toDouble() ?? 0.0,
      reorderLevel: (json['reorder_level'] as num?)?.toDouble() ?? 0.0,
      shelfLocation: json['shelf_location']?.toString() ?? 'Not Assigned',
    );
  }
}

class DailyLedgerRow {
  final String materialCode;
  final String description;
  final String category;
  final String unit;
  final double openingStock;
  final double purchased;
  final double transferOut;
  final double returnIn;
  final double closingStock;

  DailyLedgerRow({
    required this.materialCode,
    required this.description,
    this.category = 'General',
    required this.unit,
    required this.openingStock,
    required this.purchased,
    required this.transferOut,
    required this.returnIn,
    required this.closingStock,
  });

  factory DailyLedgerRow.fromJson(Map<String, dynamic> json) {
    return DailyLedgerRow(
      materialCode: json['material_code']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      category: json['category']?.toString() ?? 'General',
      unit: json['unit']?.toString() ?? 'kg',
      openingStock: (json['opening_stock'] as num?)?.toDouble() ?? 0.0,
      purchased: (json['purchased'] as num?)?.toDouble() ?? 0.0,
      transferOut: (json['transfer_out'] as num?)?.toDouble() ?? 0.0,
      returnIn: (json['return_in'] as num?)?.toDouble() ?? 0.0,
      closingStock: (json['closing_stock'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class DailyInwardDetail {
  final String invoiceId;
  final String invoiceNo;
  final DateTime? invoiceDate;
  final String vendor;
  final String materialCode;
  final double quantity;
  final String unit;
  final double unitPrice;
  final String lotNo;
  final String batchNo;
  final String remarks;

  DailyInwardDetail({
    required this.invoiceId,
    required this.invoiceNo,
    this.invoiceDate,
    required this.vendor,
    required this.materialCode,
    required this.quantity,
    required this.unit,
    required this.unitPrice,
    required this.lotNo,
    required this.batchNo,
    this.remarks = '',
  });

  factory DailyInwardDetail.fromJson(Map<String, dynamic> json) {
    final inv = json['invoices'] as Map<String, dynamic>?;
    DateTime? parsedDate;
    if (inv != null && inv['date'] != null) {
      parsedDate = DateTime.tryParse(inv['date'].toString());
    } else if (json['date'] != null) {
      parsedDate = DateTime.tryParse(json['date'].toString());
    }

    return DailyInwardDetail(
      invoiceId: (json['invoice_id'] ?? inv?['id'])?.toString() ?? '',
      invoiceNo: (inv?['invoice_no'] ?? json['invoice_no'])?.toString() ?? 'N/A',
      invoiceDate: parsedDate,
      vendor: (inv?['vendor'] ?? json['vendor'])?.toString() ?? 'Unknown Vendor',
      materialCode: json['material']?.toString() ?? json['material_code']?.toString() ?? '',
      quantity: (json['quantity'] as num?)?.toDouble() ?? 0.0,
      unit: json['unit']?.toString() ?? 'kg',
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      lotNo: json['lot_no']?.toString() ?? '',
      batchNo: json['batch_no']?.toString() ?? '',
      remarks: (inv?['remarks'] ?? json['remarks'])?.toString() ?? '',
    );
  }
}

class DepartmentConsumptionRow {
  final String department;
  final String materialCode;
  final String description;
  final String unit;
  final double totalOutward;
  final double totalReturn;
  final double netConsumed;

  DepartmentConsumptionRow({
    required this.department,
    required this.materialCode,
    required this.description,
    required this.unit,
    required this.totalOutward,
    required this.totalReturn,
    required this.netConsumed,
  });

  factory DepartmentConsumptionRow.fromJson(Map<String, dynamic> json) {
    return DepartmentConsumptionRow(
      department: json['department']?.toString() ?? 'General',
      materialCode: json['material_code']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      unit: json['unit']?.toString() ?? 'kg',
      totalOutward: (json['total_outward'] as num?)?.toDouble() ?? 0.0,
      totalReturn: (json['total_return'] as num?)?.toDouble() ?? 0.0,
      netConsumed: (json['net_consumed'] as num?)?.toDouble() ?? 0.0,
    );
  }
}

class MurReportRow {
  final String materialCode;
  final String description;
  final String category;
  final String unit;
  final String shelfLocation;
  final double opening;
  final double purchased;
  final double used;
  final double closing;
  final double utilizationPercent;

  MurReportRow({
    required this.materialCode,
    required this.description,
    required this.category,
    required this.unit,
    required this.shelfLocation,
    required this.opening,
    required this.purchased,
    required this.used,
    required this.closing,
    required this.utilizationPercent,
  });

  factory MurReportRow.fromJson(Map<String, dynamic> json) {
    return MurReportRow(
      materialCode: (json['material_code'] ?? json['code'])?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      category: json['category']?.toString() ?? 'General',
      unit: json['unit']?.toString() ?? 'kg',
      shelfLocation: json['shelf_location']?.toString() ?? 'Not Assigned',
      opening: (json['opening'] as num?)?.toDouble() ?? 0.0,
      purchased: (json['purchased'] as num?)?.toDouble() ?? 0.0,
      used: (json['used'] as num?)?.toDouble() ?? 0.0,
      closing: (json['closing'] as num?)?.toDouble() ?? 0.0,
      utilizationPercent: (json['utilization_percent'] as num?)?.toDouble() ?? 0.0,
    );
  }
}
