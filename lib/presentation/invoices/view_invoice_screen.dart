import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/theme/glass_widgets.dart';
import '../../core/services/pdf_export_service.dart';
import '../../data/models/invoice_model.dart';
import '../../shared/widgets/confirmation_dialog.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../../shared/widgets/status_badge.dart';
import '../providers/app_providers.dart';
import '../providers/purchase_return_providers.dart';
import 'add_invoice_screen.dart';
import 'purchase_return_screen.dart';

class ViewInvoiceScreen extends ConsumerStatefulWidget {
  final int invoiceId;

  const ViewInvoiceScreen({super.key, required this.invoiceId});

  @override
  ConsumerState<ViewInvoiceScreen> createState() => _ViewInvoiceScreenState();
}

class _ViewInvoiceScreenState extends ConsumerState<ViewInvoiceScreen> {
  bool _isDeleting = false;

  Future<void> _deleteInvoice(InvoiceModel inv) async {
    final confirmed = await ConfirmationDialog.show(
      context,
      title: 'Delete Invoice ${inv.invoiceNo}?',
      message: 'Deleting this inward invoice will atomically reverse and decrement the stock for all line items from live materials inventory. This action cannot be undone.',
      confirmText: 'Yes, Delete & Reverse Stock',
      isDestructive: true,
    );

    if (!confirmed || !mounted) return;

    setState(() => _isDeleting = true);

    try {
      await ref.read(invoicesRepositoryProvider).deleteInvoice(inv.id);
      ref.invalidate(invoicesListProvider);
      ref.invalidate(materialsListProvider);
      ref.invalidate(activeBatchesProvider);
      ref.invalidate(dashboardSummaryProvider);

      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('Invoice deleted and material stock reverted successfully.'),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
        Navigator.pop(context);
      }
    } catch (e) {
      setState(() => _isDeleting = false);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to delete invoice: $e'),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final invoiceAsync = ref.watch(invoiceDetailsProvider(widget.invoiceId));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Invoice Details'),
        actions: [
          invoiceAsync.maybeWhen(
            data: (inv) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.print_rounded, color: AppColors.primaryLight),
                  tooltip: 'Print Tax Invoice (A4 PDF)',
                  onPressed: () => PdfExportService.printInvoice(inv),
                ),
                IconButton(
                  icon: const Icon(Icons.share_rounded, color: AppColors.accent),
                  tooltip: 'Share Invoice PDF',
                  onPressed: () => PdfExportService.printInvoice(inv, share: true),
                ),
                IconButton(
                  icon: const Icon(Icons.assignment_return_rounded, color: AppColors.warning),
                  tooltip: inv.isFullyReturned ? 'Fully Returned' : 'Purchase Return / Debit Note',
                  onPressed: inv.isFullyReturned
                      ? null
                      : () => Navigator.push(
                            context,
                            MaterialPageRoute(builder: (_) => PurchaseReturnScreen(existingInvoice: inv)),
                          ),
                ),
                IconButton(
                  icon: const Icon(Icons.edit_outlined, color: AppColors.secondary),
                  tooltip: 'Edit Invoice',
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => AddInvoiceScreen(existingInvoice: inv)),
                  ),
                ),
                IconButton(
                  icon: const Icon(Icons.delete_outline, color: AppColors.danger),
                  tooltip: 'Delete & Rollback Stock',
                  onPressed: _isDeleting ? null : () => _deleteInvoice(inv),
                ),
              ],
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      body: AmbientBackground(
        child: invoiceAsync.when(
          loading: () => const LoadingSkeletonList(count: 4),
          error: (err, _) => Center(
            child: EmptyStateWidget(
              title: 'Unable to load invoice',
              message: err.toString(),
            ),
          ),
          data: (inv) {
            return SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Header Card
                  GlassCard(
                    accentColor: AppColors.primary,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                              decoration: BoxDecoration(
                                color: AppColors.primary.withValues(alpha: 0.2),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                inv.invoiceNo,
                                style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryLight),
                              ),
                            ),
                            Row(
                              children: [
                                if (inv.hasReturns) ...[
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                    decoration: BoxDecoration(
                                      color: (inv.isFullyReturned ? AppColors.danger : AppColors.warning).withValues(alpha: 0.15),
                                      borderRadius: BorderRadius.circular(4),
                                    ),
                                    child: Text(
                                      inv.isFullyReturned ? 'FULLY RETURNED' : 'PARTIALLY RETURNED',
                                      style: TextStyle(
                                        fontSize: 9,
                                        fontWeight: FontWeight.bold,
                                        color: inv.isFullyReturned ? AppColors.danger : AppColors.warning,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 6),
                                ],
                                StatusBadge(status: inv.paymentStatus),
                              ],
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Text(
                          inv.vendor.isNotEmpty ? inv.vendor : 'Vendor: Not Specified',
                          style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w800, color: AppColors.textPrimary),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            const Icon(Icons.access_time, size: 13, color: AppColors.textMuted),
                            const SizedBox(width: 4),
                            Text(
                              'Recorded: ${AppDateFormatter.formatWithTime(inv.createdAt ?? inv.date)}',
                              style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                            ),
                            if (inv.purchaseId.isNotEmpty) ...[
                              const SizedBox(width: 12),
                              Text('• Purchase ID: ${inv.purchaseId}', style: const TextStyle(fontSize: 12, color: AppColors.textMuted)),
                            ],
                          ],
                        ),
                        if (inv.remarks.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          Text('Remarks: ${inv.remarks}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted, fontStyle: FontStyle.italic)),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 16),

                  // Line Items Section
                  Text(
                    'Line Items (${inv.items.length})',
                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.textPrimary),
                  ),
                  const SizedBox(height: 10),

                  ListView.separated(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: inv.items.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final item = inv.items[i];
                      final lot = item.lotNo.isNotEmpty ? item.lotNo : item.batchNo;
                      return GlassCard(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  item.material,
                                  style: GoogleFonts.inter(fontWeight: FontWeight.w700, fontSize: 13, color: AppColors.primaryLight),
                                ),
                                Text(
                                  QuantityFormatter.formatCurrency(item.itemTotal),
                                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.success),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Text(
                                  'Qty: ${QuantityFormatter.formatDualUnit(item.quantity, item.unit)} @ ${QuantityFormatter.formatCurrency(item.unitPrice)}',
                                  style: const TextStyle(fontSize: 12, color: AppColors.textSecondary),
                                ),
                                Text(
                                  'Tax: ${QuantityFormatter.formatCurrency(item.itemGstValue + item.itemIgstValue)}',
                                  style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                            if (lot.isNotEmpty || item.grade.isNotEmpty || item.brand.isNotEmpty) ...[
                              const SizedBox(height: 4),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      if (lot.isNotEmpty)
                                        Text('Lot: $lot', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                      if (lot.isNotEmpty && item.brand.isNotEmpty)
                                        const Text(' • ', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                      if (item.brand.isNotEmpty)
                                        Container(
                                          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                                          decoration: BoxDecoration(
                                            color: AppColors.secondary.withValues(alpha: 0.15),
                                            borderRadius: BorderRadius.circular(4),
                                            border: Border.all(color: AppColors.secondary.withValues(alpha: 0.3)),
                                          ),
                                          child: Text(
                                            'Brand: ${item.brand}',
                                            style: const TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.secondary),
                                          ),
                                        ),
                                    ],
                                  ),
                                  if (item.grade.isNotEmpty)
                                    Text('Grade: ${item.grade}', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                                ],
                              ),
                            ],
                          ],
                        ),
                      );
                    },
                  ),
                  const SizedBox(height: 16),

                  // Financial Totals
                  GlassCard(
                    child: Column(
                      children: [
                        _buildRow('Subtotal (Excl. Tax)', QuantityFormatter.formatCurrency(inv.totalExclTax)),
                        const SizedBox(height: 6),
                        _buildRow('Total GST', QuantityFormatter.formatCurrency(inv.totalGst)),
                        if (inv.totalGst > 0) ...[
                          Padding(
                            padding: const EdgeInsets.only(left: 14, top: 2, bottom: 4),
                            child: Column(
                              children: [
                                _buildSubRow('CGST', QuantityFormatter.formatCurrency(inv.totalGst / 2.0)),
                                const SizedBox(height: 2),
                                _buildSubRow('SGST', QuantityFormatter.formatCurrency(inv.totalGst / 2.0)),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 6),
                        _buildRow('Total IGST', QuantityFormatter.formatCurrency(inv.totalIgst)),
                        const Divider(height: 16),
                        _buildRow('Grand Total', QuantityFormatter.formatCurrency(inv.grandTotal), isBold: true),
                        if (inv.roundOffValue != 0) ...[
                          const SizedBox(height: 6),
                          _buildRow('Round Off', QuantityFormatter.formatCurrency(inv.roundOffValue)),
                        ],
                        const Divider(height: 16),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text('Original Invoice Total', style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                            Text(
                              QuantityFormatter.formatCurrency(inv.finalTotal > 0 ? inv.finalTotal : inv.grandTotal),
                              style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                            ),
                          ],
                        ),
                        if (inv.hasReturns) ...[
                          const SizedBox(height: 6),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Returned Amount (Debit Note)', style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.warning)),
                              Text(
                                '- ${QuantityFormatter.formatCurrency(inv.returnedAmount)}',
                                style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.warning),
                              ),
                            ],
                          ),
                          const Divider(height: 16),
                          Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Text('Net Payable Balance', style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: AppColors.textPrimary)),
                              Text(
                                QuantityFormatter.formatCurrency(inv.netPayable),
                                style: GoogleFonts.inter(fontSize: 18, fontWeight: FontWeight.w900, color: AppColors.success),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),

                  // Purchase Returns List Section (if returns exist)
                  Consumer(
                    builder: (context, ref, _) {
                      final returnsAsync = ref.watch(invoiceReturnsProvider(inv.id));
                      return returnsAsync.maybeWhen(
                        data: (returns) {
                          if (returns.isEmpty) return const SizedBox.shrink();
                          return Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              const SizedBox(height: 16),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    'Debit Notes / Returns Issued (${returns.length})',
                                    style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.bold, color: AppColors.warning),
                                  ),
                                  Text(
                                    'Total: -₹${QuantityFormatter.formatClean(inv.returnedAmount)}',
                                    style: const TextStyle(fontSize: 12, fontWeight: FontWeight.bold, color: AppColors.warning),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              ...returns.map((ret) => GlassCard(
                                    margin: const EdgeInsets.only(bottom: 8),
                                    padding: const EdgeInsets.all(12),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Column(
                                          crossAxisAlignment: CrossAxisAlignment.start,
                                          children: [
                                            Text(
                                              ret.returnNo,
                                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.warning),
                                            ),
                                            Text(
                                              'Date: ${AppDateFormatter.format(ret.returnDate)} • ${ret.reason}',
                                              style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                            ),
                                            Text(
                                              '${ret.items.length} items (${QuantityFormatter.formatClean(ret.totalReturnedQty)} units)',
                                              style: const TextStyle(fontSize: 10, color: AppColors.textSecondary),
                                            ),
                                          ],
                                        ),
                                        Row(
                                          children: [
                                            Text(
                                              '-₹${QuantityFormatter.formatClean(ret.grandTotal)}',
                                              style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.bold, color: AppColors.warning),
                                            ),
                                            const SizedBox(width: 8),
                                            IconButton(
                                              icon: const Icon(Icons.print_rounded, size: 18, color: AppColors.primaryLight),
                                              tooltip: 'Print Debit Note',
                                              onPressed: () => PdfExportService.printPurchaseReturn(ret),
                                            ),
                                          ],
                                        ),
                                      ],
                                    ),
                                  )),
                            ],
                          );
                        },
                        orElse: () => const SizedBox.shrink(),
                      );
                    },
                  ),

                  // Return Action Button
                  if (!inv.isFullyReturned) ...[
                    const SizedBox(height: 16),
                    OutlinedButton.icon(
                      icon: const Icon(Icons.assignment_return_rounded, color: AppColors.warning),
                      label: const Text('Return Materials / Issue Debit Note', style: TextStyle(color: AppColors.warning)),
                      style: OutlinedButton.styleFrom(
                        side: BorderSide(color: AppColors.warning.withValues(alpha: 0.5)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                      ),
                      onPressed: () {
                        Navigator.push(
                          context,
                          MaterialPageRoute(builder: (_) => PurchaseReturnScreen(existingInvoice: inv)),
                        );
                      },
                    ),
                  ],
                ],
              ),
            );
          },
        ),
      ),
    );
  }

  Widget _buildRow(String label, String value, {bool isBold = false}) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 13,
            color: isBold ? AppColors.textPrimary : AppColors.textSecondary,
            fontWeight: isBold ? FontWeight.bold : FontWeight.normal,
          ),
        ),
        Text(
          value,
          style: GoogleFonts.inter(
            fontSize: isBold ? 14 : 13,
            fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
            color: isBold ? AppColors.textPrimary : AppColors.textSecondary,
          ),
        ),
      ],
    );
  }

  Widget _buildSubRow(String label, String value) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          '• $label',
          style: GoogleFonts.inter(fontSize: 12, color: AppColors.textMuted),
        ),
        Text(
          value,
          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w500, color: AppColors.textSecondary),
        ),
      ],
    );
  }
}
