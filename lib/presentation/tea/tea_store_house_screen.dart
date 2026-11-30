import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/tea_store_house_model.dart';
import '../../shared/widgets/confirmation_dialog.dart';
import '../../shared/widgets/empty_state_widget.dart';
import '../providers/app_providers.dart';
import '../providers/tea_store_house_providers.dart';

class TeaStoreHouseScreen extends ConsumerStatefulWidget {
  final bool isEmbedded;
  const TeaStoreHouseScreen({super.key, this.isEmbedded = false});

  @override
  ConsumerState<TeaStoreHouseScreen> createState() => _TeaStoreHouseScreenState();
}

class _TeaStoreHouseScreenState extends ConsumerState<TeaStoreHouseScreen> {
  final TextEditingController _searchController = TextEditingController();
  String _searchQuery = '';
  String _selectedType = 'ALL'; // 'ALL', 'RECEIVED', 'TAKEN'
  DateTime? _fromDate;
  DateTime? _toDate;

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _openTakeStockDialog(TeaStoreHouseSummary summary) {
    if (summary.availableStock <= 0.0001) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Cannot take stock: Store House available balance is 0.000 KG.'),
          backgroundColor: AppColors.warning,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (context) => _TakeStockDialog(
        summary: summary,
        onSuccess: () {
          _refreshData();
        },
      ),
    );
  }

  void _refreshData() {
    final selectedCode = ref.read(teaStoreHouseSelectedMaterialProvider);
    ref.invalidate(teaStoreHouseSummaryProvider(selectedCode));
    final filter = TeaStoreHouseFilter(
      materialCode: selectedCode,
      search: _searchQuery.isNotEmpty ? _searchQuery : null,
      type: _selectedType != 'ALL' ? _selectedType : null,
      fromDate: _fromDate,
      toDate: _toDate,
    );
    ref.invalidate(teaStoreHouseTransactionsProvider(filter));
    ref.invalidate(materialsListProvider);
    ref.invalidate(dashboardSummaryProvider);
  }

  Future<void> _pickDateRange() async {
    final now = DateTime.now();
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2025),
      lastDate: DateTime(2035),
      initialDateRange: _fromDate != null && _toDate != null
          ? DateTimeRange(start: _fromDate!, end: _toDate!)
          : DateTimeRange(start: now.subtract(const Duration(days: 7)), end: now),
      builder: (context, child) {
        return Theme(
          data: ThemeData.dark().copyWith(
            colorScheme: const ColorScheme.dark(
              primary: AppColors.accent,
              surface: Color(0xFF0F172A),
              onSurface: Colors.white,
            ),
          ),
          child: child!,
        );
      },
    );

    if (picked != null) {
      setState(() {
        _fromDate = picked.start;
        _toDate = picked.end;
      });
    }
  }

  void _clearDateFilter() {
    setState(() {
      _fromDate = null;
      _toDate = null;
    });
  }

  @override
  Widget build(BuildContext context) {
    final selectedCode = ref.watch(teaStoreHouseSelectedMaterialProvider);
    final summaryAsync = ref.watch(teaStoreHouseSummaryProvider(selectedCode));

    final filter = TeaStoreHouseFilter(
      materialCode: selectedCode,
      search: _searchQuery.isNotEmpty ? _searchQuery : null,
      type: _selectedType != 'ALL' ? _selectedType : null,
      fromDate: _fromDate,
      toDate: _toDate,
    );
    final transactionsAsync = ref.watch(teaStoreHouseTransactionsProvider(filter));

    final screenWidth = MediaQuery.sizeOf(context).width;
    final isTablet = screenWidth >= 768;

    return Scaffold(
      appBar: widget.isEmbedded
          ? null
          : AppBar(
              title: const Text('Assam Tea Store House'),
              actions: [
                IconButton(
                  tooltip: 'Refresh',
                  icon: const Icon(Icons.refresh_rounded),
                  onPressed: _refreshData,
                ),
              ],
            ),
      body: AmbientBackground(
        child: RefreshIndicator(
          color: AppColors.accent,
          backgroundColor: const Color(0xFF0F172A),
          onRefresh: () async => _refreshData(),
          child: CustomScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            slivers: [
              // ── Header Bar ──────────────────────────────────────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Row(
                    children: [
                      Container(
                        padding: const EdgeInsets.all(8),
                        decoration: BoxDecoration(
                          color: const Color(0xFF10B981).withValues(alpha: 0.15),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                        ),
                        child: const Icon(Icons.warehouse_rounded, color: Color(0xFF10B981), size: 22),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'Assam Tea Store House',
                              style: GoogleFonts.inter(
                                fontSize: isTablet ? 18 : 16,
                                fontWeight: FontWeight.bold,
                                color: AppColors.textPrimary,
                              ),
                            ),
                            Text(
                              'Dedicated live inventory ledger for Assam Tea',
                              style: GoogleFonts.inter(fontSize: 11, color: AppColors.textMuted),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ],
                        ),
                      ),
                      IconButton(
                        tooltip: 'Refresh Data',
                        icon: const Icon(Icons.refresh_rounded, color: AppColors.accent),
                        onPressed: _refreshData,
                      ),
                    ],
                  ),
                ),
              ),

              // ── Variant Selector (If Multiple Assam Tea Materials Exist) ──
              summaryAsync.maybeWhen(
                data: (summary) {
                  if (summary.materialsList.length <= 1) return const SliverToBoxAdapter(child: SizedBox.shrink());

                  return SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
                      child: SingleChildScrollView(
                        scrollDirection: Axis.horizontal,
                        child: Row(
                          children: [
                            // "All Variants" chip
                            Padding(
                              padding: const EdgeInsets.only(right: 8),
                              child: FilterChip(
                                label: const Text('All Variants'),
                                selected: selectedCode == null || selectedCode == 'ALL',
                                onSelected: (_) {
                                  ref.read(teaStoreHouseSelectedMaterialProvider.notifier).state = 'ALL';
                                },
                                selectedColor: AppColors.accent.withValues(alpha: 0.25),
                                checkmarkColor: AppColors.accent,
                                labelStyle: TextStyle(
                                  fontSize: 12,
                                  fontWeight: (selectedCode == null || selectedCode == 'ALL')
                                      ? FontWeight.bold
                                      : FontWeight.normal,
                                  color: (selectedCode == null || selectedCode == 'ALL')
                                      ? AppColors.accent
                                      : AppColors.textMuted,
                                ),
                              ),
                            ),
                            // Material chips
                            ...summary.materialsList.map((m) {
                              final isSel = selectedCode == m.code;
                              return Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: FilterChip(
                                  label: Text('${m.code} — ${m.name}'),
                                  selected: isSel,
                                  onSelected: (_) {
                                    ref.read(teaStoreHouseSelectedMaterialProvider.notifier).state = m.code;
                                  },
                                  selectedColor: const Color(0xFF10B981).withValues(alpha: 0.25),
                                  checkmarkColor: const Color(0xFF10B981),
                                  labelStyle: TextStyle(
                                    fontSize: 12,
                                    fontWeight: isSel ? FontWeight.bold : FontWeight.normal,
                                    color: isSel ? const Color(0xFF10B981) : AppColors.textMuted,
                                  ),
                                ),
                              );
                            }),
                          ],
                        ),
                      ),
                    ),
                  );
                },
                orElse: () => const SliverToBoxAdapter(child: SizedBox.shrink()),
              ),

              // ── Main Stock Card ──────────────────────────────────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                  child: summaryAsync.when(
                    loading: () => Container(
                      height: 180,
                      decoration: BoxDecoration(
                        color: const Color(0xFF0F172A),
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: const Center(child: CircularProgressIndicator(strokeWidth: 2)),
                    ),
                    error: (err, _) => Container(
                      padding: const EdgeInsets.all(16),
                      decoration: BoxDecoration(
                        color: AppColors.danger.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppColors.danger.withValues(alpha: 0.3)),
                      ),
                      child: Text('Error loading Store House: $err', style: const TextStyle(color: AppColors.danger)),
                    ),
                    data: (summary) => _buildMainStockCard(summary, isTablet),
                  ),
                ),
              ),

              // ── Transaction History Header & Filter Bar ──────────────────
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Row(
                              children: [
                                const Icon(Icons.history_rounded, size: 18, color: AppColors.primaryLight),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    'Store House Transaction History',
                                    style: GoogleFonts.inter(
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                      color: AppColors.textPrimary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(width: 8),
                          transactionsAsync.maybeWhen(
                            data: (list) => Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                              decoration: BoxDecoration(
                                color: const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(6),
                              ),
                              child: Text(
                                '${list.length} records',
                                style: GoogleFonts.jetBrainsMono(
                                  fontSize: 11,
                                  fontWeight: FontWeight.w600,
                                  color: AppColors.textMuted,
                                ),
                              ),
                            ),
                            orElse: () => const SizedBox.shrink(),
                          ),
                        ],
                      ),
                      const SizedBox(height: 12),

                      // Search bar
                      Container(
                        height: 42,
                        decoration: BoxDecoration(
                          color: const Color(0xFF0F172A),
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(color: const Color(0xFF1E293B)),
                        ),
                        child: TextField(
                          controller: _searchController,
                          style: const TextStyle(fontSize: 13, color: Colors.white),
                          decoration: InputDecoration(
                            hintText: 'Search by reference, person, or notes...',
                            hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                            prefixIcon: const Icon(Icons.search_rounded, size: 18, color: Color(0xFF64748B)),
                            suffixIcon: _searchQuery.isNotEmpty
                                ? IconButton(
                                    icon: const Icon(Icons.clear_rounded, size: 16, color: Color(0xFF64748B)),
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _searchQuery = '');
                                    },
                                  )
                                : null,
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 10),
                          ),
                          onChanged: (val) {
                            setState(() => _searchQuery = val);
                          },
                        ),
                      ),
                      const SizedBox(height: 10),

                      // Filter chips & Date picker
                      Wrap(
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        spacing: 6,
                        runSpacing: 6,
                        children: [
                          Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              // Type chips
                              _buildTypeChip('ALL', 'All'),
                              const SizedBox(width: 6),
                              _buildTypeChip('RECEIVED', 'Received'),
                              const SizedBox(width: 6),
                              _buildTypeChip('TAKEN', 'Taken'),
                            ],
                          ),

                          // Date range button
                          InkWell(
                            onTap: _pickDateRange,
                            borderRadius: BorderRadius.circular(8),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                              decoration: BoxDecoration(
                                color: _fromDate != null ? AppColors.accent.withValues(alpha: 0.15) : const Color(0xFF1E293B),
                                borderRadius: BorderRadius.circular(8),
                                border: Border.all(
                                  color: _fromDate != null ? AppColors.accent.withValues(alpha: 0.4) : Colors.transparent,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.date_range_rounded,
                                    size: 14,
                                    color: _fromDate != null ? AppColors.accent : AppColors.textMuted,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _fromDate != null && _toDate != null
                                        ? '${AppDateFormatter.format(_fromDate!)} - ${AppDateFormatter.format(_toDate!)}'
                                        : 'Date Filter',
                                    style: TextStyle(
                                      fontSize: 11,
                                      fontWeight: _fromDate != null ? FontWeight.bold : FontWeight.normal,
                                      color: _fromDate != null ? AppColors.accent : AppColors.textMuted,
                                    ),
                                  ),
                                  if (_fromDate != null) ...[
                                    const SizedBox(width: 4),
                                    InkWell(
                                      onTap: _clearDateFilter,
                                      child: const Icon(Icons.close_rounded, size: 13, color: AppColors.accent),
                                    ),
                                  ],
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),

              // ── Transaction List ─────────────────────────────────────────
              transactionsAsync.when(
                loading: () => const SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.all(40),
                    child: Center(child: CircularProgressIndicator(strokeWidth: 2)),
                  ),
                ),
                error: (err, _) => SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Center(
                      child: Text('Error loading transaction history: $err', style: const TextStyle(color: AppColors.danger)),
                    ),
                  ),
                ),
                data: (transactions) {
                  if (transactions.isEmpty) {
                    return SliverToBoxAdapter(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: EmptyStateWidget(
                          icon: Icons.receipt_long_outlined,
                          title: 'No Store House Transactions',
                          message: _searchQuery.isNotEmpty || _fromDate != null || _selectedType != 'ALL'
                              ? 'No records match your active search or filters.'
                              : 'No receipts from Admin or stock takes have been recorded yet.',
                        ),
                      ),
                    );
                  }

                  return SliverPadding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 32),
                    sliver: SliverList(
                      delegate: SliverChildBuilderDelegate(
                        (context, index) {
                          final tx = transactions[index];
                          return _buildTransactionCard(tx);
                        },
                        childCount: transactions.length,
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

  Widget _buildTypeChip(String type, String label) {
    final isSelected = _selectedType == type;
    Color activeColor;
    if (type == 'RECEIVED') {
      activeColor = const Color(0xFF10B981);
    } else if (type == 'TAKEN') {
      activeColor = const Color(0xFFF59E0B);
    } else {
      activeColor = AppColors.primaryLight;
    }

    return InkWell(
      onTap: () => setState(() => _selectedType = type),
      borderRadius: BorderRadius.circular(8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
        decoration: BoxDecoration(
          color: isSelected ? activeColor.withValues(alpha: 0.2) : const Color(0xFF1E293B),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? activeColor.withValues(alpha: 0.6) : Colors.transparent,
          ),
        ),
        child: Text(
          label,
          style: TextStyle(
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
            color: isSelected ? activeColor : const Color(0xFF94A3B8),
          ),
        ),
      ),
    );
  }

  Widget _buildMainStockCard(TeaStoreHouseSummary summary, bool isTablet) {
    final hasStock = summary.hasStock;

    return Container(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            const Color(0xFF0F172A),
            hasStock ? const Color(0xFF064E3B).withValues(alpha: 0.3) : const Color(0xFF1E293B),
          ],
        ),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(
          color: hasStock ? const Color(0xFF10B981).withValues(alpha: 0.4) : const Color(0xFF334155),
        ),
        boxShadow: [
          BoxShadow(
            color: hasStock ? const Color(0xFF10B981).withValues(alpha: 0.08) : Colors.black26,
            blurRadius: 16,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Top row: Material identity & Code badge
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(6),
                            border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                          ),
                          child: Text(
                            summary.materialCode,
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                              color: const Color(0xFF10B981),
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Container(
                          padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
                          decoration: BoxDecoration(
                            color: const Color(0xFF1E293B),
                            borderRadius: BorderRadius.circular(6),
                          ),
                          child: Text(
                            summary.uom,
                            style: GoogleFonts.inter(
                              fontSize: 11,
                              fontWeight: FontWeight.bold,
                              color: const Color(0xFFCBD5E1),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      summary.materialName,
                      style: GoogleFonts.inter(
                        fontSize: isTablet ? 18 : 16,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                  ],
                ),
              ),

              // Stock Status Pill
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
                decoration: BoxDecoration(
                  color: hasStock
                      ? const Color(0xFF10B981).withValues(alpha: 0.2)
                      : const Color(0xFFEF4444).withValues(alpha: 0.2),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(
                    color: hasStock
                        ? const Color(0xFF10B981).withValues(alpha: 0.4)
                        : const Color(0xFFEF4444).withValues(alpha: 0.4),
                  ),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Container(
                      width: 6,
                      height: 6,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        color: hasStock ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      hasStock ? 'IN STORE' : 'OUT OF STOCK',
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.bold,
                        color: hasStock ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),

          // Available Stock Display (Prominent & Centered)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 16),
            decoration: BoxDecoration(
              color: const Color(0xFF090D16),
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: hasStock ? const Color(0xFF10B981).withValues(alpha: 0.3) : const Color(0xFF1E293B),
              ),
            ),
            child: Column(
              children: [
                Text(
                  'AVAILABLE STORE HOUSE STOCK',
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    letterSpacing: 0.8,
                    color: const Color(0xFF94A3B8),
                  ),
                ),
                const SizedBox(height: 6),
                Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.baseline,
                  textBaseline: TextBaseline.alphabetic,
                  children: [
                    Text(
                      summary.formattedAvailableStock,
                      style: GoogleFonts.jetBrainsMono(
                        fontSize: isTablet ? 36 : 30,
                        fontWeight: FontWeight.w800,
                        color: hasStock ? const Color(0xFF10B981) : const Color(0xFFEF4444),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Text(
                      summary.uom,
                      style: GoogleFonts.inter(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: const Color(0xFF94A3B8),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),

          // KPI Metrics Grid
          Row(
            children: [
              // Total Received from Admin
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B).withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF334155).withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.arrow_downward_rounded, size: 13, color: Color(0xFF06B6D4)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Received',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF94A3B8),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${summary.formattedTotalReceived} ${summary.uom}',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(width: 10),

              // Total Taken by Operators
              Expanded(
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B).withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF334155).withValues(alpha: 0.4)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          const Icon(Icons.arrow_upward_rounded, size: 13, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 4),
                          Expanded(
                            child: Text(
                              'Total Taken',
                              style: GoogleFonts.inter(
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                                color: const Color(0xFF94A3B8),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${summary.formattedTotalTaken} ${summary.uom}',
                        style: GoogleFonts.jetBrainsMono(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: const Color(0xFFF59E0B),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Latest Activity row
          Row(
            children: [
              const Icon(Icons.access_time_rounded, size: 12, color: Color(0xFF64748B)),
              const SizedBox(width: 5),
              Text(
                'Latest Activity: ',
                style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)),
              ),
              Expanded(
                child: Text(
                  summary.formattedLatestTx,
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFCBD5E1),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          // Full-width Take Stock Action Button
          SizedBox(
            width: double.infinity,
            height: 46,
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF10B981),
                foregroundColor: Colors.white,
                elevation: 2,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(10),
                ),
              ),
              icon: const Icon(Icons.outbox_rounded, size: 18),
              label: FittedBox(
                fit: BoxFit.scaleDown,
                child: Text(
                  isTablet ? 'Take Stock from Store House' : 'Take Stock',
                  style: GoogleFonts.inter(fontSize: 13, fontWeight: FontWeight.bold),
                ),
              ),
              onPressed: () => _openTakeStockDialog(summary),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildTransactionCard(TeaStoreHouseTransaction tx) {
    final isReceived = tx.isReceived;
    final typeColor = isReceived ? const Color(0xFF10B981) : const Color(0xFFF59E0B);

    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF1E293B)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header row: Type badge, Reference, Date & Time
          Row(
            children: [
              // Badge
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                decoration: BoxDecoration(
                  color: typeColor.withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(6),
                  border: Border.all(color: typeColor.withValues(alpha: 0.3)),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(
                      isReceived ? Icons.arrow_downward_rounded : Icons.arrow_upward_rounded,
                      size: 11,
                      color: typeColor,
                    ),
                    const SizedBox(width: 4),
                    Text(
                      tx.transactionType,
                      style: GoogleFonts.inter(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: typeColor,
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),

              // Reference
              if (tx.transferRef.isNotEmpty)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: Text(
                    tx.transferRef,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 10,
                      fontWeight: FontWeight.w600,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ),
              const Spacer(),

              // Timestamp
              Text(
                tx.formattedDateTime,
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 10,
                  color: const Color(0xFF64748B),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),

          // Main data row: Quantity, Balance After, Responsible Person
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              // Quantity
              Row(
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    tx.formattedQuantity,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      color: typeColor,
                    ),
                  ),
                ],
              ),

              // Balance After Transaction
              Row(
                children: [
                  Text(
                    'Balance: ',
                    style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)),
                  ),
                  Text(
                    tx.formattedBalanceAfter,
                    style: GoogleFonts.jetBrainsMono(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: const Color(0xFFE2E8F0),
                    ),
                  ),
                ],
              ),
            ],
          ),
          const SizedBox(height: 6),

          // Person & Notes
          Row(
            children: [
              const Icon(Icons.person_outline_rounded, size: 12, color: Color(0xFF64748B)),
              const SizedBox(width: 4),
              Text(
                'By: ',
                style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)),
              ),
              Expanded(
                child: Text(
                  tx.performedBy,
                  style: GoogleFonts.inter(
                    fontSize: 11,
                    fontWeight: FontWeight.w600,
                    color: const Color(0xFFCBD5E1),
                  ),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              if (tx.notes.isNotEmpty) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '• ${tx.notes}',
                    style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF64748B)),
                    overflow: TextOverflow.ellipsis,
                    textAlign: TextAlign.right,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }
}

// ─── Take Stock Entry Modal Dialog ───────────────────────────────────────────
class _TakeStockDialog extends ConsumerStatefulWidget {
  final TeaStoreHouseSummary summary;
  final VoidCallback onSuccess;

  const _TakeStockDialog({
    required this.summary,
    required this.onSuccess,
  });

  @override
  ConsumerState<_TakeStockDialog> createState() => _TakeStockDialogState();
}

class _TakeStockDialogState extends ConsumerState<_TakeStockDialog> {
  final _formKey = GlobalKey<FormState>();
  final _qtyController = TextEditingController();
  final _personController = TextEditingController();
  final _notesController = TextEditingController();
  final _lotNoController = TextEditingController();
  bool _isSubmitting = false;

  @override
  void initState() {
    super.initState();
    final profile = ref.read(currentUserProfileProvider).valueOrNull;
    final defaultPerson = profile?.fullName ?? profile?.username ?? 'Tea Operator';
    _personController.text = defaultPerson;
    _lotNoController.text = AppDateFormatter.formatDayOfYearLot(DateTime.now());
  }

  @override
  void dispose() {
    _qtyController.dispose();
    _personController.dispose();
    _notesController.dispose();
    _lotNoController.dispose();
    super.dispose();
  }

  double get _enteredQty => double.tryParse(_qtyController.text.trim()) ?? 0.0;
  double get _resultingBalance => (widget.summary.availableStock - _enteredQty).clamp(0.0, double.infinity);

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    final qty = _enteredQty;
    if (qty <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Quantity taken must be greater than zero.'),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    if (qty > widget.summary.availableStock) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Cannot take ${QuantityFormatter.formatClean(qty)} ${widget.summary.uom}. Available stock is only ${widget.summary.formattedAvailableStock} ${widget.summary.uom}.',
          ),
          backgroundColor: AppColors.danger,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final confirmed = await ConfirmationDialog.show(
      context,
      title: 'Confirm Stock Take',
      message:
          'Take ${QuantityFormatter.formatClean(qty)} ${widget.summary.uom} of Assam Tea from Store House?\n\nNew Store House Balance will be: ${QuantityFormatter.formatClean(_resultingBalance)} ${widget.summary.uom}.',
      confirmText: 'Yes, Confirm Take',
      cancelText: 'Cancel',
    );

    if (!confirmed || !mounted) return;

    setState(() => _isSubmitting = true);

    try {
      final lot = _lotNoController.text.trim();
      final userNotes = _notesController.text.trim();
      final combinedNotes = lot.isNotEmpty
          ? (userNotes.isNotEmpty ? '[Lot: $lot] $userNotes' : '[Lot: $lot]')
          : (userNotes.isNotEmpty ? userNotes : null);

      final repo = ref.read(teaStoreHouseRepositoryProvider);
      final tx = await repo.takeStock(
        materialCode: widget.summary.materialCode,
        quantity: qty,
        person: _personController.text.trim(),
        notes: combinedNotes,
      );

      if (mounted) {
        Navigator.pop(context);
        widget.onSuccess();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'Recorded take: ${QuantityFormatter.formatClean(tx.quantity)} ${tx.uom}. New available balance: ${QuantityFormatter.formatClean(tx.balanceAfter)} ${tx.uom}.',
            ),
            backgroundColor: AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSubmitting = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to take stock: $e'),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      backgroundColor: const Color(0xFF0F172A),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFF1E293B)),
      ),
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Header
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Row(
                      children: [
                        Container(
                          padding: const EdgeInsets.all(8),
                          decoration: BoxDecoration(
                            color: const Color(0xFF10B981).withValues(alpha: 0.15),
                            borderRadius: BorderRadius.circular(8),
                          ),
                          child: const Icon(Icons.outbox_rounded, color: Color(0xFF10B981), size: 20),
                        ),
                        const SizedBox(width: 10),
                        Text(
                          'Take From Store House',
                          style: GoogleFonts.inter(
                            fontSize: 16,
                            fontWeight: FontWeight.bold,
                            color: Colors.white,
                          ),
                        ),
                      ],
                    ),
                    IconButton(
                      icon: const Icon(Icons.close_rounded, color: Color(0xFF64748B)),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                const SizedBox(height: 16),

                // Material Info & Available Balance Card
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: const Color(0xFF1E293B).withValues(alpha: 0.5),
                    borderRadius: BorderRadius.circular(10),
                    border: Border.all(color: const Color(0xFF334155)),
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Expanded(
                            child: Text(
                              widget.summary.materialName,
                              style: GoogleFonts.inter(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: Colors.white,
                              ),
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                            decoration: BoxDecoration(
                              color: const Color(0xFF10B981).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(4),
                            ),
                            child: Text(
                              widget.summary.materialCode,
                              style: GoogleFonts.jetBrainsMono(
                                fontSize: 11,
                                fontWeight: FontWeight.bold,
                                color: const Color(0xFF10B981),
                              ),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        children: [
                          Text(
                            'Current Store House Balance:',
                            style: GoogleFonts.inter(fontSize: 12, color: const Color(0xFF94A3B8)),
                          ),
                          Text(
                            '${widget.summary.formattedAvailableStock} ${widget.summary.uom}',
                            style: GoogleFonts.jetBrainsMono(
                              fontSize: 13,
                              fontWeight: FontWeight.w800,
                              color: const Color(0xFF10B981),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 16),

                // Quantity Taken Input
                Text(
                  'Quantity to Take (${widget.summary.uom}) *',
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFFCBD5E1)),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _qtyController,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  style: GoogleFonts.jetBrainsMono(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Enter quantity (e.g. 30.000)',
                    hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    prefixIcon: const Icon(Icons.scale_rounded, size: 18, color: Color(0xFF10B981)),
                    filled: true,
                    fillColor: const Color(0xFF0B0F19),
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
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  onChanged: (_) => setState(() {}),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) return 'Enter quantity to take';
                    final numVal = double.tryParse(val.trim());
                    if (numVal == null || numVal <= 0) return 'Must be greater than 0';
                    if (numVal > widget.summary.availableStock) {
                      return 'Exceeds available stock (${widget.summary.formattedAvailableStock})';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 12),

                // Live Resulting Balance Preview
                if (_enteredQty > 0)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                    decoration: BoxDecoration(
                      color: _enteredQty <= widget.summary.availableStock
                          ? const Color(0xFF10B981).withValues(alpha: 0.1)
                          : const Color(0xFFEF4444).withValues(alpha: 0.1),
                      borderRadius: BorderRadius.circular(6),
                      border: Border.all(
                        color: _enteredQty <= widget.summary.availableStock
                            ? const Color(0xFF10B981).withValues(alpha: 0.3)
                            : const Color(0xFFEF4444).withValues(alpha: 0.3),
                      ),
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                      children: [
                        Text(
                          'Balance After Transaction:',
                          style: GoogleFonts.inter(fontSize: 11, color: const Color(0xFF94A3B8)),
                        ),
                        Text(
                          '${QuantityFormatter.formatClean(_resultingBalance)} ${widget.summary.uom}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 12,
                            fontWeight: FontWeight.bold,
                            color: _enteredQty <= widget.summary.availableStock
                                ? const Color(0xFF10B981)
                                : const Color(0xFFEF4444),
                          ),
                        ),
                      ],
                    ),
                  ),
                const SizedBox(height: 14),

                // Lot Number (Day of Year) Input
                Text(
                  'Lot Number (Day of Year) *',
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFFCBD5E1)),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _lotNoController,
                  style: GoogleFonts.jetBrainsMono(fontSize: 13, fontWeight: FontWeight.bold, color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'e.g. ${AppDateFormatter.formatDayOfYearLot(DateTime.now())}',
                    hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    prefixIcon: const Icon(Icons.tag_rounded, size: 18, color: Color(0xFF10B981)),
                    filled: true,
                    fillColor: const Color(0xFF0B0F19),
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
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 14),

                // Person Taking Material Input
                Text(
                  'Person Taking Material *',
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFFCBD5E1)),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _personController,
                  style: const TextStyle(fontSize: 13, color: Colors.white),
                  decoration: InputDecoration(
                    hintText: 'Enter operator name',
                    hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    prefixIcon: const Icon(Icons.person_rounded, size: 18, color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: const Color(0xFF0B0F19),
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
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                  validator: (val) {
                    if (val == null || val.trim().isEmpty) return 'Operator name is required';
                    return null;
                  },
                ),
                const SizedBox(height: 14),

                // Usage Notes / Batch Input (Optional)
                Text(
                  'Notes / Purpose (Optional)',
                  style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600, color: const Color(0xFFCBD5E1)),
                ),
                const SizedBox(height: 6),
                TextFormField(
                  controller: _notesController,
                  style: const TextStyle(fontSize: 13, color: Colors.white),
                  maxLines: 2,
                  decoration: InputDecoration(
                    hintText: 'e.g. Taken for blending batch #12',
                    hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                    prefixIcon: const Icon(Icons.notes_rounded, size: 18, color: Color(0xFF94A3B8)),
                    filled: true,
                    fillColor: const Color(0xFF0B0F19),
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
                      borderSide: const BorderSide(color: Color(0xFF10B981)),
                    ),
                    contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                  ),
                ),
                const SizedBox(height: 20),

                // Action Buttons
                Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _isSubmitting ? null : () => Navigator.pop(context),
                      child: const Text('Cancel', style: TextStyle(color: Color(0xFF94A3B8))),
                    ),
                    const SizedBox(width: 8),
                    ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: const Color(0xFF10B981),
                        foregroundColor: Colors.white,
                        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                      ),
                      onPressed: _isSubmitting ? null : _submit,
                      child: _isSubmitting
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                            )
                          : const Text('Confirm & Take Stock', style: TextStyle(fontWeight: FontWeight.bold)),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
