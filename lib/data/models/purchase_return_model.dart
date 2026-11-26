class PurchaseReturnItemModel {
  final int id;
  final int returnId;
  final int? invoiceItemId;
  final int invoiceId;
  final String material;
  final String description;
  final String category;
  final String unit;
  final double invoicedQuantity;
  final double returnedQuantity;
  final double unitPrice;
  final double discountPercentage;
  final double gstPercentage;
  final double igstPercentage;
  final double itemSubtotal;
  final double itemGstValue;
  final double itemIgstValue;
  final double itemTotal;
  final String lotNo;
  final String batchNo;
  final DateTime? createdAt;

  PurchaseReturnItemModel({
    required this.id,
    required this.returnId,
    this.invoiceItemId,
    required this.invoiceId,
    required this.material,
    this.description = '',
    this.category = '',
    this.unit = 'kg',
    required this.invoicedQuantity,
    required this.returnedQuantity,
    this.unitPrice = 0.0,
    this.discountPercentage = 0.0,
    this.gstPercentage = 0.0,
    this.igstPercentage = 0.0,
    this.itemSubtotal = 0.0,
    this.itemGstValue = 0.0,
    this.itemIgstValue = 0.0,
    this.itemTotal = 0.0,
    this.lotNo = '',
    this.batchNo = '',
    this.createdAt,
  });

  factory PurchaseReturnItemModel.fromJson(Map<String, dynamic> json) {
    return PurchaseReturnItemModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      returnId: (json['return_id'] as num?)?.toInt() ?? 0,
      invoiceItemId: (json['invoice_item_id'] as num?)?.toInt(),
      invoiceId: (json['invoice_id'] as num?)?.toInt() ?? 0,
      material: json['material']?.toString() ?? '',
      description: json['description']?.toString() ?? '',
      category: json['category']?.toString() ?? '',
      unit: json['unit']?.toString() ?? 'kg',
      invoicedQuantity: (json['invoiced_quantity'] as num?)?.toDouble() ?? 0.0,
      returnedQuantity: (json['returned_quantity'] as num?)?.toDouble() ?? 0.0,
      unitPrice: (json['unit_price'] as num?)?.toDouble() ?? 0.0,
      discountPercentage: (json['discount_percentage'] as num?)?.toDouble() ?? 0.0,
      gstPercentage: (json['gst_percentage'] as num?)?.toDouble() ?? 0.0,
      igstPercentage: (json['igst_percentage'] as num?)?.toDouble() ?? 0.0,
      itemSubtotal: (json['item_subtotal'] as num?)?.toDouble() ?? 0.0,
      itemGstValue: (json['item_gst_value'] as num?)?.toDouble() ?? 0.0,
      itemIgstValue: (json['item_igst_value'] as num?)?.toDouble() ?? 0.0,
      itemTotal: (json['item_total'] as num?)?.toDouble() ?? 0.0,
      lotNo: json['lot_no']?.toString() ?? '',
      batchNo: json['batch_no']?.toString() ?? '',
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'invoice_item_id': invoiceItemId,
      'invoice_id': invoiceId,
      'material': material,
      'description': description,
      'category': category,
      'unit': unit,
      'invoiced_quantity': invoicedQuantity,
      'returned_quantity': returnedQuantity,
      'unit_price': unitPrice,
      'discount_percentage': discountPercentage,
      'gst_percentage': gstPercentage,
      'igst_percentage': igstPercentage,
      'item_subtotal': itemSubtotal,
      'item_gst_value': itemGstValue,
      'item_igst_value': itemIgstValue,
      'item_total': itemTotal,
      'lot_no': lotNo,
      'batch_no': batchNo,
    };
  }
}

class PurchaseReturnModel {
  final int id;
  final String returnNo;
  final DateTime returnDate;
  final int invoiceId;
  final String invoiceNo;
  final String vendor;
  final String brand;
  final String returnType; // 'FULL' or 'PARTIAL'
  final int totalItemsReturned;
  final double totalReturnedQty;
  final double totalExclTax;
  final double totalGst;
  final double totalIgst;
  final double roundOffValue;
  final double grandTotal; // Total Debit Note amount
  final String reason;
  final String remarks;
  final String status;
  final DateTime? createdAt;
  final List<PurchaseReturnItemModel> items;

  PurchaseReturnModel({
    required this.id,
    required this.returnNo,
    required this.returnDate,
    required this.invoiceId,
    required this.invoiceNo,
    required this.vendor,
    this.brand = '',
    this.returnType = 'PARTIAL',
    this.totalItemsReturned = 1,
    this.totalReturnedQty = 0.0,
    this.totalExclTax = 0.0,
    this.totalGst = 0.0,
    this.totalIgst = 0.0,
    this.roundOffValue = 0.0,
    this.grandTotal = 0.0,
    this.reason = 'Quality Defect / Rejected',
    this.remarks = '',
    this.status = 'COMPLETED',
    this.createdAt,
    this.items = const [],
  });

  bool get isFullReturn => returnType == 'FULL';

  factory PurchaseReturnModel.fromJson(Map<String, dynamic> json) {
    DateTime parseDate(dynamic val) {
      if (val == null) return DateTime.now();
      try {
        final str = val.toString().split(' ')[0];
        return DateTime.parse(str);
      } catch (_) {
        return DateTime.now();
      }
    }

    final rawItems = json['purchase_return_items'] as List<dynamic>?;
    final parsedItems = rawItems != null
        ? rawItems.map((e) => PurchaseReturnItemModel.fromJson(e as Map<String, dynamic>)).toList()
        : <PurchaseReturnItemModel>[];

    return PurchaseReturnModel(
      id: (json['id'] as num?)?.toInt() ?? 0,
      returnNo: json['return_no']?.toString() ?? '',
      returnDate: parseDate(json['return_date']),
      invoiceId: (json['invoice_id'] as num?)?.toInt() ?? 0,
      invoiceNo: json['invoice_no']?.toString() ?? '',
      vendor: json['vendor']?.toString() ?? '',
      brand: json['brand']?.toString() ?? '',
      returnType: json['return_type']?.toString() ?? 'PARTIAL',
      totalItemsReturned: (json['total_items_returned'] as num?)?.toInt() ?? parsedItems.length,
      totalReturnedQty: (json['total_returned_qty'] as num?)?.toDouble() ?? 0.0,
      totalExclTax: (json['total_excl_tax'] as num?)?.toDouble() ?? 0.0,
      totalGst: (json['total_gst'] as num?)?.toDouble() ?? 0.0,
      totalIgst: (json['total_igst'] as num?)?.toDouble() ?? 0.0,
      roundOffValue: (json['round_off_value'] as num?)?.toDouble() ?? 0.0,
      grandTotal: (json['grand_total'] as num?)?.toDouble() ?? 0.0,
      reason: json['reason']?.toString() ?? 'Quality Defect / Rejected',
      remarks: json['remarks']?.toString() ?? '',
      status: json['status']?.toString() ?? 'COMPLETED',
      createdAt: json['created_at'] != null ? DateTime.tryParse(json['created_at'].toString()) : null,
      items: parsedItems,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'return_no': returnNo,
      'return_date': returnDate.toIso8601String().split('T')[0],
      'invoice_id': invoiceId,
      'invoice_no': invoiceNo,
      'vendor': vendor,
      'brand': brand,
      'return_type': returnType,
      'total_items_returned': totalItemsReturned,
      'total_returned_qty': totalReturnedQty,
      'total_excl_tax': totalExclTax,
      'total_gst': totalGst,
      'total_igst': totalIgst,
      'round_off_value': roundOffValue,
      'grand_total': grandTotal,
      'reason': reason,
      'remarks': remarks,
      'status': status,
    };
  }
}
