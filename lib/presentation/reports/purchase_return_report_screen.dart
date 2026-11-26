import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/purchase_return_model.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../../shared/widgets/global_search_filter_bar.dart';
import '../invoices/purchase_return_screen.dart';
import '../providers/purchase_return_providers.dart';

class PurchaseReturnReportScreen extends ConsumerStatefulWidget {
  const PurchaseReturnReportScreen({super.key});

  @override
  ConsumerState<PurchaseReturnReportScreen> createState() => _PurchaseReturnReportScreenState();
}

class _PurchaseReturnReportScreenState extends ConsumerState<PurchaseReturnReportScreen> {
  String _search = '';
  DateTime? _fromDate;
  DateTime? _toDate;
  String _selectedVendor = 'All';

  @override
  Widget build(BuildContext context) {
    final filter = PurchaseReturnsFilter(
      search: _search.isNotEmpty ? _search : null,
      fromDate: _fromDate,
      toDate: _toDate,
      vendor: _selectedVendor != 'All' ? _selectedVendor : null,
    );
    final returnsAsync = ref.watch(purchaseReturnsListProvider(filter));

    return Scaffold(
      appBar: AppBar(
        title: const Text('Purchase Return Report'),
        actions: [
          returnsAsync.maybeWhen(
            data: (returns) => Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                IconButton(
                  icon: const Icon(Icons.print_rounded),
                  tooltip: 'Print Return Report (A4 PDF)',
                  onPressed: returns.isNotEmpty
                      ? () => PdfExportService.printPurchaseReturnReport(returns, _fromDate, _toDate)
                      : null,
                ),
                IconButton(
                  icon: const Icon(Icons.share_rounded, color: AppColors.accent),
                  tooltip: 'Share Return Report PDF',
                  onPressed: returns.isNotEmpty
                      ? () => PdfExportService.printPurchaseReturnReport(returns, _fromDate, _toDate, share: true)
                      : null,
                ),
              ],
            ),
            orElse: () => const SizedBox.shrink(),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: Colors.white,
        icon: const Icon(Icons.add_rounded),
        label: const Text('New Purchase Return'),
        onPressed: () {
          Navigator.push(context, MaterialPageRoute(builder: (_) => const PurchaseReturnScreen()));
        },
      ),
      body: AmbientBackground(
        child: Column(
          children: [
            // Unified Global Search & Date Filter Bar
            GlobalSearchFilterBar(
              hintText: 'Search Return #, Invoice #, Vendor, or Material...',
              initialSearch: _search,
              initialFromDate: _fromDate,
              initialToDate: _toDate,
              onSearchChanged: (val) => setState(() => _search = val.trim()),
              onApply: (search, from, to) {
                setState(() {
                  _search = search;
                  _fromDate = from;
                  _toDate = to;
                });
              },
              onClear: () {
                setState(() {
                  _search = '';
                  _fromDate = null;
                  _toDate = null;
                });
              },
            ),

            // Vendor Filter Chips (if multiple vendors)
            returnsAsync.maybeWhen(
              data: (returns) {
                final vendors = <String>[
                  'All',
                  ...returns.map((r) => r.vendor.trim()).where((v) => v.isNotEmpty).toSet().toList()..sort(),
                ];
                if (vendors.length <= 1) return const SizedBox.shrink();

                return SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: vendors.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, i) {
                      final v = vendors[i];
                      final isSelected = _selectedVendor == v;
                      return ChoiceChip(
                        label: Text(
                          v,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? AppColors.primaryLight : AppColors.textMuted,
                          ),
                        ),
                        selected: isSelected,
                        selectedColor: AppColors.primary.withValues(alpha: 0.25),
                        backgroundColor: AppColors.surface,
                        side: BorderSide(color: isSelected ? AppColors.primaryLight : AppColors.glassBorder),
                        onSelected: (_) => setState(() => _selectedVendor = v),
                      );
                    },
                  ),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),

            const SizedBox(height: 6),

            // Returns List & Summary
            Expanded(
              child: returnsAsync.when(
                loading: () => const LoadingSkeletonList(count: 5),
                error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
                data: (returns) {
                  if (returns.isEmpty) {
                    return const EmptyStateWidget(
                      title: 'No purchase returns found',
                      message: 'No purchase returns recorded for the selected search and date criteria.',
                    );
                  }

                  // Calculate summary tallies
                  double totalQty = 0.0;
                  double totalTaxable = 0.0;
                  double totalTax = 0.0;
                  double grandDebitValue = 0.0;

                  for (final r in returns) {
                    totalQty += r.totalReturnedQty;
                    totalTaxable += r.totalExclTax;
                    totalTax += (r.totalGst + r.totalIgst);
                    grandDebitValue += r.grandTotal;
                  }

                  return Column(
                    children: [
                      // KPI Summary Header
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
                        child: GlassCard(
                          padding: const EdgeInsets.all(12),
                          child: Row(
                            children: [
                              Expanded(
                                child: _buildKpiBox(
                                  'Returns',
                                  '${returns.length} memos',
                                  '${QuantityFormatter.formatClean(totalQty)} qty',
                                  AppColors.primaryLight,
                                ),
                              ),
                              Container(width: 1, height: 36, color: AppColors.glassBorder),
                              Expanded(
                                child: _buildKpiBox(
                                  'Taxable Value',
                                  '₹${QuantityFormatter.formatClean(totalTaxable)}',
                                  'Tax: ₹${QuantityFormatter.formatClean(totalTax)}',
                                  AppColors.textSecondary,
                                ),
                              ),
                              Container(width: 1, height: 36, color: AppColors.glassBorder),
                              Expanded(
                                child: _buildKpiBox(
                                  'Total Debit Value',
                                  '₹${QuantityFormatter.formatClean(grandDebitValue)}',
                                  'Refund total',
                                  AppColors.warning,
                                  isBold: true,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),

                      // Returns List
                      Expanded(
                        child: ListView.separated(
                          padding: const EdgeInsets.fromLTRB(16, 6, 16, 80),
                          itemCount: returns.length,
                          separatorBuilder: (_, __) => const SizedBox(height: 8),
                          itemBuilder: (context, i) {
                            final ret = returns[i];
                            return _PurchaseReturnCard(purchaseReturn: ret);
                          },
                        ),
                      ),
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildKpiBox(String label, String value, String subtitle, Color color, {bool isBold = false}) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            value,
            style: GoogleFonts.inter(
              fontSize: 13,
              fontWeight: isBold ? FontWeight.bold : FontWeight.w600,
              color: color,
            ),
          ),
        ),
        Text(subtitle, style: const TextStyle(fontSize: 9, color: AppColors.textMuted)),
      ],
    );
  }
}

class _PurchaseReturnCard extends StatefulWidget {
  final PurchaseReturnModel purchaseReturn;

  const _PurchaseReturnCard({required this.purchaseReturn});

  @override
  State<_PurchaseReturnCard> createState() => _PurchaseReturnCardState();
}

class _PurchaseReturnCardState extends State<_PurchaseReturnCard> {
  bool _isExpanded = false;

  @override
  Widget build(BuildContext context) {
    final ret = widget.purchaseReturn;

    return GlassCard(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header: Return #, Reason Badge, Debit Amount
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.assignment_return_rounded, size: 16, color: AppColors.warning),
                  const SizedBox(width: 6),
                  Text(
                    ret.returnNo,
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.warning),
                  ),
                ],
              ),
              Text(
                '-₹${QuantityFormatter.formatClean(ret.grandTotal)}',
                style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14, color: AppColors.warning),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // Vendor & Original Invoice Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  ret.vendor,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              Text(
                'Orig Inv #${ret.invoiceNo}',
                style: const TextStyle(fontSize: 11, color: AppColors.primaryLight, fontWeight: FontWeight.w500),
              ),
            ],
          ),
          const SizedBox(height: 2),

          // Date & Reason Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'Date: ${AppDateFormatter.format(ret.returnDate)} • ${ret.items.length} items (${QuantityFormatter.formatClean(ret.totalReturnedQty)} units)',
                style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 1.5),
                decoration: BoxDecoration(
                  color: AppColors.surface,
                  borderRadius: BorderRadius.circular(4),
                  border: Border.all(color: AppColors.glassBorder),
                ),
                child: Text(
                  ret.reason,
                  style: const TextStyle(fontSize: 9, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                ),
              ),
            ],
          ),

          if (ret.remarks.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text('Notes: ${ret.remarks}', style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontStyle: FontStyle.italic)),
          ],

          const Divider(height: 14),

          // Actions & Expand Toggle
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              InkWell(
                borderRadius: BorderRadius.circular(4),
                onTap: () => setState(() => _isExpanded = !_isExpanded),
                child: Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                        size: 16,
                        color: AppColors.textMuted,
                      ),
                      const SizedBox(width: 4),
                      Text(
                        _isExpanded ? 'Hide Items' : 'View Returned Materials (${ret.items.length})',
                        style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                      ),
                    ],
                  ),
                ),
              ),
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    icon: const Icon(Icons.print_rounded, size: 18, color: AppColors.primaryLight),
                    tooltip: 'Print Debit Note (A4 PDF)',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => PdfExportService.printPurchaseReturn(ret),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    icon: const Icon(Icons.share_rounded, size: 18, color: AppColors.accent),
                    tooltip: 'Share Debit Note PDF',
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => PdfExportService.printPurchaseReturn(ret, share: true),
                  ),
                ],
              ),
            ],
          ),

          // Expanded Materials Breakdown
          if (_isExpanded) ...[
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppColors.background.withValues(alpha: 0.6),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: AppColors.glassBorder),
              ),
              child: Column(
                children: ret.items.map((it) {
                  return Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Code: ${it.material} ${it.description.isNotEmpty ? '• ${it.description}' : ''}',
                                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: AppColors.textPrimary),
                              ),
                              Text(
                                'Qty: ${QuantityFormatter.formatClean(it.returnedQuantity)} ${it.unit} @ ₹${QuantityFormatter.formatClean(it.unitPrice)} | Tax: ₹${QuantityFormatter.formatClean(it.itemGstValue + it.itemIgstValue)}',
                                style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                              ),
                            ],
                          ),
                        ),
                        Text(
                          '₹${QuantityFormatter.formatClean(it.itemTotal)}',
                          style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 11, color: AppColors.warning),
                        ),
                      ],
                    ),
                  );
                }).toList(),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
