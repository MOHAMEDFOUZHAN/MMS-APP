import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/tea_production_yield_model.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../providers/tea_production_yield_providers.dart';

class TeaProductionYieldReportScreen extends ConsumerStatefulWidget {
  final bool isEmbedded;
  const TeaProductionYieldReportScreen({super.key, this.isEmbedded = false});

  @override
  ConsumerState<TeaProductionYieldReportScreen> createState() => _TeaProductionYieldReportScreenState();
}

class _TeaProductionYieldReportScreenState extends ConsumerState<TeaProductionYieldReportScreen> {
  final TextEditingController _lotSearchController = TextEditingController();

  @override
  void dispose() {
    _lotSearchController.dispose();
    super.dispose();
  }

  void _onSearchChanged(String val) {
    ref.read(teaYieldLotSearchProvider.notifier).state = val.trim();
  }

  Future<void> _pickDateRange() async {
    final currentFrom = ref.read(teaYieldFromDateProvider);
    final currentTo = ref.read(teaYieldToDateProvider);

    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime(2030, 12, 31),
      initialDateRange: (currentFrom != null && currentTo != null)
          ? DateTimeRange(start: currentFrom, end: currentTo)
          : null,
      builder: (context, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFF06B6D4),
            onPrimary: Colors.black,
            surface: Color(0xFF0F172A),
            onSurface: Colors.white,
          ),
        ),
        child: child!,
      ),
    );

    if (picked != null) {
      ref.read(teaYieldFromDateProvider.notifier).state = picked.start;
      ref.read(teaYieldToDateProvider.notifier).state = picked.end;
    }
  }

  void _clearDateRange() {
    ref.read(teaYieldFromDateProvider.notifier).state = null;
    ref.read(teaYieldToDateProvider.notifier).state = null;
  }

  @override
  Widget build(BuildContext context) {
    final yieldListAsync = ref.watch(teaProductionYieldListProvider);
    final kpis = ref.watch(teaProductionYieldKpisProvider);
    final fromDate = ref.watch(teaYieldFromDateProvider);
    final toDate = ref.watch(teaYieldToDateProvider);
    final statusFilter = ref.watch(teaYieldStatusFilterProvider);

    return Scaffold(
      backgroundColor: const Color(0xFF020617),
      appBar: widget.isEmbedded
          ? null
          : AppBar(
              backgroundColor: const Color(0xFF0B132B),
              elevation: 0,
              title: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Tea Production & Yield Reconciliation',
                    style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                  ),
                  Text(
                    'Lot FIFO Raw Material Consumption vs Storage Packets',
                    style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF94A3B8)),
                  ),
                ],
              ),
              actions: [
                yieldListAsync.maybeWhen(
                  data: (rows) => IconButton(
                    icon: const Icon(Icons.print_rounded, color: Color(0xFF06B6D4)),
                    tooltip: 'Print A4 Landscape PDF',
                    onPressed: rows.isEmpty
                        ? null
                        : () => PdfExportService.printTeaProductionYieldReport(
                              rows,
                              fromDate: fromDate,
                              toDate: toDate,
                              lotFilter: _lotSearchController.text.trim(),
                              share: false,
                            ),
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
                yieldListAsync.maybeWhen(
                  data: (rows) => IconButton(
                    icon: const Icon(Icons.share_rounded, color: Color(0xFF38BDF8)),
                    tooltip: 'Share Report PDF',
                    onPressed: rows.isEmpty
                        ? null
                        : () => PdfExportService.printTeaProductionYieldReport(
                              rows,
                              fromDate: fromDate,
                              toDate: toDate,
                              lotFilter: _lotSearchController.text.trim(),
                              share: true,
                            ),
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                  tooltip: 'Refresh',
                  onPressed: () => ref.invalidate(teaProductionYieldListProvider),
                ),
              ],
            ),
      body: AmbientBackground(
        child: RefreshIndicator(
          color: const Color(0xFF06B6D4),
          backgroundColor: const Color(0xFF0F172A),
          onRefresh: () async => ref.invalidate(teaProductionYieldListProvider),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // 1. FILTER & SEARCH BAR
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Top Row: Lot Search + Date Filter Button
                      Row(
                        children: [
                          Expanded(
                            child: TextField(
                              controller: _lotSearchController,
                              style: GoogleFonts.jetBrainsMono(color: Colors.white, fontSize: 13),
                              decoration: InputDecoration(
                                hintText: 'Search by Lot Number (e.g. 316, 309)...',
                                hintStyle: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF64748B)),
                                prefixIcon: const Icon(Icons.tag_rounded, size: 18, color: Color(0xFF06B6D4)),
                                suffixIcon: _lotSearchController.text.isNotEmpty
                                    ? IconButton(
                                        icon: const Icon(Icons.clear, size: 16, color: Colors.white54),
                                        onPressed: () {
                                          _lotSearchController.clear();
                                          _onSearchChanged('');
                                        },
                                      )
                                    : null,
                                filled: true,
                                fillColor: const Color(0xFF0F172A),
                                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                                border: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: Color(0xFF1E293B)),
                                ),
                                enabledBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: Color(0xFF1E293B)),
                                ),
                                focusedBorder: OutlineInputBorder(
                                  borderRadius: BorderRadius.circular(10),
                                  borderSide: const BorderSide(color: Color(0xFF06B6D4), width: 1.5),
                                ),
                              ),
                              onChanged: _onSearchChanged,
                            ),
                          ),
                          const SizedBox(width: 8),
                          InkWell(
                            onTap: _pickDateRange,
                            borderRadius: BorderRadius.circular(10),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                              decoration: BoxDecoration(
                                color: (fromDate != null && toDate != null)
                                    ? const Color(0xFF06B6D4).withValues(alpha: 0.15)
                                    : const Color(0xFF0F172A),
                                borderRadius: BorderRadius.circular(10),
                                border: Border.all(
                                  color: (fromDate != null && toDate != null)
                                      ? const Color(0xFF06B6D4)
                                      : const Color(0xFF1E293B),
                                ),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    Icons.calendar_month_rounded,
                                    size: 16,
                                    color: (fromDate != null && toDate != null)
                                        ? const Color(0xFF06B6D4)
                                        : const Color(0xFF94A3B8),
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    (fromDate != null && toDate != null)
                                        ? '${AppDateFormatter.format(fromDate)} - ${AppDateFormatter.format(toDate)}'
                                        : 'Date Filter',
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: (fromDate != null && toDate != null)
                                          ? const Color(0xFF06B6D4)
                                          : const Color(0xFFCBD5E1),
                                    ),
                                  ),
                                  if (fromDate != null && toDate != null) ...[
                                    const SizedBox(width: 4),
                                    GestureDetector(
                                      onTap: _clearDateRange,
                                      child: const Icon(Icons.close, size: 14, color: Color(0xFF06B6D4)),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 10),

                      // Status Filter Chips
                      SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            _buildFilterChip('ALL', 'All Lots (${kpis.totalLots})', statusFilter),
                            const SizedBox(width: 6),
                            _buildFilterChip('RECONCILED', 'Reconciled', statusFilter),
                            const SizedBox(width: 6),
                            _buildFilterChip('PENDING_PACKAGING', 'Pending Packaging', statusFilter),
                            const SizedBox(width: 6),
                            _buildFilterChip('HIGH_LOSS', 'High Loss (<90%)', statusFilter),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),

              // 2. KPI SUMMARY DASHBOARD
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                  child: Container(
                    padding: const EdgeInsets.all(14),
                    decoration: BoxDecoration(
                      color: const Color(0xFF0B132B),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(color: const Color(0xFF1E293B)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          mainAxisAlignment: MainAxisAlignment.spaceBetween,
                          children: [
                            Text(
                              'PRODUCTION SUMMARY & YIELD',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                letterSpacing: 0.8,
                                color: const Color(0xFF06B6D4),
                              ),
                            ),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF06B6D4).withValues(alpha: 0.15),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${kpis.totalLots} Active Lots',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 10,
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFF06B6D4),
                                ),
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            _buildKpiCard('RAW INPUT', '${QuantityFormatter.formatClean(kpis.totalInputKg)} KG', const Color(0xFFF59E0B), Icons.inventory_2_outlined),
                            const SizedBox(width: 8),
                            _buildKpiCard('PACKETS', '${QuantityFormatter.formatClean(kpis.totalOutputPackets)} PKT', const Color(0xFF38BDF8), Icons.layers_outlined),
                            const SizedBox(width: 8),
                            _buildKpiCard('OUTPUT WT', '${QuantityFormatter.formatClean(kpis.totalOutputKg)} KG', const Color(0xFF10B981), Icons.scale_rounded),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Row(
                          children: [
                            _buildKpiCard('PROCESS LOSS', '${QuantityFormatter.formatClean(kpis.totalVarianceKg)} KG', const Color(0xFFEF4444), Icons.trending_down_rounded),
                            const SizedBox(width: 8),
                            _buildKpiCard('OVERALL YIELD', '${kpis.averageYieldPercentage.toStringAsFixed(1)}%', const Color(0xFF06B6D4), Icons.percent_rounded),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),

              // 3. LOT RECONCILIATION LIST
              yieldListAsync.when(
                loading: () => const SliverFillRemaining(
                  child: Center(
                    child: CircularProgressIndicator(color: Color(0xFF06B6D4)),
                  ),
                ),
                error: (err, stack) => SliverFillRemaining(
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          const Icon(Icons.error_outline_rounded, color: AppColors.danger, size: 40),
                          const SizedBox(height: 12),
                          Text('Failed to load yield report', style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white)),
                          const SizedBox(height: 6),
                          Text(err.toString(), textAlign: TextAlign.center, style: GoogleFonts.inter(fontSize: 12, color: AppColors.textMuted)),
                          const SizedBox(height: 16),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF06B6D4)),
                            icon: const Icon(Icons.refresh_rounded, size: 16),
                            label: const Text('Try Again'),
                            onPressed: () => ref.invalidate(teaProductionYieldListProvider),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                data: (rows) {
                  if (rows.isEmpty) {
                    return const SliverFillRemaining(
                      child: EmptyStateWidget(
                        title: 'No Production Lots Found',
                        message: 'No tea consumption or storage batch records match the selected filters.',
                        icon: Icons.fact_check_outlined,
                      ),
                    );
                  }

                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final row = rows[index];
                          return _LotYieldCard(row: row);
                        },
                        childCount: rows.length,
                      ),
                    ),
                  );
                },
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildFilterChip(String value, String label, String currentVal) {
    final isSelected = currentVal == value;
    return InkWell(
      onTap: () => ref.read(teaYieldStatusFilterProvider.notifier).state = value,
      borderRadius: BorderRadius.circular(20),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? const Color(0xFF06B6D4) : const Color(0xFF0F172A),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: isSelected ? const Color(0xFF06B6D4) : const Color(0xFF1E293B),
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? Colors.black : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }

  Widget _buildKpiCard(String label, String value, Color color, IconData icon) {
    return Expanded(
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
        decoration: BoxDecoration(
          color: const Color(0xFF020617),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, size: 13, color: color),
                const SizedBox(width: 4),
                Expanded(
                  child: Text(
                    label,
                    style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.bold, color: const Color(0xFF64748B)),
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              value,
              style: GoogleFonts.jetBrainsMono(
                fontSize: 13,
                fontWeight: FontWeight.bold,
                color: color,
              ),
              overflow: TextOverflow.ellipsis,
            ),
          ],
        ),
      ),
    );
  }
}

class _LotYieldCard extends StatefulWidget {
  final TeaProductionYieldModel row;
  const _LotYieldCard({required this.row});

  @override
  State<_LotYieldCard> createState() => _LotYieldCardState();
}

class _LotYieldCardState extends State<_LotYieldCard> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) {
    final row = widget.row;

    Color statusColor;
    Color statusBg;
    if (row.isReconciled) {
      statusColor = const Color(0xFF10B981);
      statusBg = const Color(0xFF10B981).withValues(alpha: 0.15);
    } else if (row.isPendingPackaging) {
      statusColor = const Color(0xFFF59E0B);
      statusBg = const Color(0xFFF59E0B).withValues(alpha: 0.15);
    } else if (row.isHighLoss) {
      statusColor = const Color(0xFFEF4444);
      statusBg = const Color(0xFFEF4444).withValues(alpha: 0.15);
    } else {
      statusColor = const Color(0xFF38BDF8);
      statusBg = const Color(0xFF38BDF8).withValues(alpha: 0.15);
    }

    final dateStr = row.productionDate != null ? AppDateFormatter.format(row.productionDate!) : 'Date N/A';
    final shiftsStr = row.shifts.isNotEmpty ? row.shifts.join(' • ') : 'Day Shift';

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0B132B),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // 1. CARD HEADER: Lot No + Date + Status Badge
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 10),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                      decoration: BoxDecoration(
                        color: const Color(0xFF06B6D4).withValues(alpha: 0.15),
                        borderRadius: BorderRadius.circular(8),
                        border: Border.all(color: const Color(0xFF06B6D4), width: 1.2),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.tag_rounded, size: 14, color: Color(0xFF06B6D4)),
                          const SizedBox(width: 4),
                          Text(
                            'LOT ${row.lotNo}',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 13,
                              fontWeight: FontWeight.w900,
                              color: const Color(0xFF06B6D4),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 10),
                    Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          dateStr,
                          style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                        Text(
                          shiftsStr,
                          style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(
                    color: statusBg,
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: statusColor.withValues(alpha: 0.5)),
                  ),
                  child: Text(
                    row.displayStatus.toUpperCase(),
                    style: GoogleFonts.inter(
                      fontSize: 10,
                      fontWeight: FontWeight.bold,
                      color: statusColor,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const Divider(height: 1, color: Color(0xFF1E293B)),

          // 2. YIELD COMPARISON BODY: Input KG vs Output Packets/KG
          Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Row(
              children: [
                // INPUT SIDE
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF020617),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.inventory_2_outlined, size: 12, color: Color(0xFFF59E0B)),
                            const SizedBox(width: 4),
                            Text('RAW CONSUMED', style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.bold, color: const Color(0xFFF59E0B))),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${QuantityFormatter.formatClean(row.totalInputKg)} KG',
                          style: GoogleFonts.jetBrainsMono(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.white),
                        ),
                        Text(
                          '${row.consumedItems.length} raw ingredients',
                          style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF64748B)),
                        ),
                      ],
                    ),
                  ),
                ),

                // ARROW & YIELD GAUGE
                Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Column(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        decoration: BoxDecoration(
                          color: statusColor.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(color: statusColor),
                        ),
                        child: Text(
                          '${row.yieldPercentage.toStringAsFixed(1)}%',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 12,
                            fontWeight: FontWeight.w900,
                            color: statusColor,
                          ),
                        ),
                      ),
                      const SizedBox(height: 2),
                      const Icon(Icons.arrow_forward_rounded, size: 14, color: Color(0xFF64748B)),
                      Text(
                        row.varianceKg >= 0
                            ? '−${QuantityFormatter.formatClean(row.varianceKg)} KG'
                            : '+${QuantityFormatter.formatClean(row.varianceKg.abs())} KG',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          color: row.varianceKg > 0 ? const Color(0xFFEF4444) : const Color(0xFF10B981),
                        ),
                      ),
                    ],
                  ),
                ),

                // OUTPUT SIDE
                Expanded(
                  child: Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: const Color(0xFF020617),
                      borderRadius: BorderRadius.circular(10),
                      border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            const Icon(Icons.layers_rounded, size: 12, color: Color(0xFF10B981)),
                            const SizedBox(width: 4),
                            Text('STORAGE OUTPUT', style: GoogleFonts.inter(fontSize: 9.5, fontWeight: FontWeight.bold, color: const Color(0xFF10B981))),
                          ],
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${QuantityFormatter.formatClean(row.totalOutputKg)} KG',
                          style: GoogleFonts.jetBrainsMono(fontSize: 14, fontWeight: FontWeight.w900, color: Colors.white),
                        ),
                        Text(
                          '${QuantityFormatter.formatClean(row.totalOutputPackets)} packets stored',
                          style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF10B981)),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),

          // 3. EXPANDABLE BREAKDOWN SECTION
          InkWell(
            onTap: () => setState(() => _expanded = !_expanded),
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
              decoration: const BoxDecoration(
                color: Color(0xFF020617),
                borderRadius: BorderRadius.vertical(bottom: Radius.circular(14)),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Text(
                    _expanded ? 'Hide Lot Breakdown' : 'View Raw Ingredients & Storage Batches',
                    style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.w600, color: const Color(0xFF06B6D4)),
                  ),
                  Icon(
                    _expanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                    size: 18,
                    color: const Color(0xFF06B6D4),
                  ),
                ],
              ),
            ),
          ),

          if (_expanded) ...[
            Container(
              padding: const EdgeInsets.all(14),
              color: const Color(0xFF020617),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Consumed Ingredients List
                  Text(
                    'CONSUMED RAW MATERIALS (INPUT):',
                    style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.bold, color: const Color(0xFFF59E0B)),
                  ),
                  const SizedBox(height: 6),
                  if (row.consumedItems.isEmpty)
                    Text('No raw consumption entries recorded for this lot.', style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)))
                  else
                    ...row.consumedItems.map((c) => Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF1E293B)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${c.materialCode} — ${c.description}',
                                  style: GoogleFonts.inter(fontSize: 11, color: Colors.white70),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '${QuantityFormatter.formatClean(c.consumedQty)} ${c.unit} (${c.shift})',
                                style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFFF59E0B)),
                              ),
                            ],
                          ),
                        )),

                  const SizedBox(height: 12),

                  // Stored Batches List
                  Text(
                    'FINISHED PACKETS SENT TO STORAGE (OUTPUT):',
                    style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.bold, color: const Color(0xFF10B981)),
                  ),
                  const SizedBox(height: 6),
                  if (row.storageBatches.isEmpty)
                    Text('Pending packaging. No storage batches recorded for this lot yet.', style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)))
                  else
                    ...row.storageBatches.map((b) => Container(
                          margin: const EdgeInsets.only(bottom: 4),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                          decoration: BoxDecoration(
                            color: const Color(0xFF0F172A),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF1E293B)),
                          ),
                          child: Row(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  '${b.description} (${b.uom})',
                                  style: GoogleFonts.inter(fontSize: 11, color: Colors.white70),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Text(
                                '${QuantityFormatter.formatClean(b.receivedQuantity)} pkts = ${QuantityFormatter.formatClean(b.totalWeightKg)} KG',
                                style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF10B981)),
                              ),
                            ],
                          ),
                        )),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
