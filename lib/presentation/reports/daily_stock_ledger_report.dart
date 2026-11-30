import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/report_models.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../../shared/widgets/search_bar_widget.dart';
import '../providers/app_providers.dart';

class DailyStockLedgerReport extends ConsumerStatefulWidget {
  final bool isEmbedded;
  const DailyStockLedgerReport({super.key, this.isEmbedded = false});

  @override
  ConsumerState<DailyStockLedgerReport> createState() => _DailyStockLedgerReportState();
}

class _DailyStockLedgerReportState extends ConsumerState<DailyStockLedgerReport> {
  DateTime _selectedDate = DateTime.now();
  String _search = '';
  String _selectedCategory = 'All';

  @override
  Widget build(BuildContext context) {
    final ledgerAsync = ref.watch(dailyLedgerReportProvider(_selectedDate));

    return Scaffold(
      appBar: widget.isEmbedded
          ? null
          : AppBar(
              title: const Text('Daily Stock Report'),
              actions: [
                // All Inward on this date action button
                IconButton(
                  icon: const Icon(Icons.receipt_long_rounded, color: AppColors.primaryLight),
                  tooltip: 'View All Inward on Date',
                  onPressed: () => _showAllDayInwards(context, _selectedDate),
                ),
                ledgerAsync.maybeWhen(
                  data: (rows) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.print_rounded),
                        tooltip: 'Export & Print PDF',
                        onPressed: () => PdfExportService.printDailyLedger(rows, _selectedDate),
                      ),
                      IconButton(
                        icon: const Icon(Icons.share_rounded, color: AppColors.accent),
                        tooltip: 'Share Daily Stock Report PDF',
                        onPressed: () => PdfExportService.printDailyLedger(rows, _selectedDate, share: true),
                      ),
                    ],
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
              ],
            ),
      body: AmbientBackground(
        child: Column(
          children: [
            if (widget.isEmbedded)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                decoration: const BoxDecoration(
                  color: Color(0xFF0F172A),
                  border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
                ),
                child: Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(6),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.calendar_view_day_rounded, color: Color(0xFF06B6D4), size: 18),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Daily Stock Report',
                            style: GoogleFonts.inter(
                              fontSize: 15,
                              fontWeight: FontWeight.bold,
                              color: Colors.white,
                            ),
                          ),
                          Text(
                            'Closing balances, daily inward, and consumption ledger',
                            style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF94A3B8)),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.receipt_long_rounded, color: AppColors.primaryLight, size: 20),
                      tooltip: 'View All Inward on Date',
                      onPressed: () => _showAllDayInwards(context, _selectedDate),
                    ),
                    ledgerAsync.maybeWhen(
                      data: (rows) => Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(
                            icon: const Icon(Icons.print_rounded, size: 20),
                            tooltip: 'Export & Print PDF',
                            onPressed: () => PdfExportService.printDailyLedger(rows, _selectedDate),
                          ),
                          IconButton(
                            icon: const Icon(Icons.share_rounded, color: AppColors.accent, size: 20),
                            tooltip: 'Share Daily Stock Report PDF',
                            onPressed: () => PdfExportService.printDailyLedger(rows, _selectedDate, share: true),
                          ),
                        ],
                      ),
                      orElse: () => const SizedBox.shrink(),
                    ),
                  ],
                ),
              ),
            // Date Picker Banner
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(
                color: const Color(0xB30F172A),
                border: Border(bottom: BorderSide(color: AppColors.glassBorder)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Expanded(
                    child: InkWell(
                      borderRadius: BorderRadius.circular(8),
                      onTap: () => _pickDate(context),
                      child: Row(
                        children: [
                          const Icon(Icons.calendar_today_rounded, size: 16, color: AppColors.primaryLight),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Report Date: ${QuantityFormatter.formatDate(_selectedDate)}',
                                  style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.textPrimary),
                                  maxLines: 1,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                const Text(
                                  'Tap inward on any item to view invoices',
                                  style: TextStyle(fontSize: 10, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  OutlinedButton.icon(
                    icon: const Icon(Icons.edit_calendar_rounded, size: 14),
                    label: const Text('Change Date'),
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                      minimumSize: const Size(40, 36),
                    ),
                    onPressed: () => _pickDate(context),
                  ),
                ],
              ),
            ),

            // Search Bar & Filter Options
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 8),
              child: SearchBarWidget(
                hintText: 'Search by code, name, or category...',
                onChanged: (val) => setState(() => _search = val.toLowerCase().trim()),
              ),
            ),

            // Category Filter Chips Row
            ledgerAsync.maybeWhen(
              data: (rows) {
                final categories = <String>[
                  'All',
                  ...rows
                      .map((r) => r.category.trim())
                      .where((c) => c.isNotEmpty)
                      .toSet()
                      .toList()
                    ..sort()
                ];

                if (categories.length <= 1) return const SizedBox.shrink();

                return SizedBox(
                  height: 36,
                  child: ListView.separated(
                    scrollDirection: Axis.horizontal,
                    padding: const EdgeInsets.symmetric(horizontal: 16),
                    itemCount: categories.length,
                    separatorBuilder: (_, __) => const SizedBox(width: 6),
                    itemBuilder: (context, idx) {
                      final cat = categories[idx];
                      final isSelected = _selectedCategory == cat;
                      return ChoiceChip(
                        label: Text(
                          cat,
                          style: TextStyle(
                            fontSize: 11,
                            fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                            color: isSelected ? AppColors.primaryLight : AppColors.textMuted,
                          ),
                        ),
                        selected: isSelected,
                        selectedColor: AppColors.primary.withValues(alpha: 0.25),
                        backgroundColor: AppColors.surface,
                        side: BorderSide(
                          color: isSelected ? AppColors.primaryLight : AppColors.glassBorder,
                        ),
                        onSelected: (_) => setState(() => _selectedCategory = cat),
                      );
                    },
                  ),
                );
              },
              orElse: () => const SizedBox.shrink(),
            ),

            const SizedBox(height: 6),

            // Ledger List
            Expanded(
              child: ledgerAsync.when(
                loading: () => const LoadingSkeletonList(count: 6),
                error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
                data: (rows) {
                  final filtered = rows.where((r) {
                    if (_selectedCategory != 'All') {
                      if (r.category.toLowerCase() != _selectedCategory.toLowerCase()) {
                        return false;
                      }
                    }
                    if (_search.isNotEmpty) {
                      final matchCode = r.materialCode.toLowerCase().contains(_search);
                      final matchDesc = r.description.toLowerCase().contains(_search);
                      final matchCat = r.category.toLowerCase().contains(_search);
                      if (!matchCode && !matchDesc && !matchCat) return false;
                    }
                    return true;
                  }).toList();

                  if (filtered.isEmpty) {
                    return const EmptyStateWidget(
                      title: 'No matching stock items',
                      message: 'Try changing your search term, category, or date filter.',
                    );
                  }

                  return ListView.separated(
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: filtered.length,
                    separatorBuilder: (_, __) => const SizedBox(height: 8),
                    itemBuilder: (context, i) {
                      final row = filtered[i];
                      return GlassCard(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            // Header Row: Code, Category badge, UOM
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(
                                      row.materialCode,
                                      style: GoogleFonts.inter(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 14,
                                        color: AppColors.primaryLight,
                                      ),
                                    ),
                                    const SizedBox(width: 8),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.surface,
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: AppColors.glassBorder),
                                      ),
                                      child: Text(
                                        row.category.toUpperCase(),
                                        style: const TextStyle(
                                          fontSize: 9,
                                          fontWeight: FontWeight.w600,
                                          color: AppColors.accent,
                                          letterSpacing: 0.5,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                                Text(
                                  'UOM: ${row.unit}',
                                  style: const TextStyle(fontSize: 10, color: AppColors.textMuted),
                                ),
                              ],
                            ),
                            const SizedBox(height: 4),
                            // Material Description
                            Text(
                              row.description,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                            ),
                            const Divider(height: 14),
                            // Metric row: Opening, Inward (Tappable), Outward, Returns, Closing
                            LayoutBuilder(
                              builder: (context, constraints) {
                                final isNarrow = constraints.maxWidth < 460;
                                if (isNarrow) {
                                  return Column(
                                    children: [
                                      Row(
                                        children: [
                                          Expanded(child: _buildMetric('Opening', row.openingStock, row.unit, AppColors.textSecondary)),
                                          Expanded(
                                            child: _buildInwardMetric(
                                              context,
                                              row,
                                              _selectedDate,
                                            ),
                                          ),
                                          Expanded(child: _buildMetric('Outward', row.transferOut, row.unit, AppColors.warning)),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Row(
                                        children: [
                                          Expanded(child: _buildMetric('Returns', row.returnIn, row.unit, AppColors.accent)),
                                          Expanded(child: _buildMetric('Closing', row.closingStock, row.unit, AppColors.primaryLight, isBold: true)),
                                        ],
                                      ),
                                    ],
                                  );
                                }
                                return Row(
                                  children: [
                                    Expanded(child: _buildMetric('Opening', row.openingStock, row.unit, AppColors.textSecondary)),
                                    Expanded(
                                      child: _buildInwardMetric(
                                        context,
                                        row,
                                        _selectedDate,
                                      ),
                                    ),
                                    Expanded(child: _buildMetric('Outward', row.transferOut, row.unit, AppColors.warning)),
                                    Expanded(child: _buildMetric('Returns', row.returnIn, row.unit, AppColors.accent)),
                                    Expanded(child: _buildMetric('Closing', row.closingStock, row.unit, AppColors.primaryLight, isBold: true)),
                                  ],
                                );
                              },
                            ),
                          ],
                        ),
                      );
                    },
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _pickDate(BuildContext context) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _selectedDate,
      firstDate: DateTime(2020),
      lastDate: DateTime(2030),
    );
    if (picked != null) {
      setState(() => _selectedDate = picked);
    }
  }

  Widget _buildMetric(String label, double val, String unit, Color color, {bool isBold = false}) {
    return Column(
      children: [
        Text(label, style: const TextStyle(fontSize: 9, color: AppColors.textMuted)),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            QuantityFormatter.formatClean(val),
            style: TextStyle(
              fontSize: 12,
              fontWeight: isBold ? FontWeight.w900 : FontWeight.w600,
              color: color,
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildInwardMetric(BuildContext context, DailyLedgerRow row, DateTime date) {
    final hasInward = row.purchased > 0;
    return InkWell(
      borderRadius: BorderRadius.circular(6),
      onTap: () => _showMaterialInwardSheet(context, row, date),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 2, horizontal: 4),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(6),
          color: hasInward ? AppColors.success.withValues(alpha: 0.12) : Colors.transparent,
          border: hasInward ? Border.all(color: AppColors.success.withValues(alpha: 0.35), width: 0.8) : null,
        ),
        child: Column(
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text('Inward', style: TextStyle(fontSize: 9, color: AppColors.textMuted)),
                if (hasInward) ...[
                  const SizedBox(width: 2),
                  const Icon(Icons.info_outline_rounded, size: 10, color: AppColors.success),
                ],
              ],
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                QuantityFormatter.formatClean(row.purchased),
                style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _showMaterialInwardSheet(BuildContext context, DailyLedgerRow row, DateTime date) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _MaterialInwardModalSheet(row: row, date: date),
    );
  }

  void _showAllDayInwards(BuildContext context, DateTime date) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => _AllDayInwardsModalSheet(date: date),
    );
  }
}

/// Bottom Sheet showing inward invoice details for a specific material on a selected date
class _MaterialInwardModalSheet extends ConsumerWidget {
  final DailyLedgerRow row;
  final DateTime date;

  const _MaterialInwardModalSheet({required this.row, required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inwardAsync = ref.watch(dailyInwardDetailsProvider((date: date, code: row.materialCode)));
    final dateStr = QuantityFormatter.formatDate(date);

    return DraggableScrollableSheet(
      initialChildSize: 0.65,
      minChildSize: 0.35,
      maxChildSize: 0.92,
      builder: (context, scrollController) {
        return Container(
          decoration: BoxDecoration(
            color: AppColors.background,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(20)),
            border: Border.all(color: AppColors.glassBorder),
          ),
          child: Column(
            children: [
              // Drag handle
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

              // Title Header
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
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
                                row.materialCode,
                                style: GoogleFonts.inter(
                                  fontWeight: FontWeight.bold,
                                  fontSize: 15,
                                  color: AppColors.primaryLight,
                                ),
                              ),
                              const SizedBox(width: 8),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: AppColors.surface,
                                  borderRadius: BorderRadius.circular(4),
                                  border: Border.all(color: AppColors.glassBorder),
                                ),
                                child: Text(
                                  row.category.toUpperCase(),
                                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: AppColors.accent),
                                ),
                              ),
                            ],
                          ),
                          const SizedBox(height: 2),
                          Text(
                            row.description,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                          ),
                          Text(
                            'Date: $dateStr',
                            style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),

              // Total Inward Summary Badge
              Container(
                margin: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: AppColors.success.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: AppColors.success.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    const Row(
                      children: [
                        Icon(Icons.download_rounded, color: AppColors.success, size: 18),
                        SizedBox(width: 8),
                        Text(
                          'Total Inward on this Date:',
                          style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.textPrimary),
                        ),
                      ],
                    ),
                    Text(
                      '+${QuantityFormatter.formatClean(row.purchased)} ${row.unit}',
                      style: GoogleFonts.inter(
                        fontSize: 14,
                        fontWeight: FontWeight.bold,
                        color: AppColors.success,
                      ),
                    ),
                  ],
                ),
              ),

              const Divider(height: 12),

              // Invoice items list
              Expanded(
                child: inwardAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(
                    child: Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text('Error loading invoices: $e', style: const TextStyle(color: AppColors.danger)),
                    ),
                  ),
                  data: (items) {
                    if (items.isEmpty) {
                      return const Center(
                        child: EmptyStateWidget(
                          title: 'No inward records found',
                          message: 'There were no purchase invoices recorded for this material on this date.',
                        ),
                      );
                    }

                    return ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        final lineTotal = item.quantity * item.unitPrice;
                        return GlassCard(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              // Row 1: Invoice number & Qty
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      const Icon(Icons.receipt_rounded, size: 14, color: AppColors.primaryLight),
                                      const SizedBox(width: 6),
                                      Text(
                                        'Invoice #${item.invoiceNo}',
                                        style: GoogleFonts.inter(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 13,
                                          color: AppColors.textPrimary,
                                        ),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '+${QuantityFormatter.formatClean(item.quantity)} ${item.unit}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 13,
                                      color: AppColors.success,
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              // Vendor
                              Row(
                                children: [
                                  const Icon(Icons.storefront_rounded, size: 13, color: AppColors.textMuted),
                                  const SizedBox(width: 6),
                                  Expanded(
                                    child: Text(
                                      item.vendor.isNotEmpty ? item.vendor : 'Unknown Vendor',
                                      style: const TextStyle(
                                        fontSize: 12,
                                        color: AppColors.textSecondary,
                                        fontWeight: FontWeight.w500,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 6),
                              // Price and Lot row
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    item.unitPrice > 0
                                        ? 'Rate: ₹${QuantityFormatter.formatClean(item.unitPrice)} | Total: ₹${QuantityFormatter.formatClean(lineTotal)}'
                                        : 'Rate: Not specified',
                                    style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                  ),
                                  if (item.lotNo.isNotEmpty)
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                      decoration: BoxDecoration(
                                        color: AppColors.accent.withValues(alpha: 0.15),
                                        borderRadius: BorderRadius.circular(4),
                                        border: Border.all(color: AppColors.accent.withValues(alpha: 0.3)),
                                      ),
                                      child: Text(
                                        'Lot #${item.lotNo}',
                                        style: const TextStyle(fontSize: 10, color: AppColors.accent, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                ],
                              ),
                              if (item.batchNo.isNotEmpty || item.remarks.isNotEmpty) ...[
                                const SizedBox(height: 4),
                                Row(
                                  children: [
                                    if (item.batchNo.isNotEmpty)
                                      Text('Batch: ${item.batchNo}  ', style: const TextStyle(fontSize: 10, color: AppColors.textMuted)),
                                    if (item.remarks.isNotEmpty)
                                      Expanded(
                                        child: Text(
                                          'Remarks: ${item.remarks}',
                                          style: const TextStyle(fontSize: 10, color: AppColors.textMuted, fontStyle: FontStyle.italic),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Bottom sheet showing all inward purchases across the entire warehouse on a selected date
class _AllDayInwardsModalSheet extends ConsumerWidget {
  final DateTime date;

  const _AllDayInwardsModalSheet({required this.date});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final inwardAsync = ref.watch(dailyInwardDetailsProvider((date: date, code: null)));
    final dateStr = QuantityFormatter.formatDate(date);

    return DraggableScrollableSheet(
      initialChildSize: 0.75,
      minChildSize: 0.4,
      maxChildSize: 0.95,
      builder: (context, scrollController) {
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
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Daily Inward Summary',
                          style: GoogleFonts.inter(
                            fontWeight: FontWeight.bold,
                            fontSize: 16,
                            color: AppColors.primaryLight,
                          ),
                        ),
                        Text('All purchases on $dateStr', style: const TextStyle(fontSize: 11, color: AppColors.textMuted)),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: AppColors.textMuted),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                  ],
                ),
              ),
              const Divider(height: 12),
              Expanded(
                child: inwardAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('Error: $e', style: const TextStyle(color: AppColors.danger))),
                  data: (items) {
                    if (items.isEmpty) {
                      return const Center(
                        child: EmptyStateWidget(
                          title: 'No inward records on this date',
                          message: 'There were no invoices recorded on this date.',
                        ),
                      );
                    }

                    return ListView.separated(
                      controller: scrollController,
                      padding: const EdgeInsets.fromLTRB(16, 4, 16, 20),
                      itemCount: items.length,
                      separatorBuilder: (_, __) => const SizedBox(height: 8),
                      itemBuilder: (context, i) {
                        final item = items[i];
                        return GlassCard(
                          padding: const EdgeInsets.all(12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Row(
                                    children: [
                                      Text(
                                        'Code: ${item.materialCode}',
                                        style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.primaryLight),
                                      ),
                                      const SizedBox(width: 8),
                                      Text(
                                        'Inv #${item.invoiceNo}',
                                        style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
                                      ),
                                    ],
                                  ),
                                  Text(
                                    '+${QuantityFormatter.formatClean(item.quantity)} ${item.unit}',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: AppColors.success),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                item.vendor,
                                style: const TextStyle(fontSize: 12, color: AppColors.textSecondary, fontWeight: FontWeight.w500),
                              ),
                              if (item.lotNo.isNotEmpty || item.unitPrice > 0) ...[
                                const SizedBox(height: 4),
                                Row(
                                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                  children: [
                                    if (item.unitPrice > 0)
                                      Text('Rate: ₹${QuantityFormatter.formatClean(item.unitPrice)}', style: const TextStyle(fontSize: 10, color: AppColors.textMuted))
                                    else
                                      const SizedBox.shrink(),
                                    if (item.lotNo.isNotEmpty)
                                      Text('Lot #${item.lotNo}', style: const TextStyle(fontSize: 10, color: AppColors.accent, fontWeight: FontWeight.bold)),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
