import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/services/pdf_export_service.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/tea_consumption_model.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../../shared/widgets/search_bar_widget.dart';
import '../providers/tea_consumption_providers.dart';

class TeaForDriversReportScreen extends ConsumerStatefulWidget {
  final bool isEmbedded;
  const TeaForDriversReportScreen({super.key, this.isEmbedded = false});

  @override
  ConsumerState<TeaForDriversReportScreen> createState() => _TeaForDriversReportScreenState();
}

class _TeaForDriversReportScreenState extends ConsumerState<TeaForDriversReportScreen> {
  DateTime? _fromDate;
  DateTime? _toDate;
  String _search = '';
  String _selectedPeriod = 'All Time';

  void _applyPeriod(String period) {
    final now = DateTime.now();
    setState(() {
      _selectedPeriod = period;
      switch (period) {
        case 'Today':
          _fromDate = DateTime(now.year, now.month, now.day);
          _toDate = DateTime(now.year, now.month, now.day, 23, 59, 59);
          break;
        case 'Last 7 Days':
          _fromDate = now.subtract(const Duration(days: 7));
          _toDate = now;
          break;
        case 'This Month':
          _fromDate = DateTime(now.year, now.month, 1);
          _toDate = now;
          break;
        case 'All Time':
        default:
          _fromDate = null;
          _toDate = null;
          break;
      }
    });
  }

  Future<void> _pickCustomRange() async {
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025, 1, 1),
      lastDate: DateTime(2030, 12, 31),
      initialDateRange: (_fromDate != null && _toDate != null)
          ? DateTimeRange(start: _fromDate!, end: _toDate!)
          : null,
      builder: (context, child) => Theme(
        data: ThemeData.dark().copyWith(
          colorScheme: const ColorScheme.dark(
            primary: Color(0xFFF59E0B),
            onPrimary: Colors.black,
            surface: Color(0xFF0F172A),
            onSurface: Colors.white,
          ),
        ),
        child: child!,
      ),
    );

    if (picked != null) {
      setState(() {
        _selectedPeriod = 'Custom';
        _fromDate = picked.start;
        _toDate = DateTime(picked.end.year, picked.end.month, picked.end.day, 23, 59, 59);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final filter = DriverTeaFilter(
      fromDate: _fromDate,
      toDate: _toDate,
      search: _search.isNotEmpty ? _search : null,
    );

    final reportAsync = ref.watch(driverTeaReportProvider(filter));

    return Scaffold(
      backgroundColor: const Color(0xFF0B0F19),
      appBar: widget.isEmbedded
          ? null
          : AppBar(
              backgroundColor: const Color(0xFF111827),
              title: Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(7),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.local_shipping_rounded, color: Color(0xFFF59E0B), size: 18),
                  ),
                  const SizedBox(width: 10),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Tea for Drivers',
                        style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                      Text(
                        'Free CTC Tea given to transport drivers',
                        style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                ],
              ),
              actions: [
                reportAsync.maybeWhen(
                  data: (rows) => Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      IconButton(
                        icon: const Icon(Icons.print_rounded, color: Color(0xFFF59E0B)),
                        tooltip: 'Print Report (A4 PDF)',
                        onPressed: rows.isEmpty
                            ? null
                            : () => PdfExportService.printTeaForDriversReport(
                                  rows,
                                  fromDate: _fromDate,
                                  toDate: _toDate,
                                  share: false,
                                ),
                      ),
                      IconButton(
                        icon: const Icon(Icons.share_rounded, color: Color(0xFF38BDF8)),
                        tooltip: 'Share Report PDF',
                        onPressed: rows.isEmpty
                            ? null
                            : () => PdfExportService.printTeaForDriversReport(
                                  rows,
                                  fromDate: _fromDate,
                                  toDate: _toDate,
                                  share: true,
                                ),
                      ),
                    ],
                  ),
                  orElse: () => const SizedBox.shrink(),
                ),
                IconButton(
                  icon: const Icon(Icons.refresh_rounded, color: Colors.white70),
                  tooltip: 'Refresh',
                  onPressed: () => ref.invalidate(driverTeaReportProvider),
                ),
              ],
            ),
      body: AmbientBackground(
        child: Column(
          children: [
            // KPI Summary Row
            reportAsync.maybeWhen(
              data: (rows) => _buildSummaryKpis(rows),
              orElse: () => const SizedBox.shrink(),
            ),

            // Period Filters & Search Bar
            _buildFilterSection(),

            // List of Records
            Expanded(
              child: reportAsync.when(
                loading: () => const Center(
                  child: CircularProgressIndicator(color: Color(0xFFF59E0B)),
                ),
                error: (err, _) => Center(
                  child: EmptyStateWidget(
                    icon: Icons.error_outline_rounded,
                    title: 'Failed to load driver tea report',
                    message: err.toString(),
                    actionLabel: 'Retry',
                    onAction: () => ref.invalidate(driverTeaReportProvider),
                  ),
                ),
                data: (rows) {
                  if (rows.isEmpty) {
                    return Center(
                      child: EmptyStateWidget(
                        icon: Icons.local_shipping_outlined,
                        title: 'No Driver Tea Records',
                        message: _search.isEmpty && _selectedPeriod == 'All Time'
                            ? 'No free tea recorded for drivers yet.'
                            : 'No records found matching your filters.',
                      ),
                    );
                  }

                  return LayoutBuilder(
                    builder: (context, constraints) {
                      if (constraints.maxWidth > 700) {
                        return _buildDesktopTable(rows);
                      }
                      return _buildMobileCardList(rows);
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

  Widget _buildSummaryKpis(List<TeaConsumptionModel> rows) {
    final totalGiven = rows.fold<double>(0.0, (sum, it) => sum + it.consumedQty);
    final count = rows.length;
    final avg = count > 0 ? (totalGiven / count) : 0.0;

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final isWide = constraints.maxWidth > 650;
          final cardWidth = isWide ? (constraints.maxWidth - 20) / 3 : (constraints.maxWidth - 10) / 2;

          return Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              _kpiCard(
                title: 'Total Tea Given',
                value: '${QuantityFormatter.formatClean(totalGiven)} KG',
                subtitle: 'Free CTC Driver Powder',
                icon: Icons.local_shipping_rounded,
                color: const Color(0xFFF59E0B),
                width: cardWidth,
              ),
              _kpiCard(
                title: 'Total Times Given',
                value: '$count Entries',
                subtitle: 'Driver trips recorded',
                icon: Icons.history_rounded,
                color: const Color(0xFF06B6D4),
                width: cardWidth,
              ),
              _kpiCard(
                title: 'Average per Trip',
                value: '${QuantityFormatter.formatClean(avg)} KG',
                subtitle: 'Average allowance per driver',
                icon: Icons.balance_rounded,
                color: const Color(0xFF10B981),
                width: isWide ? cardWidth : constraints.maxWidth,
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _kpiCard({
    required String title,
    required String value,
    required String subtitle,
    required IconData icon,
    required Color color,
    required double width,
  }) {
    return Container(
      width: width,
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.3)),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(8),
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Icon(icon, color: color, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  title,
                  style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF94A3B8), fontWeight: FontWeight.w500),
                ),
                Text(
                  value,
                  style: GoogleFonts.jetBrainsMono(fontSize: 15, fontWeight: FontWeight.bold, color: Colors.white),
                ),
                Text(
                  subtitle,
                  style: GoogleFonts.inter(fontSize: 9.5, color: const Color(0xFF64748B)),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFilterSection() {
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 8, 14, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Period Chips
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _periodChip('All Time'),
                const SizedBox(width: 6),
                _periodChip('Today'),
                const SizedBox(width: 6),
                _periodChip('Last 7 Days'),
                const SizedBox(width: 6),
                _periodChip('This Month'),
                const SizedBox(width: 6),
                ActionChip(
                  avatar: const Icon(Icons.date_range_rounded, size: 14, color: Color(0xFFF59E0B)),
                  label: Text(
                    _selectedPeriod == 'Custom' && _fromDate != null && _toDate != null
                        ? '${AppDateFormatter.format(_fromDate!)} - ${AppDateFormatter.format(_toDate!)}'
                        : 'Custom Range',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: _selectedPeriod == 'Custom' ? FontWeight.bold : FontWeight.w500,
                      color: _selectedPeriod == 'Custom' ? Colors.white : const Color(0xFF94A3B8),
                    ),
                  ),
                  backgroundColor: _selectedPeriod == 'Custom' ? const Color(0xFFF59E0B).withValues(alpha: 0.25) : const Color(0xFF1E293B),
                  side: BorderSide(
                    color: _selectedPeriod == 'Custom' ? const Color(0xFFF59E0B) : const Color(0xFF334155),
                  ),
                  onPressed: _pickCustomRange,
                ),
              ],
            ),
          ),
          const SizedBox(height: 8),

          // Search Box
          SearchBarWidget(
            hintText: 'Search driver name, note, or date...',
            onChanged: (val) => setState(() => _search = val.trim()),
          ),
        ],
      ),
    );
  }

  Widget _periodChip(String label) {
    final isSelected = _selectedPeriod == label;
    return ChoiceChip(
      label: Text(
        label,
        style: GoogleFonts.inter(
          fontSize: 11,
          fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          color: isSelected ? Colors.white : const Color(0xFF94A3B8),
        ),
      ),
      selected: isSelected,
      selectedColor: const Color(0xFFF59E0B).withValues(alpha: 0.3),
      backgroundColor: const Color(0xFF1E293B),
      side: BorderSide(
        color: isSelected ? const Color(0xFFF59E0B) : const Color(0xFF334155),
      ),
      onSelected: (_) => _applyPeriod(label),
    );
  }

  Widget _buildMobileCardList(List<TeaConsumptionModel> rows) {
    return ListView.separated(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      itemCount: rows.length,
      separatorBuilder: (_, __) => const SizedBox(height: 8),
      itemBuilder: (context, i) {
        final item = rows[i];
        final cleanNotes = item.notes.replaceAll(RegExp(r'^\[DRIVER POWDER\]\s*'), '').trim();
        final driverLabel = item.driverName.trim().isNotEmpty ? item.driverName.trim() : 'Driver';

        return Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: const Color(0xFF111827),
            borderRadius: BorderRadius.circular(10),
            border: Border.all(color: const Color(0xFF1F2937)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              // Top Row: Date, Driver Badge, and Qty
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                children: [
                  Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFF1E293B),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: const Color(0xFF334155)),
                        ),
                        child: Text(
                          AppDateFormatter.format(item.date),
                          style: GoogleFonts.jetBrainsMono(fontSize: 11, fontWeight: FontWeight.bold, color: Colors.white),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                        decoration: BoxDecoration(
                          color: const Color(0xFFF59E0B).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(5),
                          border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.35)),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.local_shipping_rounded, size: 11, color: Color(0xFFF59E0B)),
                            const SizedBox(width: 4),
                            Text(
                              driverLabel.toUpperCase(),
                              style: GoogleFonts.inter(fontSize: 10, fontWeight: FontWeight.bold, color: const Color(0xFFF59E0B)),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  Text(
                    '${QuantityFormatter.formatClean(item.consumedQty)} ${item.unit.toUpperCase()}',
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 15,
                      fontWeight: FontWeight.bold,
                      color: const Color(0xFF10B981),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 8),

              // Material description & code
              Row(
                children: [
                  Expanded(
                    child: Text(
                      item.description,
                      style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.w600, color: Colors.white),
                    ),
                  ),
                  Text(
                    'CODE: ${item.materialCode}',
                    style: GoogleFonts.jetBrainsMono(fontSize: 10.5, color: const Color(0xFF94A3B8)),
                  ),
                ],
              ),

              if (cleanNotes.isNotEmpty) ...[
                const SizedBox(height: 6),
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                  decoration: BoxDecoration(
                    color: const Color(0xFF0F172A),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: const Color(0xFF1E293B)),
                  ),
                  child: Text(
                    cleanNotes,
                    style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF94A3B8)),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _buildDesktopTable(List<TeaConsumptionModel> rows) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFF111827),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF1F2937)),
      ),
      child: Column(
        children: [
          // Header
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            decoration: const BoxDecoration(
              color: Color(0xFF0F172A),
              borderRadius: BorderRadius.vertical(top: Radius.circular(10)),
              border: Border(bottom: BorderSide(color: Color(0xFF1E293B))),
            ),
            child: Row(
              children: [
                SizedBox(
                  width: 100,
                  child: Text('DATE', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF94A3B8))),
                ),
                SizedBox(
                  width: 140,
                  child: Text('DRIVER NAME', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF94A3B8))),
                ),
                Expanded(
                  flex: 3,
                  child: Text('TEA MATERIAL', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF94A3B8))),
                ),
                SizedBox(
                  width: 120,
                  child: Text('QTY GIVEN', textAlign: TextAlign.right, style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF94A3B8))),
                ),
                const SizedBox(width: 16),
                Expanded(
                  flex: 4,
                  child: Text('REASON / NOTES', style: GoogleFonts.inter(fontSize: 11, fontWeight: FontWeight.bold, color: const Color(0xFF94A3B8))),
                ),
              ],
            ),
          ),

          // Rows
          Expanded(
            child: ListView.separated(
              itemCount: rows.length,
              separatorBuilder: (_, __) => const Divider(height: 1, color: Color(0xFF1F2937)),
              itemBuilder: (context, i) {
                final item = rows[i];
                final cleanNotes = item.notes.replaceAll(RegExp(r'^\[DRIVER POWDER\]\s*'), '').trim();
                final driverLabel = item.driverName.trim().isNotEmpty ? item.driverName.trim() : 'Driver';

                return Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                  child: Row(
                    children: [
                      SizedBox(
                        width: 100,
                        child: Text(
                          AppDateFormatter.format(item.date),
                          style: GoogleFonts.jetBrainsMono(fontSize: 11.5, fontWeight: FontWeight.w600, color: Colors.white),
                        ),
                      ),
                      SizedBox(
                        width: 140,
                        child: Row(
                          children: [
                            const Icon(Icons.local_shipping_rounded, size: 13, color: Color(0xFFF59E0B)),
                            const SizedBox(width: 5),
                            Expanded(
                              child: Text(
                                driverLabel,
                                style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.bold, color: const Color(0xFFF59E0B)),
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          ],
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              item.description,
                              style: GoogleFonts.inter(fontSize: 12.5, fontWeight: FontWeight.w600, color: Colors.white),
                            ),
                            Text(
                              item.materialCode,
                              style: GoogleFonts.jetBrainsMono(fontSize: 10, color: const Color(0xFF94A3B8)),
                            ),
                          ],
                        ),
                      ),
                      SizedBox(
                        width: 120,
                        child: Text(
                          '${QuantityFormatter.formatClean(item.consumedQty)} ${item.unit.toUpperCase()}',
                          textAlign: TextAlign.right,
                          style: GoogleFonts.jetBrainsMono(fontSize: 13, fontWeight: FontWeight.bold, color: const Color(0xFF10B981)),
                        ),
                      ),
                      const SizedBox(width: 16),
                      Expanded(
                        flex: 4,
                        child: Text(
                          cleanNotes.isNotEmpty ? cleanNotes : 'Free Driver Powder Allowance',
                          style: GoogleFonts.inter(fontSize: 11.5, color: const Color(0xFF94A3B8)),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}
