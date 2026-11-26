import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/invoice_model.dart';
import '../../shared/widgets/confirmation_dialog.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../providers/app_providers.dart';
import '../providers/purchase_return_providers.dart';
import '../../core/services/pdf_export_service.dart';

class PurchaseReturnScreen extends ConsumerStatefulWidget {
  final InvoiceModel? existingInvoice;

  const PurchaseReturnScreen({super.key, this.existingInvoice});

  @override
  ConsumerState<PurchaseReturnScreen> createState() => _PurchaseReturnScreenState();
}

class _PurchaseReturnScreenState extends ConsumerState<PurchaseReturnScreen> {
  InvoiceModel? _selectedInvoice;
  DateTime _returnDate = DateTime.now();
  late TextEditingController _returnNoController;
  late TextEditingController _remarksController;
  String _selectedReason = 'Quality Defect / Rejected';
  bool _isSubmitting = false;

  final List<String> _reasonOptions = [
    'Quality Defect / Rejected',
    'Damaged in Transit',
    'Expired Material',
    'Wrong Material Supplied',
    'Excess / Over-supplied',
    'Rate Difference / Discrepancy',
    'Other',
  ];

  // State per item: invoiceItemId -> {selected: bool, qtyController: TextEditingController}
  final Map<int, bool> _itemSelected = {};
  final Map<int, TextEditingController> _qtyControllers = {};

  @override
  void initState() {
    super.initState();
    final todayStr = AppDateFormatter.toDbDate(_returnDate).replaceAll('-', '');
    final randSuffix = (100 + (DateTime.now().millisecond % 900)).toString();
    _returnNoController = TextEditingController(text: 'PR-$todayStr-$randSuffix');
    _remarksController = TextEditingController();

    if (widget.existingInvoice != null) {
      _selectedInvoice = widget.existingInvoice;
      _initItemsForInvoice(widget.existingInvoice!);
    }
  }

  void _initItemsForInvoice(InvoiceModel inv) {
    _itemSelected.clear();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    _qtyControllers.clear();

    for (final item in inv.items) {
      final returnable = item.remainingReturnableQuantity;
      final canReturn = returnable > 0.0001;
      _itemSelected[item.id] = false;
      _qtyControllers[item.id] = TextEditingController(
        text: canReturn ? QuantityFormatter.formatClean(returnable) : '0',
      );
    }
  }

  @override
  void dispose() {
    _returnNoController.dispose();
    _remarksController.dispose();
    for (final c in _qtyControllers.values) {
      c.dispose();
    }
    super.dispose();
  }

  void _selectAll(bool select) {
    setState(() {
      if (_selectedInvoice == null) return;
      for (final item in _selectedInvoice!.items) {
        if (item.canBeReturned) {
          _itemSelected[item.id] = select;
          if (select) {
            _qtyControllers[item.id]?.text = QuantityFormatter.formatClean(item.remainingReturnableQuantity);
          }
        }
      }
    });
  }

  double _getReturnQty(int itemId) {
    if (!(_itemSelected[itemId] ?? false)) return 0.0;
    final text = _qtyControllers[itemId]?.text.trim() ?? '';
    return double.tryParse(text) ?? 0.0;
  }

  // Live financial tally
  ({
    int count,
    double totalQty,
    double subtotal,
    double totalGst,
    double totalIgst,
    double grandTotal,
  }) _calculateTotals() {
    if (_selectedInvoice == null) {
      return (count: 0, totalQty: 0.0, subtotal: 0.0, totalGst: 0.0, totalIgst: 0.0, grandTotal: 0.0);
    }

    int count = 0;
    double totalQty = 0.0;
    double subtotal = 0.0;
    double totalGst = 0.0;
    double totalIgst = 0.0;

    for (final item in _selectedInvoice!.items) {
      final isSel = _itemSelected[item.id] ?? false;
      if (!isSel) continue;

      final retQty = _getReturnQty(item.id);
      if (retQty <= 0) continue;

      count++;
      totalQty += retQty;

      final gross = retQty * item.unitPrice;
      final disc = gross * (item.discountPercentage / 100.0);
      final net = gross - disc;

      double gst = 0.0;
      double igst = 0.0;
      if (item.igstPercentage > 0) {
        igst = net * (item.igstPercentage / 100.0);
      } else {
        gst = net * (item.gstPercentage / 100.0);
      }

      subtotal += net;
      totalGst += gst;
      totalIgst += igst;
    }

    final grandTotal = subtotal + totalGst + totalIgst;
    return (
      count: count,
      totalQty: totalQty,
      subtotal: subtotal,
      totalGst: totalGst,
      totalIgst: totalIgst,
      grandTotal: grandTotal,
    );
  }

  Future<void> _pickReturnDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _returnDate,
      firstDate: DateTime(2020),
      lastDate: DateTime.now().add(const Duration(days: 30)),
    );
    if (picked != null) {
      setState(() => _returnDate = picked);
    }
  }

  Future<void> _chooseInvoiceSheet() async {
    final invoicesAsync = await ref.read(invoicesRepositoryProvider).fetchInvoices(limit: 100);

    if (!mounted) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        String sheetSearch = '';
        return StatefulBuilder(
          builder: (context, setSheetState) {
            final filtered = invoicesAsync.where((inv) {
              if (inv.isFullyReturned) return false; // Hide completely returned invoices
              if (sheetSearch.isEmpty) return true;
              final q = sheetSearch.toLowerCase();
              return inv.invoiceNo.toLowerCase().contains(q) ||
                  inv.vendor.toLowerCase().contains(q) ||
                  inv.brand.toLowerCase().contains(q);
            }).toList();

            return DraggableScrollableSheet(
              initialChildSize: 0.75,
              minChildSize: 0.4,
              maxChildSize: 0.95,
              builder: (_, scrollController) {
                return Container(
                  decoration: BoxDecoration(
                    color: AppColors.background,
                    borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
                    border: Border.all(color: AppColors.glassBorder),
                  ),
                  child: Column(
                    children: [
                      Center(
                        child: Container(
                          margin: const EdgeInsets.only(top: 8, bottom: 8),
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: AppColors.textMuted.withValues(alpha: 0.4),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'Select Invoice to Return',
                              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.textPrimary),
                            ),
                            IconButton(
                              icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                              onPressed: () => Navigator.pop(context),
                            ),
                          ],
                        ),
                      ),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: TextField(
                          decoration: InputDecoration(
                            hintText: 'Search by Invoice #, Vendor, or Brand...',
                            prefixIcon: const Icon(Icons.search_rounded, size: 20, color: AppColors.primaryLight),
                            filled: true,
                            fillColor: AppColors.surface,
                            contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(10),
                              borderSide: BorderSide(color: AppColors.glassBorder),
                            ),
                          ),
                          onChanged: (val) => setSheetState(() => sheetSearch = val),
                        ),
                      ),
                      const SizedBox(height: 8),
                      Expanded(
                        child: filtered.isEmpty
                          ? const Center(child: EmptyStateWidget(title: 'No returnable invoices found', message: 'All invoices are either fully returned or none match your search.'))
                          : ListView.separated(
                              controller: scrollController,
                              padding: const EdgeInsets.all(16),
                              itemCount: filtered.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final inv = filtered[i];
                                return InkWell(
                                  borderRadius: BorderRadius.circular(10),
                                  onTap: () {
                                    Navigator.pop(context);
                                    setState(() {
                                      _selectedInvoice = inv;
                                      _initItemsForInvoice(inv);
                                    });
                                  },
                                  child: GlassCard(
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                children: [
                                                  Text(
                                                    'Inv #${inv.invoiceNo}',
                                                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryLight),
                                                  ),
                                                  if (inv.hasReturns) ...[
                                                    const SizedBox(width: 6),
                                                    Container(
                                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                      decoration: BoxDecoration(
                                                        color: AppColors.warning.withValues(alpha: 0.15),
                                                        borderRadius: BorderRadius.circular(3),
                                                      ),
                                                      child: const Text('Partial Return', style: TextStyle(fontSize: 9, color: AppColors.warning, fontWeight: FontWeight.bold)),
                                                    ),
                                                  ],
                                                ],
                                              ),
                                              const SizedBox(height: 3),
                                              Text(inv.vendor, style: const TextStyle(fontSize: 12, color: AppColors.textPrimary)),
                                              Text(
                                                'Date: ${AppDateFormatter.format(inv.date)} • ${inv.items.length} items',
                                                style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                                              ),
                                            ],
                                          ),
                                        ),
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.end,
                                          children: [
                                            Text(
                                              '₹${QuantityFormatter.formatClean(inv.finalTotal)}',
                                              style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                                            ),
                                            if (inv.hasReturns)
                                              Text(
                                                'Bal: ₹${QuantityFormatter.formatClean(inv.netPayable)}',
                                                style: const TextStyle(fontSize: 10, color: AppColors.success, fontWeight: FontWeight.bold),
                                              ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  ),
                                );
                              },
                            ),
                      ),
                    ],
                  ),
                );
              },
            );
          },
        );
      },
    );
  }

  Future<void> _submitPurchaseReturn() async {
    if (_selectedInvoice == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select an invoice first.'), backgroundColor: AppColors.danger),
      );
      return;
    }

    final totals = _calculateTotals();
    if (totals.count == 0 || totals.totalQty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please select at least one material with return quantity > 0.'), backgroundColor: AppColors.danger),
      );
      return;
    }

    // Prepare line items
    final returnItems = <Map<String, dynamic>>[];
    for (final item in _selectedInvoice!.items) {
      final isSel = _itemSelected[item.id] ?? false;
      if (!isSel) continue;

      final retQty = _getReturnQty(item.id);
      if (retQty <= 0) continue;

      final maxRet = item.remainingReturnableQuantity;
      if (retQty > maxRet + 0.0001) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Return qty for ${item.material} cannot exceed ${QuantityFormatter.formatClean(maxRet)}.'), backgroundColor: AppColors.danger),
        );
        return;
      }

      returnItems.add({
        'invoice_item_id': item.id,
        'material': item.material,
        'description': item.hsnSac.isNotEmpty ? item.material : item.material,
        'category': item.teaType.isNotEmpty ? 'Tea' : 'General',
        'unit': item.unit,
        'returned_quantity': retQty,
        'unit_price': item.unitPrice,
        'discount_percentage': item.discountPercentage,
        'gst_percentage': item.gstPercentage,
        'igst_percentage': item.igstPercentage,
        'lot_no': item.lotNo,
        'batch_no': item.batchNo,
      });
    }

    final confirmed = await ConfirmationDialog.show(
      context,
      title: 'Confirm Purchase Return?',
      message:
          'You are returning ${totals.count} material(s) totaling ${QuantityFormatter.formatClean(totals.totalQty)} units with a Debit Value of ₹${QuantityFormatter.formatClean(totals.grandTotal)}.\n\nThis will atomically deduct the materials from warehouse inventory and reduce the invoice net bill.',
      confirmText: 'Yes, Process Return',
      isDestructive: false,
    );

    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);

    try {
      final isFullReturn = totals.count == _selectedInvoice!.items.length &&
          _selectedInvoice!.items.every((it) => (_getReturnQty(it.id) - it.remainingReturnableQuantity).abs() < 0.0001);

      final header = {
        'invoice_id': _selectedInvoice!.id,
        'return_no': _returnNoController.text.trim(),
        'return_date': AppDateFormatter.toDbDate(_returnDate),
        'reason': _selectedReason,
        'remarks': _remarksController.text.trim(),
        'return_type': isFullReturn ? 'FULL' : 'PARTIAL',
        'round_off_value': 0.00,
      };

      final res = await ref.read(purchaseReturnRepositoryProvider).createPurchaseReturn(
            returnHeader: header,
            items: returnItems,
          );

      // Invalidate relevant providers to refresh UI across app
      ref.invalidate(invoicesListProvider);
      ref.invalidate(invoiceDetailsProvider(_selectedInvoice!.id));
      ref.invalidate(invoiceReturnsProvider(_selectedInvoice!.id));
      ref.invalidate(purchaseReturnsListProvider);
      ref.invalidate(materialsListProvider);
      ref.invalidate(activeBatchesProvider);
      ref.invalidate(dashboardSummaryProvider);
      ref.invalidate(dailyLedgerReportProvider);

      if (!mounted) return;

      setState(() => _isSubmitting = false);

      final returnId = res['return_id'] as int? ?? 0;

      await showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          backgroundColor: AppColors.surface,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: AppColors.glassBorder)),
          title: Row(
            children: const [
              Icon(Icons.check_circle_rounded, color: AppColors.success, size: 24),
              SizedBox(width: 8),
              Text('Purchase Return Completed', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Return Memo #${res['return_no']} created successfully.', style: const TextStyle(fontSize: 13, color: AppColors.textPrimary)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(color: AppColors.background, borderRadius: BorderRadius.circular(8)),
                child: Column(
                  children: [
                    _buildDialogRow('Invoice #:', _selectedInvoice!.invoiceNo),
                    _buildDialogRow('Vendor:', _selectedInvoice!.vendor),
                    _buildDialogRow('Returned Qty:', '${QuantityFormatter.formatClean(totals.totalQty)} items'),
                    _buildDialogRow('Debit Value:', '₹${QuantityFormatter.formatClean(totals.grandTotal)}', isHighlight: true),
                    _buildDialogRow('New Net Invoice:', '₹${QuantityFormatter.formatClean(res['invoice_net_balance'] ?? 0)}', isBold: true),
                  ],
                ),
              ),
              const SizedBox(height: 10),
              const Text('Materials inventory stock has been atomically decremented.', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.pop(ctx);
                Navigator.pop(context); // Exit return screen
              },
              child: const Text('Done'),
            ),
            if (returnId > 0)
              ElevatedButton.icon(
                icon: const Icon(Icons.print_rounded, size: 16),
                label: const Text('Print Debit Note'),
                style: ElevatedButton.styleFrom(backgroundColor: AppColors.primary),
                onPressed: () async {
                  Navigator.pop(ctx);
                  final pr = await ref.read(purchaseReturnRepositoryProvider).fetchPurchaseReturnDetails(returnId);
                  PdfExportService.printPurchaseReturn(pr);
                  if (mounted) Navigator.pop(context);
                },
              ),
          ],
        ),
      );
    } catch (e) {
      setState(() => _isSubmitting = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Failed to process return: $e'), backgroundColor: AppColors.danger, behavior: SnackBarBehavior.floating),
        );
      }
    }
  }

  Widget _buildDialogRow(String label, String value, {bool isHighlight = false, bool isBold = false}) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 2),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
          Text(
            value,
            style: TextStyle(
              fontSize: 11,
              fontWeight: (isHighlight || isBold) ? FontWeight.bold : FontWeight.w500,
              color: isHighlight ? AppColors.warning : AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final totals = _calculateTotals();

    return Scaffold(
      appBar: AppBar(
        title: const Text('Purchase / Invoice Return'),
        actions: [
          if (_selectedInvoice != null)
            TextButton.icon(
              icon: const Icon(Icons.swap_horiz_rounded, size: 16, color: AppColors.primaryLight),
              label: const Text('Change Invoice', style: TextStyle(color: AppColors.primaryLight, fontSize: 12)),
              onPressed: _chooseInvoiceSheet,
            ),
        ],
      ),
      body: AmbientBackground(
        child: _isSubmitting
            ? const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(),
                    SizedBox(height: 16),
                    Text('Reconciling stock & processing debit note...', style: TextStyle(color: AppColors.textSecondary)),
                  ],
                ),
              )
            : Column(
                children: [
                  Expanded(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.all(16),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          // 1. Invoice Selection Card
                          if (_selectedInvoice == null)
                            GlassCard(
                              padding: const EdgeInsets.all(20),
                              child: Column(
                                children: [
                                  const Icon(Icons.receipt_long_rounded, size: 48, color: AppColors.primaryLight),
                                  const SizedBox(height: 12),
                                  Text(
                                    'Select an Inward Invoice to Return',
                                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 15, color: AppColors.textPrimary),
                                  ),
                                  const SizedBox(height: 6),
                                  const Text(
                                    'Choose an invoice to return either the entire purchase bill or individual materials.',
                                    textAlign: TextAlign.center,
                                    style: TextStyle(fontSize: 12, color: AppColors.textMuted),
                                  ),
                                  const SizedBox(height: 16),
                                  ElevatedButton.icon(
                                    icon: const Icon(Icons.search_rounded),
                                    label: const Text('Browse Invoices'),
                                    style: ElevatedButton.styleFrom(
                                      backgroundColor: AppColors.primary,
                                      foregroundColor: Colors.white,
                                      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                                    ),
                                    onPressed: _chooseInvoiceSheet,
                                  ),
                                ],
                              ),
                            )
                          else ...[
                            // Selected Invoice Header Card
                            GlassCard(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Row(
                                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                    children: [
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            'Invoice #${_selectedInvoice!.invoiceNo}',
                                            style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 16, color: AppColors.primaryLight),
                                          ),
                                          Text(
                                            _selectedInvoice!.vendor,
                                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                                          ),
                                          Text(
                                            'Invoice Date: ${AppDateFormatter.format(_selectedInvoice!.date)}',
                                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                          ),
                                        ],
                                      ),
                                      Column(
                                        crossAxisAlignment: CrossAxisAlignment.end,
                                        children: [
                                          const Text('Invoice Total', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                          Text(
                                            '₹${QuantityFormatter.formatClean(_selectedInvoice!.finalTotal)}',
                                            style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.textPrimary),
                                          ),
                                          if (_selectedInvoice!.hasReturns) ...[
                                            const SizedBox(height: 2),
                                            Text(
                                              'Returned: -₹${QuantityFormatter.formatClean(_selectedInvoice!.returnedAmount)}',
                                              style: const TextStyle(fontSize: 10, color: AppColors.warning, fontWeight: FontWeight.w600),
                                            ),
                                            Text(
                                              'Net Balance: ₹${QuantityFormatter.formatClean(_selectedInvoice!.netPayable)}',
                                              style: const TextStyle(fontSize: 11, color: AppColors.success, fontWeight: FontWeight.bold),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 14),

                            // Return Memo Details Card (Date, Reason, Memo No, Remarks)
                            GlassCard(
                              padding: const EdgeInsets.all(14),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    'Return Details & Reason',
                                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryLight),
                                  ),
                                  const SizedBox(height: 10),
                                  Row(
                                    children: [
                                      Expanded(
                                        child: TextFormField(
                                          controller: _returnNoController,
                                          decoration: InputDecoration(
                                            labelText: 'Debit Note / Return No',
                                            prefixIcon: const Icon(Icons.tag_rounded, size: 16),
                                            border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                            contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: 10),
                                      Expanded(
                                        child: InkWell(
                                          onTap: _pickReturnDate,
                                          borderRadius: BorderRadius.circular(8),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 12),
                                            decoration: BoxDecoration(
                                              border: Border.all(color: AppColors.glassBorder),
                                              borderRadius: BorderRadius.circular(8),
                                              color: AppColors.surface,
                                            ),
                                            child: Row(
                                              children: [
                                                const Icon(Icons.calendar_today_rounded, size: 16, color: AppColors.primaryLight),
                                                const SizedBox(width: 8),
                                                Expanded(
                                                  child: Text(
                                                    AppDateFormatter.format(_returnDate),
                                                    style: const TextStyle(fontSize: 12, color: AppColors.textPrimary),
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(height: 10),
                                  DropdownButtonFormField<String>(
                                    value: _selectedReason,
                                    decoration: InputDecoration(
                                      labelText: 'Reason for Return',
                                      prefixIcon: const Icon(Icons.report_problem_rounded, size: 16),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    ),
                                    dropdownColor: AppColors.surface,
                                    items: _reasonOptions.map((r) => DropdownMenuItem(value: r, child: Text(r, style: const TextStyle(fontSize: 12)))).toList(),
                                    onChanged: (val) {
                                      if (val != null) setState(() => _selectedReason = val);
                                    },
                                  ),
                                  const SizedBox(height: 10),
                                  TextFormField(
                                    controller: _remarksController,
                                    decoration: InputDecoration(
                                      labelText: 'Remarks / Notes (Optional)',
                                      prefixIcon: const Icon(Icons.notes_rounded, size: 16),
                                      border: OutlineInputBorder(borderRadius: BorderRadius.circular(8)),
                                      contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                    ),
                                  ),
                                ],
                              ),
                            ),

                            const SizedBox(height: 14),

                            // Items Header with Whole Return / Custom Return Quick Toggles
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Invoice Materials (${_selectedInvoice!.items.length})',
                                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                                ),
                                Row(
                                  children: [
                                    TextButton(
                                      onPressed: () => _selectAll(true),
                                      child: const Text('Return All', style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.primaryLight)),
                                    ),
                                    TextButton(
                                      onPressed: () => _selectAll(false),
                                      child: const Text('Deselect', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                    ),
                                  ],
                                ),
                              ],
                            ),

                            const SizedBox(height: 6),

                            // Items List
                            ListView.separated(
                              shrinkWrap: true,
                              physics: const NeverScrollableScrollPhysics(),
                              itemCount: _selectedInvoice!.items.length,
                              separatorBuilder: (_, __) => const SizedBox(height: 8),
                              itemBuilder: (context, i) {
                                final item = _selectedInvoice!.items[i];
                                final isSelected = _itemSelected[item.id] ?? false;
                                final returnable = item.remainingReturnableQuantity;
                                final canReturn = item.canBeReturned;
                                final qtyCtrl = _qtyControllers[item.id];

                                return GlassCard(
                                  padding: const EdgeInsets.all(12),
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Row(
                                        children: [
                                          Checkbox(
                                            value: isSelected,
                                            activeColor: AppColors.primary,
                                            onChanged: canReturn
                                                ? (val) {
                                                    setState(() {
                                                      _itemSelected[item.id] = val ?? false;
                                                      if (val == true && (qtyCtrl?.text.isEmpty ?? true)) {
                                                        qtyCtrl?.text = QuantityFormatter.formatClean(returnable);
                                                      }
                                                    });
                                                  }
                                                : null,
                                          ),
                                          Expanded(
                                            child: Column(
                                              crossAxisAlignment: CrossAxisAlignment.start,
                                              children: [
                                                Row(
                                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                  children: [
                                                    Text(
                                                      'Code: ${item.material}',
                                                      style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryLight),
                                                    ),
                                                    if (!canReturn)
                                                      Container(
                                                        padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                                        decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(3)),
                                                        child: const Text('Fully Returned', style: TextStyle(fontSize: 9, color: AppColors.textMuted, fontWeight: FontWeight.bold)),
                                                      )
                                                    else
                                                      Text(
                                                        'Rate: ₹${QuantityFormatter.formatClean(item.unitPrice)} / ${item.unit}',
                                                        style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                                                      ),
                                                  ],
                                                ),
                                                Text(
                                                  'Invoiced: ${QuantityFormatter.formatClean(item.quantity)} ${item.unit} | Returnable: ${QuantityFormatter.formatClean(returnable)} ${item.unit}',
                                                  style: TextStyle(
                                                    fontSize: 11,
                                                    color: canReturn ? AppColors.textSecondary : AppColors.textMuted,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                      if (isSelected && canReturn) ...[
                                        const Divider(height: 12),
                                        Row(
                                          children: [
                                            const SizedBox(width: 48),
                                            Expanded(
                                              flex: 4,
                                              child: TextFormField(
                                                controller: qtyCtrl,
                                                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                                                inputFormatters: [
                                                  FilteringTextInputFormatter.allow(RegExp(r'^\d+\.?\d{0,3}')),
                                                ],
                                                decoration: InputDecoration(
                                                  labelText: 'Return Quantity (${item.unit})',
                                                  isDense: true,
                                                  contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
                                                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(6)),
                                                ),
                                                onChanged: (_) => setState(() {}),
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            OutlinedButton(
                                              style: OutlinedButton.styleFrom(
                                                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
                                                minimumSize: const Size(40, 34),
                                              ),
                                              onPressed: () {
                                                setState(() {
                                                  qtyCtrl?.text = QuantityFormatter.formatClean(returnable);
                                                });
                                              },
                                              child: const Text('Max', style: TextStyle(fontSize: 10)),
                                            ),
                                            const SizedBox(width: 12),
                                            // Line total for this return
                                            Expanded(
                                              flex: 4,
                                              child: Column(
                                                crossAxisAlignment: CrossAxisAlignment.end,
                                                children: [
                                                  const Text('Line Total', style: TextStyle(fontSize: 9, color: AppColors.textMuted)),
                                                  Builder(builder: (_) {
                                                    final retQ = _getReturnQty(item.id);
                                                    final gross = retQ * item.unitPrice;
                                                    final disc = gross * (item.discountPercentage / 100.0);
                                                    final net = gross - disc;
                                                    final taxPct = item.igstPercentage > 0 ? item.igstPercentage : item.gstPercentage;
                                                    final tax = net * (taxPct / 100.0);
                                                    final total = net + tax;
                                                    return Text(
                                                      '₹${QuantityFormatter.formatClean(total)}',
                                                      style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 12, color: AppColors.warning),
                                                    );
                                                  }),
                                                ],
                                              ),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ],
                                  ),
                                );
                              },
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),

                  // Bottom Sticky Financial Summary & Submit Button
                  if (_selectedInvoice != null)
                    Container(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                      decoration: BoxDecoration(
                        color: AppColors.surface,
                        border: Border(top: BorderSide(color: AppColors.glassBorder)),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.3),
                            blurRadius: 10,
                            offset: const Offset(0, -4),
                          ),
                        ],
                      ),
                      child: SafeArea(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            // Live Tally Summary
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      '${totals.count} item(s) selected (${QuantityFormatter.formatClean(totals.totalQty)} qty)',
                                      style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                    ),
                                    Row(
                                      children: [
                                        const Text('Return Debit Total: ', style: TextStyle(fontSize: 12, color: AppColors.textPrimary)),
                                        Text(
                                          '-₹${QuantityFormatter.formatClean(totals.grandTotal)}',
                                          style: GoogleFonts.inter(
                                            fontWeight: FontWeight.bold,
                                            fontSize: 15,
                                            color: AppColors.warning,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ],
                                ),
                                Column(
                                  crossAxisAlignment: CrossAxisAlignment.end,
                                  children: [
                                    const Text('Net Invoice Balance', style: TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                    Text(
                                      '₹${QuantityFormatter.formatClean((_selectedInvoice!.netPayable - totals.grandTotal).clamp(0.0, double.infinity))}',
                                      style: GoogleFonts.inter(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 15,
                                        color: AppColors.success,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            SizedBox(
                              width: double.infinity,
                              child: ElevatedButton.icon(
                                icon: const Icon(Icons.assignment_return_rounded),
                                label: const Text('Process Purchase Return'),
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: AppColors.primary,
                                  foregroundColor: Colors.white,
                                  padding: const EdgeInsets.symmetric(vertical: 12),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                                ),
                                onPressed: totals.count > 0 && totals.totalQty > 0 ? _submitPurchaseReturn : null,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
      ),
    );
  }
}
