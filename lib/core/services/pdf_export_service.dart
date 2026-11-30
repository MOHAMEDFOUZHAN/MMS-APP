import 'dart:typed_data';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import '../../data/models/batch_model.dart';
import '../../data/models/dispatch_model.dart';
import '../../data/models/invoice_model.dart';
import '../../data/models/material_model.dart';
import '../../data/models/report_models.dart';
import '../../data/models/transfer_model.dart';
import '../../data/models/tea_material_received_model.dart';
import '../../data/models/tea_production_yield_model.dart';
import '../../data/models/purchase_return_model.dart';
import '../../data/models/owner_reporting_models.dart';
import '../../data/models/owner_dashboard_model.dart';
import '../../data/models/chocolate_ocr_ledger_model.dart';
import '../../data/models/tea_consumption_model.dart';
import '../../data/repositories/tea_consumption_repository.dart';
import '../formatters/app_date_formatter.dart';
import '../formatters/quantity_formatter.dart';

class PdfExportService {
  static const PdfColor _brandPrimary = PdfColor.fromInt(0xFF1E3A8A); // Deep navy for high-contrast crisp print
  static const PdfColor _tableHeaderBg = PdfColor.fromInt(0xFF0F172A); // Slate dark header
  static const PdfColor _tableZebraBg = PdfColor.fromInt(0xFFF8FAFC); // Very light grey zebra row
  static const PdfColor _borderGrey = PdfColor.fromInt(0xFFCBD5E1); // Crisp hairline border
  static const PdfColor _borderDark = PdfColor.fromInt(0xFF94A3B8);

  static Future<void> _outputPdf(
    pw.Document pdf,
    String filename, {
    bool share = false,
    PdfPageFormat format = PdfPageFormat.a4,
  }) async {
    final Uint8List bytes = await pdf.save();
    if (share) {
      await Printing.sharePdf(bytes: bytes, filename: filename);
    } else {
      await Printing.layoutPdf(
        onLayout: (PdfPageFormat _) async => bytes,
        name: filename,
        format: format,
      );
    }
  }

  /// =========================================================================
  /// 1. PROFESSIONAL TAX INVOICE / PURCHASE VOUCHER PDF (A4 Portrait)
  /// =========================================================================
  static Future<void> printInvoice(InvoiceModel invoice, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildInvoiceHeader(invoice),
        build: (context) => [
          _buildInvoiceDetailsSection(invoice),
          pw.SizedBox(height: 12),
          _buildInvoiceItemsTable(invoice),
          pw.SizedBox(height: 12),
          _buildInvoiceTotalsSection(invoice),
          pw.SizedBox(height: 20),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Inward Purchase Voucher'),
      ),
    );

    final filename = 'Invoice_${invoice.invoiceNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  static pw.Widget _buildInvoiceHeader(InvoiceModel invoice) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _brandPrimary, width: 2)),
      ),
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('BENCHMARK MMS',
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
              pw.Text('Material Management & Inward System',
                  style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey800)),
              pw.Text('Factory Inventory & Inward Purchase Record',
                  style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('PURCHASE INVOICE',
                  style: pw.TextStyle(fontSize: 15, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
              pw.SizedBox(height: 2),
              pw.Container(
                padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: pw.BoxDecoration(
                  color: invoice.paymentStatus.toLowerCase() == 'paid' ? PdfColors.green100 : PdfColors.orange100,
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
                  border: pw.Border.all(
                    color: invoice.paymentStatus.toLowerCase() == 'paid' ? PdfColors.green700 : PdfColors.orange700,
                    width: 0.8,
                  ),
                ),
                child: pw.Text(
                  'STATUS: ${invoice.paymentStatus.toUpperCase()}',
                  style: pw.TextStyle(
                    fontSize: 8.5,
                    fontWeight: pw.FontWeight.bold,
                    color: invoice.paymentStatus.toLowerCase() == 'paid' ? PdfColors.green800 : PdfColors.orange800,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildInvoiceDetailsSection(InvoiceModel invoice) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _borderGrey, width: 0.8),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        color: _tableZebraBg,
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 5,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildInfoLine('Vendor / Supplier:', invoice.vendor, isBold: true),
                _buildInfoLine('Brand / Origin:', invoice.brand.isNotEmpty ? invoice.brand : 'Standard Factory'),
                if (invoice.remarks.isNotEmpty)
                  _buildInfoLine('Remarks:', invoice.remarks),
              ],
            ),
          ),
          pw.SizedBox(width: 14),
          pw.Expanded(
            flex: 5,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildInfoLine('Invoice No:', invoice.invoiceNo, isBold: true),
                _buildInfoLine('Invoice Date:', QuantityFormatter.formatDate(invoice.date)),
                _buildInfoLine('Purchase ID:', invoice.purchaseId.isNotEmpty ? invoice.purchaseId : '-'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildInfoLine(String label, String value, {bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.SizedBox(
            width: 95,
            child: pw.Text(label, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
          ),
          pw.Expanded(
            child: pw.Text(value,
                style: pw.TextStyle(
                  fontSize: 8.5,
                  fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  color: PdfColors.black,
                )),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildInvoiceItemsTable(InvoiceModel invoice) {
    final headers = [
      '#',
      'Material / Grade',
      'Lot / Batch',
      'HSN',
      'Qty',
      'Unit',
      'Rate',
      'Disc',
      'Taxable',
      'GST',
      'Total (INR)'
    ];

    final data = invoice.items.asMap().entries.map((entry) {
      final idx = entry.key + 1;
      final it = entry.value;
      final gst = it.gstPercentage > 0 ? it.gstPercentage : it.igstPercentage;
      final lot = it.lotNo.isNotEmpty ? it.lotNo : it.batchNo;
      final desc = it.material;
      final teaTag = it.teaType.isNotEmpty ? ' [${it.teaType}]' : '';

      return [
        idx.toString(),
        '$desc$teaTag',
        lot.isNotEmpty ? lot : '-',
        it.hsnSac.isNotEmpty ? it.hsnSac : '-',
        QuantityFormatter.formatClean(it.quantity),
        it.unit.toUpperCase(),
        it.unitPrice.toStringAsFixed(2),
        it.discountPercentage > 0 ? '${it.discountPercentage}%' : '0%',
        it.itemSubtotal.toStringAsFixed(2),
        '$gst%',
        it.itemTotal.toStringAsFixed(2),
      ];
    }).toList();

    return pw.TableHelper.fromTextArray(
      headers: headers,
      data: data,
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
      headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
      rowDecoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
      ),
      oddRowDecoration: const pw.BoxDecoration(
        color: _tableZebraBg,
        border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
      ),
      cellStyle: const pw.TextStyle(fontSize: 8.5),
      cellAlignment: pw.Alignment.centerLeft,
      cellAlignments: {
        0: pw.Alignment.center,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.center,
        3: pw.Alignment.center,
        4: pw.Alignment.centerRight,
        5: pw.Alignment.center,
        6: pw.Alignment.centerRight,
        7: pw.Alignment.center,
        8: pw.Alignment.centerRight,
        9: pw.Alignment.center,
        10: pw.Alignment.centerRight,
      },
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
    );
  }

  static pw.Widget _buildInvoiceTotalsSection(InvoiceModel invoice) {
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 6,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _borderGrey, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('Terms & Notes:', style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.SizedBox(height: 3),
                pw.Text('1. Goods received in inspected condition as per Benchmark MMS inward register.',
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                pw.Text('2. Tax calculation conforms to Indian GST framework (CGST / SGST / IGST).',
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
                pw.Text('3. Computer-generated official voucher. Validated by system audit ledger.',
                    style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
              ],
            ),
          ),
        ),
        pw.SizedBox(width: 14),
        pw.Expanded(
          flex: 4,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _borderGrey, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              color: _tableZebraBg,
            ),
            child: pw.Column(
              children: [
                _buildTotalRow('Subtotal (Excl Tax):', 'INR ${invoice.totalExclTax.toStringAsFixed(2)}'),
                if (invoice.totalGst > 0)
                  _buildTotalRow('Total GST (CGST+SGST):', 'INR ${invoice.totalGst.toStringAsFixed(2)}'),
                if (invoice.totalIgst > 0)
                  _buildTotalRow('Total IGST:', 'INR ${invoice.totalIgst.toStringAsFixed(2)}'),
                if (invoice.roundOffValue != 0)
                  _buildTotalRow('Round Off:', 'INR ${invoice.roundOffValue.toStringAsFixed(2)}'),
                pw.Divider(thickness: 1, color: _brandPrimary),
                _buildTotalRow('Grand Total:', 'INR ${invoice.finalTotal.toStringAsFixed(2)}', isBold: true),
              ],
            ),
          ),
        ),
      ],
    );
  }

  static pw.Widget _buildTotalRow(String label, String value, {bool isBold = false}) {
    return pw.Padding(
      padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label,
              style: pw.TextStyle(
                  fontSize: isBold ? 9.5 : 8.5,
                  fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  color: isBold ? _brandPrimary : PdfColors.grey800)),
          pw.Text(value,
              style: pw.TextStyle(
                  fontSize: isBold ? 10.5 : 8.5,
                  fontWeight: isBold ? pw.FontWeight.bold : pw.FontWeight.normal,
                  color: isBold ? _brandPrimary : PdfColors.black)),
        ],
      ),
    );
  }

  static pw.Widget _buildSignatorySection() {
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.start,
          children: [
            pw.Container(width: 150, height: 1, color: _borderDark),
            pw.SizedBox(height: 4),
            pw.Text('Store Keeper / Inward Inspector',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
          ],
        ),
        pw.Column(
          crossAxisAlignment: pw.CrossAxisAlignment.end,
          children: [
            pw.Container(width: 150, height: 1, color: _borderDark),
            pw.SizedBox(height: 4),
            pw.Text('Authorized Signatory (Benchmark MMS)',
                style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
          ],
        ),
      ],
    );
  }

  /// =========================================================================
  /// 2. MATERIAL DIRECTORY / WALL CHART (A4 Portrait)
  /// =========================================================================
  static Future<void> printMaterialDirectory(List<MaterialDirectoryRow> rows, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader('Material Directory / Wall Chart', subtitle: 'Standard Warehouse Directory'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Category', 'Closing Stock', 'Unit', 'Shelf / Bin'],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              r.category,
              QuantityFormatter.formatClean(r.currentStock),
              r.unit.toUpperCase(),
              r.shelfLocation.isNotEmpty ? r.shelfLocation : '-',
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.center,
              5: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Directory Total',
            extraInfo: 'Scope: All Registered Warehouse Materials',
          ),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Material Directory'),
      ),
    );

    await _outputPdf(pdf, 'Material_Directory_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 3. DAILY STOCK REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printDailyLedger(List<DailyLedgerRow> rows, DateTime date, {bool share = false}) async {
    final pdf = pw.Document();

    final dateStr = QuantityFormatter.formatDate(date);

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Daily Stock Report', subtitle: 'Transaction Date: $dateStr'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Opening', 'Inward', 'Outward', 'Return', 'Closing', 'Unit'],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              QuantityFormatter.formatClean(r.openingStock),
              QuantityFormatter.formatClean(r.purchased),
              QuantityFormatter.formatClean(r.transferOut),
              QuantityFormatter.formatClean(r.returnIn),
              QuantityFormatter.formatClean(r.closingStock),
              r.unit.toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerRight,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Daily Summary ($dateStr)',
            extraInfo: 'Includes Inward Purchases, Department Transfers, and Verified Returns',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Daily Stock Report'),
      ),
    );

    await _outputPdf(pdf, 'Daily_Stock_Report_${dateStr.replaceAll('/', '-')}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 4. MATERIAL UTILIZATION REPORT (MUR) (A4 Portrait)
  /// =========================================================================
  static Future<void> printMurReport(List<MurReportRow> rows, DateTime start, DateTime end, {bool share = false}) async {
    final pdf = pw.Document();

    final rangeStr = '${QuantityFormatter.formatDate(start)} to ${QuantityFormatter.formatDate(end)}';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Material Utilization Report (MUR)', subtitle: 'Period: $rangeStr'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Category', 'Opening', 'Inward', 'Used', 'Closing', 'Unit', 'Util %'],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              r.category,
              QuantityFormatter.formatClean(r.opening),
              QuantityFormatter.formatClean(r.purchased),
              QuantityFormatter.formatClean(r.used),
              QuantityFormatter.formatClean(r.closing),
              r.unit.toUpperCase(),
              '${r.utilizationPercent.toStringAsFixed(1)}%',
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.center,
              8: pw.Alignment.centerRight,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Utilization Summary',
            extraInfo: 'Evaluation Period: $rangeStr',
          ),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | MUR Report'),
      ),
    );

    await _outputPdf(pdf, 'MUR_Report_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 5. DEPARTMENT CONSUMPTION REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printDepartmentConsumption(List<DepartmentConsumptionRow> rows, DateTime start, DateTime end, String dept, {bool share = false}) async {
    final pdf = pw.Document();

    final rangeStr = '${QuantityFormatter.formatDate(start)} to ${QuantityFormatter.formatDate(end)}';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader('Department Consumption Report', subtitle: 'Department: $dept | Period: $rangeStr'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Dept', 'Code', 'Material Description', 'Outward', 'Returned', 'Net Consumed', 'Unit'],
            data: rows.map((r) => [
              r.department,
              r.materialCode,
              r.description,
              QuantityFormatter.formatClean(r.totalOutward),
              QuantityFormatter.formatClean(r.totalReturn),
              QuantityFormatter.formatClean(r.netConsumed),
              r.unit.toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: '$dept Department Consumption',
            extraInfo: 'Period: $rangeStr',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Department Consumption'),
      ),
    );

    await _outputPdf(pdf, 'Department_Consumption_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 6. LIVE MATERIAL STOCK REPORT (A4 Portrait - Full Page Fill)
  /// =========================================================================
  static Future<void> printLiveMaterialReport(
    List<MaterialModel> materials, {
    String? category,
    String? searchQuery,
    String? grade,
    String? status,
    DateTime? fromDate,
    DateTime? toDate,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    final categoryLabel = (category != null && category.isNotEmpty && category != 'All')
        ? 'Category: $category'
        : 'All Categories';

    final List<String> filterTags = [];
    filterTags.add(categoryLabel);

    if (searchQuery != null && searchQuery.trim().isNotEmpty) {
      filterTags.add('Search: "${searchQuery.trim()}"');
    }
    if (grade != null && grade.isNotEmpty && grade != 'All') {
      filterTags.add('Grade: $grade');
    }
    if (status != null && status.isNotEmpty && status != 'all') {
      filterTags.add('Status: ${status.replaceAll('_', ' ').toUpperCase()}');
    }
    if (fromDate != null && toDate != null) {
      filterTags.add('Period: ${QuantityFormatter.formatDate(fromDate)} to ${QuantityFormatter.formatDate(toDate)}');
    }

    final subtitle = filterTags.join('  |  ');

    final bool isSpecificCategory = category != null && category.isNotEmpty && category.toUpperCase() != 'ALL';

    final headers = [
      'Code',
      'Material Description',
      if (!isSpecificCategory) 'Category',
      'Unit',
      'Opening',
      'Inward',
      'Transfer',
      'Return',
      'Closing Stock',
      'Reorder',
    ];

    double totalClosingSum = 0.0;
    for (final m in materials) {
      totalClosingSum += m.closingStock;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Live Material Stock Report', subtitle: subtitle),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: materials.map((m) {
              return [
                m.materialCode,
                m.description.isNotEmpty ? m.description : '-',
                if (!isSpecificCategory) m.category,
                m.unit.toUpperCase(),
                QuantityFormatter.formatClean(m.openingStock),
                QuantityFormatter.formatClean(m.purchased),
                QuantityFormatter.formatClean(m.transferOut),
                QuantityFormatter.formatClean(m.returnIn),
                QuantityFormatter.formatClean(m.closingStock),
                m.reorderLevel > 0 ? QuantityFormatter.formatClean(m.reorderLevel) : '-',
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.8),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              if (!isSpecificCategory) 2: pw.Alignment.centerLeft,
              isSpecificCategory ? 2 : 3: pw.Alignment.center,
              isSpecificCategory ? 3 : 4: pw.Alignment.centerRight,
              isSpecificCategory ? 4 : 5: pw.Alignment.centerRight,
              isSpecificCategory ? 5 : 6: pw.Alignment.centerRight,
              isSpecificCategory ? 6 : 7: pw.Alignment.centerRight,
              isSpecificCategory ? 7 : 8: pw.Alignment.centerRight,
              isSpecificCategory ? 8 : 9: pw.Alignment.centerRight,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 6.0),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: materials.length,
            title: 'Stock Position Summary ($categoryLabel)',
            extraInfo: 'Total Closing Stock Sum: ${QuantityFormatter.formatClean(totalClosingSum)} across ${materials.length} item(s)',
          ),
          pw.SizedBox(height: 18),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Live Material Stock Report'),
      ),
    );

    final cleanCat = (category != null && category.isNotEmpty && category != 'All')
        ? category.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')
        : 'All_Categories';
    final filename = 'Live_Material_Stock_${cleanCat}_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 7. REORDER LEVEL ALERT REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printReorderReport(List<MaterialModel> rows, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader('Reorder Level Alert Report', subtitle: 'Action Required: Materials Below Minimum Stock Level'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Category', 'Stock', 'Reorder Lvl', 'Deficit', 'Unit'],
            data: rows.map((r) {
              final deficit = (r.reorderLevel - r.quantity).clamp(0.0, double.infinity);
              return [
                r.materialCode,
                r.description,
                r.category,
                QuantityFormatter.formatClean(r.quantity),
                QuantityFormatter.formatClean(r.reorderLevel),
                QuantityFormatter.formatClean(deficit),
                r.unit.toUpperCase(),
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFD97706)),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Reorder Level Deficit Alert',
            extraInfo: 'Urgent procurement required for ${rows.length} material(s) at or below safety stock threshold.',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Reorder Alert Report'),
      ),
    );

    await _outputPdf(pdf, 'Reorder_Report_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 8. STORAGE REGISTER REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printStorageReport(
    List<BatchModel> rows, {
    bool isAllHistory = false,
    String? subtitle,
    String? dateFilter,
    bool share = false,
  }) async {
    final List<BatchModel> toPrint = isAllHistory
        ? rows
        : rows.where((b) => b.availableQuantity > 0.0001).toList();

    final pdf = pw.Document();

    final title = isAllHistory ? 'Storage History Register' : 'Active Storage Register';

    final headerSubtitle = (dateFilter != null && dateFilter.isNotEmpty)
        ? (subtitle != null ? '$subtitle | Date Filter: $dateFilter' : 'Date Filter: $dateFilter')
        : subtitle;

    final headers = ['Date', 'Batch No', 'Material Description', 'Department', 'Stock In', 'Available', 'Unit'];

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader(title, subtitle: headerSubtitle),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: headers,
            data: toPrint.map((b) {
              final d = AppDateFormatter.format(b.effectiveDate);
              final desc = b.description.isNotEmpty ? b.description : b.materialCode;
              final dept = b.department.isNotEmpty ? b.department : 'Finished Goods';
              final inQty = QuantityFormatter.formatClean(b.receivedQuantity);
              final avail = QuantityFormatter.formatClean(b.availableQuantity);

              return [
                d,
                b.batchNo,
                desc,
                dept,
                inQty,
                avail,
                b.uom.toUpperCase(),
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerLeft,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: toPrint.length,
            title: title,
            extraInfo: 'Active batch lots held in finished goods & department storage.',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | $title'),
      ),
    );

    final prefix = isAllHistory ? 'Storage_History' : 'Storage_Register';
    await _outputPdf(pdf, '${prefix}_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  static Future<void> printStorageBatches(
    List<BatchModel> rows, {
    bool isAllHistory = false,
    String? subtitle,
    String? dateFilter,
    bool share = false,
  }) =>
      printStorageReport(rows, isAllHistory: isAllHistory, subtitle: subtitle, dateFilter: dateFilter, share: share);

  /// =========================================================================
  /// 9. OUT OF STOCK REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printOutOfStockReport(List<MaterialModel> rows, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader('Out of Stock Materials Report', subtitle: 'Critical: Zero Balance Warehouse Inventory'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Category', 'Current Stock', 'Unit', 'Reorder Level', 'Lot No'],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              r.category,
              '0.000',
              r.unit.toUpperCase(),
              QuantityFormatter.formatClean(r.reorderLevel),
              r.lotNo.isNotEmpty ? r.lotNo : '-',
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFDC2626)),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.center,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Critical Out-of-Stock Alert',
            extraInfo: 'Immediate indent / purchase order required for ${rows.length} exhausted item(s).',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Out of Stock Report'),
      ),
    );

    await _outputPdf(pdf, 'Out_Of_Stock_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 10. EXPIRING ITEMS REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printExpiringReport(List<MaterialModel> rows, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader('Shelf-Life Expiry Alert Report', subtitle: 'Materials Expiring Within 30 Days or Already Expired'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Lot No', 'Stock', 'Unit', 'Expiry Date', 'Status'],
            data: rows.map((r) {
              final daysLeft = r.expiryDate?.difference(DateTime.now()).inDays;
              final status = daysLeft == null
                  ? '-'
                  : daysLeft < 0
                      ? 'EXPIRED (${-daysLeft}d ago)'
                      : '$daysLeft days left';
              return [
                r.materialCode,
                r.description,
                r.lotNo.isNotEmpty ? r.lotNo : '-',
                QuantityFormatter.formatClean(r.quantity),
                r.unit.toUpperCase(),
                r.expiryDate != null ? QuantityFormatter.formatDate(r.expiryDate!) : '-',
                status,
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9.5),
            headerDecoration: const pw.BoxDecoration(color: PdfColor.fromInt(0xFFEA580C)),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 9),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.center,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.center,
              5: pw.Alignment.center,
              6: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Shelf-Life Expiry Register',
            extraInfo: 'Strict FIFO priority consumption required for ${rows.length} identified lots.',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Expiry Report'),
      ),
    );

    await _outputPdf(pdf, 'Expiring_Report_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 11. INVOICES REGISTER REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printInvoicesReport(List<InvoiceModel> rows, {bool share = false}) async {
    final pdf = pw.Document();

    double totalInwardSum = 0.0;
    double totalGstSum = 0.0;
    for (final inv in rows) {
      totalInwardSum += inv.finalTotal;
      totalGstSum += inv.totalGst + inv.totalIgst;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Purchase Invoices Register', subtitle: 'Inward Tax Invoices & Vendor Billings'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Invoice No', 'Vendor', 'Items', 'Subtotal', 'GST', 'Total (INR)', 'Status'],
            data: rows.map((inv) => [
              QuantityFormatter.formatDate(inv.date),
              inv.invoiceNo,
              inv.vendor,
              inv.items.isNotEmpty ? '${inv.items.length}' : '${inv.noOfItems}',
              inv.totalExclTax.toStringAsFixed(2),
              (inv.totalGst + inv.totalIgst).toStringAsFixed(2),
              inv.finalTotal.toStringAsFixed(2),
              inv.paymentStatus.toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.center,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 6.0),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Invoices Register Summary',
            extraInfo: 'Total Inward Purchases: INR ${totalInwardSum.toStringAsFixed(2)} | Total GST: INR ${totalGstSum.toStringAsFixed(2)}',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Invoices Register'),
      ),
    );

    await _outputPdf(pdf, 'Invoices_Report_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 12. TRANSFERS REGISTER REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printTransfersReport(List<TransferModel> rows, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Internal Transfers & Returns Register', subtitle: 'Central Warehouse to Department Stock Movement'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Code', 'Material Description', 'Lot No', 'Outward', 'Returned', 'Balance', 'Dept'],
            data: rows.map((t) => [
              QuantityFormatter.formatDate(t.date),
              t.code,
              t.description,
              t.lotNo.isNotEmpty ? t.lotNo : '-',
              QuantityFormatter.formatClean(t.outward),
              QuantityFormatter.formatClean(t.returnUnits),
              QuantityFormatter.formatClean(t.availability),
              t.department.toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.center,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6.0),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Internal Transfers Movement',
            extraInfo: 'Includes Admin outward issues, inter-department transfers, and returns.',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Transfers Register'),
      ),
    );

    await _outputPdf(pdf, 'Transfers_Report_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 13. DISPATCHES REGISTER REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printDispatchesReport(
    List<DispatchModel> rows, {
    String? subtitle,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Finished Goods Dispatch Register', subtitle: subtitle ?? 'Gate Pass & Outward Delivery Log'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: [
              'Date',
              'Time',
              'Batch / Alloc',
              'Product Description',
              'Qty Out',
              'Unit',
              'Destination',
              'Dept',
            ],
            data: rows.map((d) {
              final batches = d.allocations.map((a) => '${a.batchNo} (${QuantityFormatter.formatClean(a.quantity)})').join(', ');
              return [
                AppDateFormatter.format(d.date),
                AppDateFormatter.formatTime(d.effectiveDateTime),
                batches.isNotEmpty ? batches : '-',
                d.displayName,
                QuantityFormatter.formatClean(d.quantity),
                d.units.toUpperCase(),
                d.location.isNotEmpty ? d.location : 'Standard Delivery',
                d.department.isNotEmpty ? d.department : 'Dispatch',
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 9),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.center,
              3: pw.Alignment.centerLeft,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.center,
              6: pw.Alignment.centerLeft,
              7: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6.0),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Finished Goods Dispatch Register',
            extraInfo: 'Verified gate pass and outward delivery records.',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Dispatch Register'),
      ),
    );

    await _outputPdf(pdf, 'Dispatch_Register_${DateTime.now().millisecondsSinceEpoch}.pdf', share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 14. TEA MATERIAL RECEIVED LIVE STOCK LEDGER (A4 Portrait)
  /// =========================================================================
  static Future<void> printTeaMaterialReceivedLedger(List<TeaMaterialReceivedModel> items, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('TEA DEPARTMENT LIVE STOCK LEDGER', subtitle: 'Material Received, Consumption & Confirmed Returns'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Tea Material', 'Vendor', 'Unit', 'Received', 'Consumed', 'Returned', 'Available', 'Status'],
            data: items.map((it) => [
              it.materialCode,
              it.description,
              it.vendorName.isNotEmpty ? it.vendorName : 'N/A',
              it.unit.toUpperCase(),
              QuantityFormatter.formatClean(it.totalReceived),
              QuantityFormatter.formatClean(it.totalConsumed),
              QuantityFormatter.formatClean(it.totalReturned),
              QuantityFormatter.formatClean(it.currentBalance),
              it.stockStatus.replaceAll('_', ' ').toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.8),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.center,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 6.0),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: items.length,
            title: 'Tea Department Live Balance',
            extraInfo: 'Material Received from Admin minus Confirmed Consumptions and Returns.',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Tea Department Stock Ledger'),
      ),
    );

    final filename = 'Tea_Material_Received_Ledger_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// TEA FOR DRIVERS REPORT (FREE CTC TEA GIVEN TO TRANSPORT DRIVERS)
  /// =========================================================================
  static Future<void> printTeaForDriversReport(
    List<TeaConsumptionModel> items, {
    DateTime? fromDate,
    DateTime? toDate,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    final totalGivenKg = items.fold<double>(0.0, (sum, it) => sum + it.consumedQty);
    final rangeText = (fromDate != null && toDate != null)
        ? 'Period: ${AppDateFormatter.format(fromDate)} to ${AppDateFormatter.format(toDate)}'
        : 'All-Time Record';

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader(
          'TEA FOR DRIVERS REPORT',
          subtitle: 'Free CTC Tea Allowance Given to Transport Drivers | $rangeText',
        ),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            margin: const pw.EdgeInsets.only(bottom: 12),
            decoration: pw.BoxDecoration(
              color: PdfColors.amber50,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
              border: pw.Border.all(color: PdfColors.amber300, width: 1),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Total Tea Given', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    pw.Text('${QuantityFormatter.formatClean(totalGivenKg)} KG',
                        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.amber900)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Total Driver Trips', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    pw.Text('${items.length}',
                        style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.blueGrey900)),
                  ],
                ),
                pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text('Average per Trip', style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey700)),
                    pw.Text(
                      items.isNotEmpty ? '${QuantityFormatter.formatClean(totalGivenKg / items.length)} KG' : '0 KG',
                      style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.green900),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.TableHelper.fromTextArray(
            headers: ['#', 'Date', 'Material', 'Quantity', 'Driver Name', 'Notes & Reason'],
            data: items.asMap().entries.map((entry) {
              final idx = entry.key + 1;
              final it = entry.value;
              final driver = it.driverName.trim().isNotEmpty ? it.driverName : 'Driver';
              final notes = it.notes.replaceAll(RegExp(r'^\[DRIVER POWDER\]\s*'), '').trim();
              return [
                '$idx',
                AppDateFormatter.format(it.date),
                '${it.description} (${it.materialCode})',
                '${QuantityFormatter.formatClean(it.consumedQty)} ${it.unit.toUpperCase()}',
                driver,
                notes.isNotEmpty ? notes : 'Free Driver Powder Allowance',
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.8),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.center,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerLeft,
              5: pw.Alignment.centerLeft,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 6.0),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Tea For Drivers Report'),
      ),
    );

    final filename = 'Tea_For_Drivers_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 15. TEA PRODUCTION & YIELD RECONCILIATION REPORT (A4 Landscape)
  /// =========================================================================
  static Future<void> printTeaProductionYieldReport(
    List<TeaProductionYieldModel> rows, {
    DateTime? fromDate,
    DateTime? toDate,
    String? lotFilter,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    String subtitle = 'Authoritative Day-of-Year Lot FIFO Consumption vs Storage Finished Batches';
    if (lotFilter != null && lotFilter.trim().isNotEmpty) {
      subtitle += ' | Lot: $lotFilter';
    }
    if (fromDate != null && toDate != null) {
      subtitle += ' | Period: ${AppDateFormatter.format(fromDate)} to ${AppDateFormatter.format(toDate)}';
    }

    double totalInput = 0;
    double totalPackets = 0;
    double totalOutput = 0;
    for (final r in rows) {
      totalInput += r.totalInputKg;
      totalPackets += r.totalOutputPackets;
      totalOutput += r.totalOutputKg;
    }
    final totalLoss = totalInput - totalOutput;
    final avgYield = totalInput > 0 ? (totalOutput / totalInput) * 100 : 0.0;

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        header: (context) => _buildReportHeader('TEA PRODUCTION & YIELD RECONCILIATION REPORT', subtitle: subtitle),
        build: (context) => [
          // KPI Summary Row at top
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            margin: const pw.EdgeInsets.only(bottom: 12),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              border: pw.Border.all(color: _borderGrey, width: 0.8),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceAround,
              children: [
                _buildKpiPdfCell('TOTAL LOTS', '${rows.length} Lots'),
                _buildKpiPdfCell('RAW CONSUMED', '${QuantityFormatter.formatClean(totalInput)} KG'),
                _buildKpiPdfCell('PACKETS PRODUCED', '${QuantityFormatter.formatClean(totalPackets)} PKT'),
                _buildKpiPdfCell('FINISHED OUTPUT', '${QuantityFormatter.formatClean(totalOutput)} KG'),
                _buildKpiPdfCell('NET PROCESS LOSS', '${QuantityFormatter.formatClean(totalLoss)} KG'),
                _buildKpiPdfCell('OVERALL YIELD', '${avgYield.toStringAsFixed(1)}%'),
              ],
            ),
          ),

          // Authoritative Data Table
          pw.TableHelper.fromTextArray(
            headers: [
              'Lot No',
              'Date / Shift',
              'Raw Material Consumed (Input)',
              'Input (KG)',
              'Finished Packets (Storage Output)',
              'Packets',
              'Output (KG)',
              'Loss (KG)',
              'Yield %',
              'Status',
            ],
            data: rows.map((r) {
              final rawDesc = r.consumedItems.isEmpty
                  ? 'No raw consumption'
                  : r.consumedItems.map((c) => '${c.materialCode}: ${QuantityFormatter.formatClean(c.consumedQty)} ${c.unit}').join(', ');
              final batchDesc = r.storageBatches.isEmpty
                  ? 'Pending Storage Batch'
                  : r.storageBatches.map((b) => '${b.description} (${QuantityFormatter.formatClean(b.receivedQuantity)} ${b.uom})').join(', ');

              return [
                'Lot ${r.lotNo}',
                '${r.productionDate != null ? AppDateFormatter.format(r.productionDate!) : "-"}\n${r.shifts.join(", ")}',
                rawDesc,
                QuantityFormatter.formatClean(r.totalInputKg),
                batchDesc,
                QuantityFormatter.formatClean(r.totalOutputPackets),
                QuantityFormatter.formatClean(r.totalOutputKg),
                QuantityFormatter.formatClean(r.varianceKg),
                '${r.yieldPercentage.toStringAsFixed(1)}%',
                r.displayStatus,
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerLeft,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.center,
              9: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5.5),
          ),
          pw.SizedBox(height: 12),

          // Total Summary Row
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: PdfColors.grey200,
              border: pw.Border.all(color: _borderDark, width: 1.0),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('GRAND TOTALS (${rows.length} LOTS EVALUATED):',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
                pw.Text(
                    'Input: ${QuantityFormatter.formatClean(totalInput)} KG  |  Output: ${QuantityFormatter.formatClean(totalOutput)} KG  |  Loss: ${QuantityFormatter.formatClean(totalLoss)} KG  |  Overall Yield: ${avgYield.toStringAsFixed(2)}%',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
              ],
            ),
          ),
          pw.SizedBox(height: 18),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Tea Production & Yield Reconciliation'),
      ),
    );

    final filename = 'Tea_Production_Yield_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4.landscape);
  }

  static pw.Widget _buildKpiPdfCell(String label, String value) {
    return pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.center,
      children: [
        pw.Text(label, style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700)),
        pw.SizedBox(height: 2),
        pw.Text(value, style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
      ],
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // COMMON REUSABLE REPORT COMPONENTS (Header, Summary, Signatures, Footer)
  // ─────────────────────────────────────────────────────────────────────────

  static pw.Widget _buildReportHeader(String title, {String? subtitle}) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: _brandPrimary, width: 2.0)),
      ),
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.end,
        children: [
          pw.Expanded(
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('BENCHMARK MMS',
                    style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.SizedBox(height: 2),
                pw.Text(title,
                    style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
                if (subtitle != null && subtitle.isNotEmpty) ...[
                  pw.SizedBox(height: 2),
                  pw.Text(subtitle, style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
                ],
              ],
            ),
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('Report Date: ${AppDateFormatter.format(DateTime.now())}',
                  style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
              pw.Text('Time: ${AppDateFormatter.formatTime(DateTime.now())}',
                  style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildSummaryCard({
    required int totalCount,
    required String title,
    String? extraInfo,
  }) {
    return pw.Container(
      padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
      decoration: pw.BoxDecoration(
        color: _tableZebraBg,
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        border: pw.Border.all(color: _borderGrey, width: 0.8),
      ),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('$title (Total Items: $totalCount)',
                  style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
              if (extraInfo != null && extraInfo.isNotEmpty) ...[
                pw.SizedBox(height: 2),
                pw.Text(extraInfo, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey700)),
              ],
            ],
          ),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: pw.BoxDecoration(
              color: PdfColors.white,
              border: pw.Border.all(color: _borderGrey, width: 0.5),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
            ),
            child: pw.Text('COUNT: $totalCount',
                style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
          ),
        ],
      ),
    );
  }

  /// =========================================================================
  /// 16. PURCHASE RETURN / DEBIT NOTE MEMO (A4 Portrait)
  /// =========================================================================
  static Future<void> printPurchaseReturn(PurchaseReturnModel pr, {bool share = false}) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildPurchaseReturnHeader(pr),
        build: (context) => [
          _buildPurchaseReturnDetailsSection(pr),
          pw.SizedBox(height: 12),
          _buildPurchaseReturnItemsTable(pr),
          pw.SizedBox(height: 12),
          _buildPurchaseReturnTotalsSection(pr),
          pw.SizedBox(height: 20),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Purchase Return Debit Note'),
      ),
    );

    final filename = 'DebitNote_${pr.returnNo.replaceAll(RegExp(r'[^a-zA-Z0-9_-]'), '_')}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  static pw.Widget _buildPurchaseReturnHeader(PurchaseReturnModel pr) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(bottom: 12),
      decoration: const pw.BoxDecoration(
        border: pw.Border(bottom: pw.BorderSide(color: PdfColors.red900, width: 2)),
      ),
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text('BENCHMARK MMS',
                  style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
              pw.Text('Material Management & Inward System',
                  style: const pw.TextStyle(fontSize: 9.5, color: PdfColors.grey800)),
              pw.Text('Purchase Return Voucher / Vendor Debit Note',
                  style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey700)),
            ],
          ),
          pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.end,
            children: [
              pw.Text('PURCHASE RETURN / DEBIT NOTE',
                  style: pw.TextStyle(fontSize: 14, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
              pw.SizedBox(height: 3),
              pw.Text('Return Memo #: ${pr.returnNo}',
                  style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold)),
              pw.Text('Date: ${AppDateFormatter.format(pr.returnDate)}',
                  style: const pw.TextStyle(fontSize: 9, color: PdfColors.grey800)),
              pw.Container(
                margin: const pw.EdgeInsets.only(top: 4),
                padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: pw.BoxDecoration(
                  color: PdfColors.red100,
                  borderRadius: const pw.BorderRadius.all(pw.Radius.circular(3)),
                  border: pw.Border.all(color: PdfColors.red700, width: 0.8),
                ),
                child: pw.Text(
                  pr.returnType == 'FULL' ? 'TYPE: FULL INVOICE RETURN' : 'TYPE: PARTIAL RETURN',
                  style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: PdfColors.red900),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildPurchaseReturnDetailsSection(PurchaseReturnModel pr) {
    return pw.Container(
      padding: const pw.EdgeInsets.all(10),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: _borderGrey, width: 0.8),
        borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
        color: _tableZebraBg,
      ),
      child: pw.Row(
        crossAxisAlignment: pw.CrossAxisAlignment.start,
        children: [
          pw.Expanded(
            flex: 5,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildInfoLine('Vendor / Supplier:', pr.vendor, isBold: true),
                _buildInfoLine('Brand / Origin:', pr.brand.isNotEmpty ? pr.brand : 'Standard Factory'),
                _buildInfoLine('Reason for Return:', pr.reason, isBold: true),
                if (pr.remarks.isNotEmpty)
                  _buildInfoLine('Remarks / Notes:', pr.remarks),
              ],
            ),
          ),
          pw.SizedBox(width: 14),
          pw.Expanded(
            flex: 5,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                _buildInfoLine('Original Inward Invoice #:', pr.invoiceNo, isBold: true),
                _buildInfoLine('Return Date:', AppDateFormatter.format(pr.returnDate)),
                _buildInfoLine('Materials Returned Count:', '${pr.items.length} items (${QuantityFormatter.formatClean(pr.totalReturnedQty)} units)'),
                _buildInfoLine('Stock Adjustment:', 'Reversed and decremented from live inventory'),
              ],
            ),
          ),
        ],
      ),
    );
  }

  static pw.Widget _buildPurchaseReturnItemsTable(PurchaseReturnModel pr) {
    return pw.TableHelper.fromTextArray(
      headers: [
        '#',
        'Material Code & Description',
        'Invoiced Qty',
        'Return Qty',
        'Rate',
        'Disc %',
        'Taxable',
        'Tax (GST)',
        'Debit Total (INR)',
      ],
      data: pr.items.asMap().entries.map((entry) {
        final idx = entry.key + 1;
        final item = entry.value;
        final taxVal = item.itemGstValue + item.itemIgstValue;
        return [
          idx.toString(),
          item.description.isNotEmpty ? '${item.material}\n${item.description}' : item.material,
          '${QuantityFormatter.formatClean(item.invoicedQuantity)} ${item.unit}',
          '${QuantityFormatter.formatClean(item.returnedQuantity)} ${item.unit}',
          QuantityFormatter.formatClean(item.unitPrice),
          item.discountPercentage > 0 ? '${QuantityFormatter.formatClean(item.discountPercentage)}%' : '0%',
          QuantityFormatter.formatClean(item.itemSubtotal),
          QuantityFormatter.formatClean(taxVal),
          QuantityFormatter.formatClean(item.itemTotal),
        ];
      }).toList(),
      headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8),
      headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
      rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
      oddRowDecoration: const pw.BoxDecoration(
        color: _tableZebraBg,
        border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
      ),
      cellStyle: const pw.TextStyle(fontSize: 7.5),
      cellAlignment: pw.Alignment.centerLeft,
      cellAlignments: {
        0: pw.Alignment.center,
        1: pw.Alignment.centerLeft,
        2: pw.Alignment.centerRight,
        3: pw.Alignment.centerRight,
        4: pw.Alignment.centerRight,
        5: pw.Alignment.center,
        6: pw.Alignment.centerRight,
        7: pw.Alignment.centerRight,
        8: pw.Alignment.centerRight,
      },
      cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
    );
  }

  static pw.Widget _buildPurchaseReturnTotalsSection(PurchaseReturnModel pr) {
    final totalTax = pr.totalGst + pr.totalIgst;
    return pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.start,
      children: [
        pw.Expanded(
          flex: 5,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _borderGrey, width: 0.8),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('TERMS & INVENTORY NOTICE:',
                    style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.SizedBox(height: 3),
                pw.Text(
                  '1. This Debit Note acknowledges the return of goods to the vendor.\n'
                  '2. The returned amount is deducted from the original invoice total.\n'
                  '3. Material inventory stocks have been updated accordingly.',
                  style: const pw.TextStyle(fontSize: 7.5, color: PdfColors.grey700),
                ),
              ],
            ),
          ),
        ),
        pw.SizedBox(width: 14),
        pw.Expanded(
          flex: 5,
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
              color: PdfColors.white,
            ),
            child: pw.Column(
              children: [
                _buildTotalRow('Taxable Subtotal (Excl. Tax):', 'INR ${QuantityFormatter.formatClean(pr.totalExclTax)}'),
                if (pr.totalGst > 0)
                  _buildTotalRow('GST (CGST + SGST):', 'INR ${QuantityFormatter.formatClean(pr.totalGst)}'),
                if (pr.totalIgst > 0)
                  _buildTotalRow('IGST:', 'INR ${QuantityFormatter.formatClean(pr.totalIgst)}'),
                if (totalTax > 0 && pr.totalGst == 0 && pr.totalIgst == 0)
                  _buildTotalRow('Total Tax:', 'INR ${QuantityFormatter.formatClean(totalTax)}'),
                if (pr.roundOffValue != 0)
                  _buildTotalRow('Round Off:', 'INR ${QuantityFormatter.formatClean(pr.roundOffValue)}'),
                pw.Divider(color: _borderDark, thickness: 1),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('TOTAL DEBIT NOTE VALUE:',
                        style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
                    pw.Text('INR ${QuantityFormatter.formatClean(pr.grandTotal)}',
                        style: pw.TextStyle(fontSize: 11, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
                  ],
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// =========================================================================
  /// 17. PURCHASE RETURN SUMMARY REPORT (A4 Landscape)
  /// =========================================================================
  static Future<void> printPurchaseReturnReport(
    List<PurchaseReturnModel> list,
    DateTime? fromDate,
    DateTime? toDate, {
    bool share = false,
  }) async {
    final pdf = pw.Document();

    final dateRangeStr = (fromDate != null && toDate != null)
        ? '${AppDateFormatter.format(fromDate)} to ${AppDateFormatter.format(toDate)}'
        : 'All Recorded Returns';

    // Summary Tallies
    double totalQty = 0.0;
    double totalTaxable = 0.0;
    double totalTax = 0.0;
    double grandDebitTotal = 0.0;

    for (final r in list) {
      totalQty += r.totalReturnedQty;
      totalTaxable += r.totalExclTax;
      totalTax += (r.totalGst + r.totalIgst);
      grandDebitTotal += r.grandTotal;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 20),
        header: (context) => _buildReportHeader('Purchase Return Summary Report', subtitle: 'Date Range: $dateRangeStr'),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: [
              'Return #',
              'Date',
              'Orig Inv #',
              'Vendor',
              'Reason',
              'Items',
              'Return Qty',
              'Taxable (INR)',
              'Tax (INR)',
              'Debit Total (INR)',
            ],
            data: list.map((r) => [
              r.returnNo,
              AppDateFormatter.format(r.returnDate),
              r.invoiceNo,
              r.vendor,
              r.reason,
              r.totalItemsReturned.toString(),
              QuantityFormatter.formatClean(r.totalReturnedQty),
              QuantityFormatter.formatClean(r.totalExclTax),
              QuantityFormatter.formatClean(r.totalGst + r.totalIgst),
              QuantityFormatter.formatClean(r.grandTotal),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.6)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 7.5),
            cellAlignment: pw.Alignment.centerLeft,
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.center,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerLeft,
              4: pw.Alignment.centerLeft,
              5: pw.Alignment.center,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.centerRight,
              9: pw.Alignment.centerRight,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 5),
          ),
          pw.SizedBox(height: 12),
          // Grand Totals Summary Row
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('GRAND TOTALS (${list.length} Returns):',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.Text('Total Qty Returned: ${QuantityFormatter.formatClean(totalQty)} units',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('Total Taxable: INR ${QuantityFormatter.formatClean(totalTaxable)}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('Total Tax: INR ${QuantityFormatter.formatClean(totalTax)}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('TOTAL DEBIT: INR ${QuantityFormatter.formatClean(grandDebitTotal)}',
                    style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Purchase Return Report'),
      ),
    );

    final filename = 'Purchase_Return_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4.landscape);
  }

  /// =========================================================================
  /// 17. EXECUTIVE LIVE STOCK REPORT (A4 Landscape)
  /// =========================================================================
  static Future<void> printLiveStockReport(
    List<OwnerAdminLiveStockItem> rows, {
    String? category,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    final catText = (category == null || category.trim().isEmpty || category.trim().toUpperCase() == 'ALL')
        ? 'All Categories'
        : category.trim().toUpperCase();

    double totalStockSum = 0;
    double totalAdmin = 0;
    double totalStoreHouse = 0;
    double totalTea = 0;
    double totalChoc = 0;
    for (final r in rows) {
      totalStockSum += r.totalSystemStock;
      totalAdmin += r.adminStock;
      totalStoreHouse += r.storeHouseStock;
      totalTea += r.teaStock;
      totalChoc += r.chocolateStock;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        header: (context) => _buildReportHeader(
          'Live Stock Monitoring Report',
          subtitle: 'Category Filter: $catText | Total Items: ${rows.length} | Generated: ${AppDateFormatter.format(DateTime.now())} ${AppDateFormatter.formatTime(DateTime.now())}',
        ),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: [
              'Code',
              'Material Description',
              'Category',
              'Admin',
              'Store House',
              'Tea Dept',
              'Choc Dept',
              'Total Stock',
              'Unit',
            ],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              r.category.toUpperCase(),
              QuantityFormatter.formatClean(r.adminStock),
              QuantityFormatter.formatClean(r.storeHouseStock),
              QuantityFormatter.formatClean(r.teaStock),
              QuantityFormatter.formatClean(r.chocolateStock),
              QuantityFormatter.formatClean(r.totalSystemStock),
              r.unit.toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('SUMMARY (${rows.length} Materials in $catText):',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.Text('Admin: ${QuantityFormatter.formatClean(totalAdmin)}',
                    style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.Text('Store House: ${QuantityFormatter.formatClean(totalStoreHouse)}',
                    style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.Text('Tea: ${QuantityFormatter.formatClean(totalTea)}',
                    style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.Text('Choc: ${QuantityFormatter.formatClean(totalChoc)}',
                    style: pw.TextStyle(fontSize: 8, fontWeight: pw.FontWeight.bold)),
                pw.Text('TOTAL BUSINESS STOCK: ${QuantityFormatter.formatClean(totalStockSum)}',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Executive Management Live Stock Portal'),
      ),
    );

    final filename = 'Live_Stock_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4.landscape);
  }

  /// =========================================================================
  /// 18. MANAGEMENT OUT OF STOCK REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printOwnerOutOfStockReport(
    List<OwnerOutOfStockItem> rows, {
    bool share = false,
  }) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader(
          'Out of Stock Report (Business-Wide)',
          subtitle: 'Depleted Materials: ${rows.length} Items | Generated: ${AppDateFormatter.format(DateTime.now())} ${AppDateFormatter.formatTime(DateTime.now())}',
        ),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Category', 'Unit', 'Scope', 'Stock', 'Reorder Lvl', 'Status / Action'],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              r.category.toUpperCase(),
              r.unit.toUpperCase(),
              r.location,
              '0',
              r.reorderLevel > 0 ? QuantityFormatter.formatClean(r.reorderLevel) : '-',
              r.statusMessage.isNotEmpty ? r.statusMessage : 'Procurement Required',
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.center,
              4: pw.Alignment.center,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerLeft,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Zero-Stock Depleted Materials',
            extraInfo: 'Strictly materials where total enterprise availability is 0',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Out of Stock Report'),
      ),
    );

    final filename = 'Out_Of_Stock_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 19. MANAGEMENT REORDER WARNING REPORT (A4 Landscape)
  /// =========================================================================
  static Future<void> printOwnerReorderReport(
    List<OwnerReorderItem> rows, {
    String? filterMode,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        header: (context) => _buildReportHeader(
          'Reorder Level Warning Report',
          subtitle: 'Filter: ${filterMode ?? "Reorder Required"} | Total Items: ${rows.length} | Generated: ${AppDateFormatter.format(DateTime.now())} ${AppDateFormatter.formatTime(DateTime.now())}',
        ),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: [
              'Code',
              'Material Description',
              'Category',
              'Unit',
              'Available Stock',
              'Reorder Level',
              'Shortfall / Deficit',
              'Target Stock',
              'Status / Message',
            ],
            data: rows.map((r) {
              final deficit = (r.reorderLevel - r.currentStock);
              return [
                r.materialCode,
                r.description,
                r.category.toUpperCase(),
                r.unit.toUpperCase(),
                QuantityFormatter.formatClean(r.currentStock),
                r.reorderLevel > 0 ? QuantityFormatter.formatClean(r.reorderLevel) : 'Not Set',
                deficit > 0 ? QuantityFormatter.formatClean(deficit) : '0',
                (r.targetStock != null && r.targetStock! > 0) ? QuantityFormatter.formatClean(r.targetStock!) : '-',
                r.statusMessage.isNotEmpty ? r.statusMessage : r.status,
              ];
            }).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.center,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.centerRight,
              7: pw.Alignment.centerRight,
              8: pw.Alignment.centerLeft,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4.5),
          ),
          pw.SizedBox(height: 12),
          _buildSummaryCard(
            totalCount: rows.length,
            title: 'Reorder Level Monitor',
            extraInfo: 'Scope: Materials needing replenishment or configuration',
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Reorder Level Report'),
      ),
    );

    final filename = 'Reorder_Level_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4.landscape);
  }

  /// =========================================================================
  /// 20. MANAGEMENT EXPIRY LIST REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printOwnerExpiryReport(
    List<OwnerExpiryListItem> rows, {
    int? daysWindow,
    bool share = false,
  }) async {
    final pdf = pw.Document();

    int expiredCount = 0;
    int criticalCount = 0;
    for (final r in rows) {
      if (r.isExpired || r.daysLeft <= 0) {
        expiredCount++;
      } else if (r.daysLeft <= 7) {
        criticalCount++;
      }
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader(
          'Expiry Monitoring & Alert Report',
          subtitle: 'Alert Threshold: ${daysWindow ?? 30} Days | Total Tracked Lots: ${rows.length} | Generated: ${AppDateFormatter.format(DateTime.now())} ${AppDateFormatter.formatTime(DateTime.now())}',
        ),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: [
              'Code',
              'Material Description',
              'Lot / Batch #',
              'Quantity',
              'Unit',
              'Expiry Date',
              'Days Left',
              'Status',
            ],
            data: rows.map((r) => [
              r.materialCode,
              r.description,
              r.batchOrLot?.isNotEmpty == true ? r.batchOrLot! : '-',
              QuantityFormatter.formatClean(r.quantity),
              r.unit.toUpperCase(),
              AppDateFormatter.format(r.expiryDate),
              r.daysLeft.toString(),
              r.statusBadgeText,
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.center,
              5: pw.Alignment.center,
              6: pw.Alignment.center,
              7: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('SUMMARY (${rows.length} Tracked Lots):',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.Text('Already Expired: $expiredCount Lots',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.red900)),
                pw.Text('Critical (<=7 Days): $criticalCount Lots',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: PdfColors.orange900)),
                pw.Text('Alert Window: ${daysWindow ?? 30} Days',
                    style: const pw.TextStyle(fontSize: 8.5, color: PdfColors.grey800)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Expiry Monitoring Report'),
      ),
    );

    final filename = 'Expiry_List_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 21. TEA DEPARTMENT EXECUTIVE REPORT (A4 Landscape)
  /// =========================================================================
  static Future<void> printTeaDepartmentExecutiveReport(
    List<TeaTransferredMaterial> materials, {
    bool share = false,
  }) async {
    final pdf = pw.Document();

    double totalRcv = 0;
    double totalConsumed = 0;
    double totalBalance = 0;
    for (final m in materials) {
      totalRcv += m.netTransferred;
      totalConsumed += m.totalConsumed;
      totalBalance += m.currentBalance;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        margin: const pw.EdgeInsets.symmetric(horizontal: 20, vertical: 18),
        header: (context) => _buildReportHeader(
          'Tea Department Executive Report',
          subtitle: 'Active Transferred Materials: ${materials.length} | Generated: ${AppDateFormatter.format(DateTime.now())} ${AppDateFormatter.formatTime(DateTime.now())}',
        ),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Code', 'Material Description', 'Type', 'Received Qty', 'Consumed Qty', 'Current Balance', 'Unit'],
            data: materials.map((m) => [
              m.code,
              m.description,
              m.teaType.isNotEmpty ? m.teaType.toUpperCase() : 'TEA',
              QuantityFormatter.formatClean(m.netTransferred),
              QuantityFormatter.formatClean(m.totalConsumed),
              QuantityFormatter.formatClean(m.currentBalance),
              m.units.toUpperCase(),
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignments: {
              0: pw.Alignment.centerLeft,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.centerRight,
              5: pw.Alignment.centerRight,
              6: pw.Alignment.center,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('TEA DEPARTMENT TOTALS (${materials.length} Items):',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.Text('Total Received: ${QuantityFormatter.formatClean(totalRcv)}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('Total Consumed: ${QuantityFormatter.formatClean(totalConsumed)}',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('Total Balance: ${QuantityFormatter.formatClean(totalBalance)}',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Tea Department Executive Report'),
      ),
    );

    final filename = 'Tea_Department_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4.landscape);
  }

  /// =========================================================================
  /// 22. CHOCOLATE DEPARTMENT OPERATIONS REPORT (A4 Portrait)
  /// =========================================================================
  static Future<void> printChocolateDepartmentExecutiveReport(
    List<ChocolateOcrLedgerModel> items, {
    bool share = false,
  }) async {
    final pdf = pw.Document();

    double totalWeight = 0;
    int confirmedCount = 0;
    for (final item in items) {
      totalWeight += item.quantity;
      if (item.status.toUpperCase() == 'CONFIRMED') confirmedCount++;
    }

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader(
          'Chocolate Department Operations Report',
          subtitle: 'Total Logs: ${items.length} | Confirmed: $confirmedCount | Total Weight: ${QuantityFormatter.formatClean(totalWeight)} KG | Generated: ${AppDateFormatter.format(DateTime.now())}',
        ),
        build: (context) => [
          pw.TableHelper.fromTextArray(
            headers: ['Date', 'Product Code', 'Product / Material', 'Quantity', 'Status', 'Logged By'],
            data: items.map((r) => [
              AppDateFormatter.format(r.confirmedAt),
              r.productCode,
              r.description,
              QuantityFormatter.formatClean(r.quantity),
              r.status.toUpperCase(),
              r.createdBy?.isNotEmpty == true ? r.createdBy! : '-',
            ]).toList(),
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellAlignments: {
              0: pw.Alignment.center,
              1: pw.Alignment.centerLeft,
              2: pw.Alignment.centerLeft,
              3: pw.Alignment.centerRight,
              4: pw.Alignment.center,
              5: pw.Alignment.centerLeft,
            },
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 5, vertical: 5),
          ),
          pw.SizedBox(height: 12),
          pw.Container(
            padding: const pw.EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(4)),
            ),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text('CHOCOLATE LOG SUMMARY (${items.length} Records):',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.Text('Confirmed: $confirmedCount',
                    style: pw.TextStyle(fontSize: 8.5, fontWeight: pw.FontWeight.bold)),
                pw.Text('Total Weight: ${QuantityFormatter.formatClean(totalWeight)} KG',
                    style: pw.TextStyle(fontSize: 9, fontWeight: pw.FontWeight.bold, color: PdfColors.green900)),
              ],
            ),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Chocolate Department Operations Report'),
      ),
    );

    final filename = 'Chocolate_Department_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  /// =========================================================================
  /// 23. EXECUTIVE OVERALL OPERATIONS SUMMARY (A4 Portrait)
  /// =========================================================================
  static Future<void> printExecutiveOverallReport(
    OwnerDashboardSummary summary, {
    bool share = false,
  }) async {
    final pdf = pw.Document();

    pdf.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.symmetric(horizontal: 22, vertical: 20),
        header: (context) => _buildReportHeader(
          'Executive Overall Operations Report',
          subtitle: 'Generated: ${AppDateFormatter.format(DateTime.now())} ${AppDateFormatter.formatTime(DateTime.now())}',
        ),
        build: (context) => [
          pw.Container(
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border.all(color: _borderDark, width: 1),
              borderRadius: const pw.BorderRadius.all(pw.Radius.circular(6)),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text('FACTORY-WIDE EXECUTIVE CORE METRICS',
                    style: pw.TextStyle(fontSize: 10, fontWeight: pw.FontWeight.bold, color: _brandPrimary)),
                pw.SizedBox(height: 8),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    _buildKpiPdfCell('TOTAL RAW MATERIALS', '${summary.kpi.totalMaterials} Items'),
                    _buildKpiPdfCell('PURCHASE VALUATION', 'INR ${QuantityFormatter.formatClean(summary.invoices.totalPurchaseVal)}'),
                    _buildKpiPdfCell('FINISHED GOODS STOCK', '${QuantityFormatter.formatClean(summary.kpi.totalStorageStock)} units'),
                    _buildKpiPdfCell('TOTAL DISPATCHES', '${QuantityFormatter.formatClean(summary.dispatches.totalDispatchQty)} units'),
                  ],
                ),
              ],
            ),
          ),
          pw.SizedBox(height: 14),
          pw.Text('DEPARTMENT & OPERATIONAL SUMMARY',
              style: pw.TextStyle(fontSize: 9.5, fontWeight: pw.FontWeight.bold, color: PdfColors.black)),
          pw.SizedBox(height: 6),
          pw.TableHelper.fromTextArray(
            headers: ['Operation / Department', 'Metric 1', 'Metric 2', 'Status'],
            data: [
              ['Inward Purchases', '${summary.kpi.totalPurchasesCnt} Invoices', 'INR ${QuantityFormatter.formatClean(summary.invoices.totalPurchaseVal)}', 'Active'],
              ['Internal Transfers', '${summary.transfers.topDepartments.length} Departments', '${QuantityFormatter.formatClean(summary.transfers.totalTransfersOut)} units', 'Active'],
              ['Storage Finished Goods', '${summary.kpi.activeBatchesCnt} Active Batches', '${QuantityFormatter.formatClean(summary.kpi.totalStorageStock)} units', 'Healthy'],
              ['Dispatches & Deliveries', '${summary.kpi.totalDispatchedCnt} Consignments', '${QuantityFormatter.formatClean(summary.dispatches.totalDispatchQty)} units', 'Completed'],
              ['Expiring Materials Alert', '${summary.kpi.expiringSoonCnt} Lots within window', 'Threshold alert window active', summary.kpi.expiringSoonCnt > 0 ? 'Action Needed' : 'Normal'],
            ],
            headerStyle: pw.TextStyle(fontWeight: pw.FontWeight.bold, color: PdfColors.white, fontSize: 8.5),
            headerDecoration: const pw.BoxDecoration(color: _tableHeaderBg),
            rowDecoration: const pw.BoxDecoration(border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5))),
            oddRowDecoration: const pw.BoxDecoration(
              color: _tableZebraBg,
              border: pw.Border(bottom: pw.BorderSide(color: _borderGrey, width: 0.5)),
            ),
            cellStyle: const pw.TextStyle(fontSize: 8),
            cellPadding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          ),
          pw.SizedBox(height: 16),
          _buildSignatorySection(),
        ],
        footer: (context) => _buildFooter(context, 'Benchmark MMS | Executive Operations Summary'),
      ),
    );

    final filename = 'Executive_Operations_Report_${DateTime.now().millisecondsSinceEpoch}.pdf';
    await _outputPdf(pdf, filename, share: share, format: PdfPageFormat.a4);
  }

  static pw.Widget _buildFooter(pw.Context context, String label) {
    return pw.Container(
      margin: const pw.EdgeInsets.only(top: 8),
      decoration: const pw.BoxDecoration(
        border: pw.Border(top: pw.BorderSide(color: _borderGrey, width: 0.6)),
      ),
      padding: const pw.EdgeInsets.only(top: 4),
      child: pw.Row(
        mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
        children: [
          pw.Text(label, style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
          pw.Text('Page ${context.pageNumber} of ${context.pagesCount}',
              style: const pw.TextStyle(fontSize: 8, color: PdfColors.grey600)),
        ],
      ),
    );
  }
}
