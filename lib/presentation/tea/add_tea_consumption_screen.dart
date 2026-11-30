import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:google_fonts/google_fonts.dart';
import '../../core/constants/app_colors.dart';
import '../../core/formatters/app_date_formatter.dart';
import '../../core/formatters/quantity_formatter.dart';
import '../../core/theme/glass_widgets.dart';
import '../../data/models/tea_consumption_model.dart';
import '../../data/repositories/tea_consumption_repository.dart';
import '../providers/tea_consumption_providers.dart';

class AddTeaConsumptionScreen extends ConsumerStatefulWidget {
  final List<TeaTransferredMaterial> transferredMaterials;
  final VoidCallback onSaved;
  final bool initialIsDriverPowder;

  const AddTeaConsumptionScreen({
    super.key,
    required this.transferredMaterials,
    required this.onSaved,
    this.initialIsDriverPowder = false,
  });

  @override
  ConsumerState<AddTeaConsumptionScreen> createState() => _AddTeaConsumptionScreenState();
}

class _AddTeaConsumptionScreenState extends ConsumerState<AddTeaConsumptionScreen> {
  final _formKey = GlobalKey<FormState>();

  String _selectedTeaTypeFilter = 'All';
  String _materialSearchQuery = '';

  TeaTransferredMaterial? _selectedMaterial;
  final _consumedQtyController = TextEditingController();
  final _operatorController = TextEditingController(text: 'Tea Operator');
  final _notesController = TextEditingController();
  final _lotNoController = TextEditingController();
  final _driverNameController = TextEditingController();
  bool _isDriverPowder = false;

  List<TeaFifoLotModel> _fifoLots = [];
  bool _isLoadingLots = false;

  double _expectedRemaining = 0.0;
  bool _isSaving = false;

  @override
  void initState() {
    super.initState();
    _isDriverPowder = widget.initialIsDriverPowder;
    _lotNoController.text = _isDriverPowder ? 'DRIVER-LOT' : AppDateFormatter.formatDayOfYearLot(DateTime.now());
    if (_isDriverPowder) {
      _operatorController.text = 'Driver Allowance';
    }

    final validMaterials = widget.transferredMaterials.where((m) => m.currentBalance > 0.0001).toList();
    if (validMaterials.isNotEmpty) {
      if (_isDriverPowder) {
        // Prioritize CTC-BULK
        final ctcMat = validMaterials.firstWhere(
          (m) => m.code == 'CTC-BULK' || _resolveTeaType(m).toUpperCase() == 'CTC',
          orElse: () => validMaterials.first,
        );
        _selectMaterial(ctcMat);
      } else {
        _selectMaterial(validMaterials.first);
      }
    }
  }

  @override
  void dispose() {
    _consumedQtyController.dispose();
    _operatorController.dispose();
    _notesController.dispose();
    _lotNoController.dispose();
    _driverNameController.dispose();
    super.dispose();
  }

  bool get _isCtcSelected {
    if (_selectedMaterial == null) return false;
    return _selectedMaterial!.code == 'CTC-BULK' || _resolveTeaType(_selectedMaterial!).toUpperCase() == 'CTC';
  }

  /// Maps factory abbreviations to standardized tea types
  String _resolveTeaType(TeaTransferredMaterial mat) {
    final explicit = mat.teaType.trim();
    if (explicit.isNotEmpty && explicit.toUpperCase() != 'OTHER') {
      final up = explicit.toUpperCase();
      if (up.contains('GREEN')) return 'Green';
      if (up.contains('ORTHODOX')) return 'Orthodox';
      if (up.contains('CTC')) return 'CTC';
      return explicit;
    }

    final text = '${mat.code} ${mat.description}'.toUpperCase();
    if (text.contains('GREEN') ||
        text.contains('MONGRA') ||
        text.contains('MASDHANA') ||
        text.contains('MASDANA') ||
        text.contains('NORMAL')) {
      return 'Green';
    }
    if (text.contains('ORTHODOX')) {
      return 'Orthodox';
    }
    if (text.contains('CTC') ||
        text.contains('BOP') ||
        text.contains('BP') ||
        text.contains('PD') ||
        text.contains('RD') ||
        text.contains('SRD') ||
        text.contains('PF') ||
        text.contains('PO/PF') ||
        text.contains('DUST') ||
        text.contains('LEAF') ||
        text.contains('FANNINGS') ||
        text.contains('TEA')) {
      return 'CTC';
    }
    return 'Other';
  }

  List<TeaTransferredMaterial> get _filteredMaterials {
    final active = widget.transferredMaterials.where((m) => m.currentBalance > 0.0001).toList();

    return active.where((m) {
      if (_selectedTeaTypeFilter != 'All') {
        final matType = _resolveTeaType(m);
        if (matType.toLowerCase() != _selectedTeaTypeFilter.toLowerCase()) {
          return false;
        }
      }

      if (_materialSearchQuery.trim().isNotEmpty) {
        final q = _materialSearchQuery.trim().toLowerCase();
        final matchCode = m.code.toLowerCase().contains(q);
        final matchDesc = m.description.toLowerCase().contains(q);
        final matchVendor = m.vendorName.toLowerCase().contains(q);
        if (!matchCode && !matchDesc && !matchVendor) {
          return false;
        }
      }

      return true;
    }).toList();
  }

  Future<void> _loadFifoLots(String code) async {
    setState(() => _isLoadingLots = true);
    try {
      final lots = await ref.read(teaConsumptionRepositoryProvider).fetchMaterialFifoLots(code);
      if (mounted) {
        setState(() {
          _fifoLots = lots;
          _isLoadingLots = false;
          if (lots.isNotEmpty) {
            _lotNoController.text = lots.first.lotNo;
          } else {
            _lotNoController.text = AppDateFormatter.formatDayOfYearLot(DateTime.now());
          }
        });
      }
    } catch (e) {
      if (mounted) setState(() => _isLoadingLots = false);
    }
  }

  void _selectMaterial(TeaTransferredMaterial mat) {
    setState(() {
      _selectedMaterial = mat;
      if (!_isCtcSelected) {
        _isDriverPowder = false;
        _operatorController.text = 'Tea Operator';
      }
      _recalculate();
    });
    _loadFifoLots(mat.code);
  }

  void _applyQuickConsumed(double qty) {
    if (_selectedMaterial == null) return;
    final opening = _selectedMaterial!.currentBalance;
    final finalQty = qty.clamp(0.0, opening);
    _consumedQtyController.text = QuantityFormatter.formatClean(finalQty);
    _recalculate();
  }

  void _recalculate() {
    final openingBalance = _selectedMaterial?.currentBalance ?? 0.0;
    final consumed = double.tryParse(_consumedQtyController.text.trim()) ?? 0.0;
    final expected = (openingBalance - consumed).clamp(0.0, double.infinity);

    setState(() {
      _expectedRemaining = expected;
    });
  }

  Future<void> _submit() async {
    if (_isSaving) return;
    if (!_formKey.currentState!.validate()) return;
    if (_selectedMaterial == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Please select an eligible Tea material.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    if (_selectedMaterial!.currentBalance <= 0.0001) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('Selected material has zero available stock in Tea Department.'),
          backgroundColor: AppColors.danger,
        ),
      );
      return;
    }

    final openingBalance = _selectedMaterial!.currentBalance;
    final consumed = double.tryParse(_consumedQtyController.text.trim()) ?? 0.0;
    final remaining = (openingBalance - consumed).clamp(0.0, double.infinity);

    setState(() => _isSaving = true);
    try {
      String auditNotes = _notesController.text.trim();
      final resolvedType = _resolveTeaType(_selectedMaterial!);
      final vendorText = _selectedMaterial!.vendorName.isNotEmpty && _selectedMaterial!.vendorName != 'N/A'
          ? 'Vendor: ${_selectedMaterial!.vendorName}'
          : '';

      final effectiveLot = _lotNoController.text.trim().isNotEmpty
          ? _lotNoController.text.trim()
          : (_isDriverPowder ? 'DRIVER-LOT' : AppDateFormatter.formatDayOfYearLot(DateTime.now()));

      final driverName = _driverNameController.text.trim();
      String typePrefix;
      if (_isDriverPowder) {
        final driverLabel = driverName.isNotEmpty ? ' | Driver: $driverName' : '';
        typePrefix = '[DRIVER POWDER] Free CTC tea given to driver: ${QuantityFormatter.formatClean(consumed)} ${_selectedMaterial!.units}$driverLabel';
      } else {
        typePrefix = '[Tea: $resolvedType | Lot: $effectiveLot${vendorText.isNotEmpty ? ' | $vendorText' : ''}]';
      }

      if (auditNotes.isEmpty) {
        auditNotes = typePrefix;
      } else {
        auditNotes = '$typePrefix | $auditNotes';
      }

      final effectiveOperator = _isDriverPowder
          ? (driverName.isNotEmpty ? 'Driver: $driverName' : 'Driver Allowance')
          : (_operatorController.text.trim().isNotEmpty ? _operatorController.text.trim() : 'Tea Operator');

      final newEntry = TeaConsumptionModel(
        id: 0,
        date: DateTime.now(),
        createdAt: DateTime.now(),
        updatedAt: DateTime.now(),
        materialCode: _selectedMaterial!.code,
        description: _selectedMaterial!.description,
        category: 'TEA',
        department: 'TEA',
        unit: _selectedMaterial!.units,
        takenQty: openingBalance,
        balanceQty: remaining,
        consumedQty: consumed,
        operatorName: effectiveOperator,
        shift: 'Day Shift',
        status: 'CLOSED',
        notes: auditNotes,
        lotNo: effectiveLot,
        isDriverPowder: _isDriverPowder,
        driverName: driverName,
      );

      await ref.read(teaConsumptionRepositoryProvider).createEntry(newEntry);
      widget.onSaved();

      if (mounted) {
        Navigator.pop(context);
        final successMsg = _isDriverPowder
            ? 'Recorded: Gave ${QuantityFormatter.formatClean(consumed)} ${_selectedMaterial!.units} free tea to driver. Remaining CTC Bulk: ${QuantityFormatter.formatClean(remaining)} ${_selectedMaterial!.units}.'
            : 'Recorded: Consumed ${QuantityFormatter.formatClean(consumed)} ${_selectedMaterial!.units} of ${_selectedMaterial!.description}. Remaining: ${QuantityFormatter.formatClean(remaining)} ${_selectedMaterial!.units}.';
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(successMsg),
            backgroundColor: _isDriverPowder ? const Color(0xFFD97706) : AppColors.success,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() => _isSaving = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Failed to save consumption record: $e'),
            backgroundColor: AppColors.danger,
            behavior: SnackBarBehavior.floating,
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final validMaterials = widget.transferredMaterials.where((m) => m.currentBalance > 0.0001).toList();
    final filtered = _filteredMaterials;
    final openingBalance = _selectedMaterial?.currentBalance ?? 0.0;
    final unit = _selectedMaterial?.units ?? 'kg';

    int ctcCount = 0;
    int greenCount = 0;
    int orthodoxCount = 0;
    int otherCount = 0;
    for (final m in validMaterials) {
      final t = _resolveTeaType(m).toLowerCase();
      if (t == 'green') {
        greenCount++;
      } else if (t == 'orthodox') {
        orthodoxCount++;
      } else if (t == 'ctc') {
        ctcCount++;
      } else {
        otherCount++;
      }
    }

    return Scaffold(
      backgroundColor: const Color(0xFF0B132B),
      appBar: AppBar(
        backgroundColor: const Color(0xFF0F172A),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
          onPressed: () => Navigator.pop(context),
        ),
        title: Text(
          'Record Tea Consumption',
          style: GoogleFonts.inter(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.white),
        ),
      ),
      body: AmbientBackground(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // ── 1. TEA TYPE SELECTOR BAR (Simple, Clean Chips) ─────────────
                _buildTeaTypeSelector(
                  allCount: validMaterials.length,
                  ctcCount: ctcCount,
                  greenCount: greenCount,
                  orthodoxCount: orthodoxCount,
                  otherCount: otherCount,
                ),
                const SizedBox(height: 12),

                // ── 2. MATERIAL & VENDOR SELECTOR ─────────────────────────────
                _buildMaterialVendorSelector(filtered),
                const SizedBox(height: 12),

                // ── 3. ACTIVE STOCK SUMMARY CARD ──────────────────────────────
                if (_selectedMaterial != null) ...[
                  _buildSelectedMaterialCard(_selectedMaterial!),
                  const SizedBox(height: 12),
                  _buildFifoLotCard(_selectedMaterial!),
                  const SizedBox(height: 12),
                ],

                // ── 3C. DRIVER POWDER (FREE TO DRIVER) OPTION (CTC ONLY) ───────
                if (_isCtcSelected) ...[
                  _buildDriverPowderOptionCard(),
                  const SizedBox(height: 12),
                ],

                // ── 4. SIMPLE CONSUMPTION INPUT CARD ──────────────────────────
                _buildSimpleConsumptionCard(openingBalance, unit),
                const SizedBox(height: 12),

                // ── 5. OPERATOR & NOTES (COMPACT) ─────────────────────────────
                _buildOperatorAndNotesCard(),
                const SizedBox(height: 20),

                // ── 6. SAVE BUTTON ────────────────────────────────────────────
                _buildBottomActionButton(),
                const SizedBox(height: 28),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 1. TEA TYPE SELECTOR WIDGET
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildTeaTypeSelector({
    required int allCount,
    required int ctcCount,
    required int greenCount,
    required int orthodoxCount,
    required int otherCount,
  }) {
    final types = [
      {'key': 'All', 'label': 'All', 'count': allCount},
      {'key': 'CTC', 'label': 'CTC', 'count': ctcCount},
      {'key': 'Green', 'label': 'Green', 'count': greenCount},
      {'key': 'Orthodox', 'label': 'Orthodox', 'count': orthodoxCount},
      {'key': 'Other', 'label': 'Other', 'count': otherCount},
    ];

    return SingleChildScrollView(
      scrollDirection: Axis.horizontal,
      child: Row(
        children: types.map((item) {
          final key = item['key'] as String;
          final label = item['label'] as String;
          final count = item['count'] as int;
          final isSelected = _selectedTeaTypeFilter == key;

          return Padding(
            padding: const EdgeInsets.only(right: 6),
            child: ChoiceChip(
              label: Text(
                '$label ($count)',
                style: TextStyle(
                  fontSize: 12,
                  fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                  color: isSelected ? Colors.white : AppColors.textMuted,
                ),
              ),
              selected: isSelected,
              selectedColor: const Color(0xFF10B981).withValues(alpha: 0.35),
              backgroundColor: const Color(0xFF0F172A),
              side: BorderSide(
                color: isSelected ? const Color(0xFF10B981) : const Color(0xFF334155),
              ),
              visualDensity: VisualDensity.compact,
              onSelected: (_) {
                setState(() {
                  _selectedTeaTypeFilter = key;
                  final newFiltered = _filteredMaterials;
                  if (newFiltered.isNotEmpty &&
                      (_selectedMaterial == null || !newFiltered.contains(_selectedMaterial))) {
                    _selectMaterial(newFiltered.first);
                  }
                });
              },
            ),
          );
        }).toList(),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 2. MATERIAL & VENDOR SELECTOR WIDGET
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildMaterialVendorSelector(List<TeaTransferredMaterial> filteredList) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text(
                'SELECT MATERIAL & VENDOR',
                style: TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFF06B6D4)),
              ),
              Text(
                '${filteredList.length} in stock',
                style: const TextStyle(fontSize: 11, color: AppColors.textMuted),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Search inside filtered list
          TextFormField(
            style: const TextStyle(fontSize: 13, color: Colors.white),
            decoration: InputDecoration(
              hintText: 'Search material or vendor...',
              hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
              prefixIcon: const Icon(Icons.search, size: 16, color: Color(0xFF94A3B8)),
              suffixIcon: _materialSearchQuery.isNotEmpty
                  ? IconButton(
                      icon: const Icon(Icons.clear, size: 14),
                      onPressed: () {
                        setState(() {
                          _materialSearchQuery = '';
                        });
                      },
                    )
                  : null,
              filled: true,
              fillColor: const Color(0xFF020617),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
            ),
            onChanged: (val) {
              setState(() {
                _materialSearchQuery = val;
                final res = _filteredMaterials;
                if (res.isNotEmpty && (_selectedMaterial == null || !res.contains(_selectedMaterial))) {
                  _selectMaterial(res.first);
                }
              });
            },
          ),
          const SizedBox(height: 8),

          if (filteredList.isEmpty) ...[
            Container(
              padding: const EdgeInsets.all(16),
              alignment: Alignment.center,
              child: Text(
                'No materials matching "$_selectedTeaTypeFilter"',
                style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            ),
          ] else ...[
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 2),
              decoration: BoxDecoration(
                color: const Color(0xFF020617),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: const Color(0xFF334155)),
              ),
              child: DropdownButtonHideUnderline(
                child: DropdownButton<TeaTransferredMaterial>(
                  value: filteredList.contains(_selectedMaterial) ? _selectedMaterial : filteredList.first,
                  isExpanded: true,
                  dropdownColor: const Color(0xFF0F172A),
                  items: filteredList.map((m) {
                    final vendorStr = (m.vendorName.isNotEmpty && m.vendorName != 'N/A')
                        ? ' [${m.vendorName}]'
                        : '';
                    return DropdownMenuItem<TeaTransferredMaterial>(
                      value: m,
                      child: Text(
                        '${m.description} (${QuantityFormatter.formatClean(m.currentBalance)} ${m.units})$vendorStr',
                        style: const TextStyle(color: Colors.white, fontSize: 13),
                        overflow: TextOverflow.ellipsis,
                      ),
                    );
                  }).toList(),
                  onChanged: (val) {
                    if (val != null) _selectMaterial(val);
                  },
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 3. SELECTED MATERIAL CARD
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildSelectedMaterialCard(TeaTransferredMaterial mat) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF10B981).withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Expanded(
                child: Text(
                  mat.description.toUpperCase(),
                  style: GoogleFonts.inter(fontSize: 14, fontWeight: FontWeight.bold, color: Colors.white),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
              const SizedBox(width: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF10B981),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  _resolveTeaType(mat).toUpperCase(),
                  style: const TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Colors.black),
                ),
              ),
            ],
          ),
          const SizedBox(height: 4),

          // Vendor name (prominently displayed)
          Row(
            children: [
              const Icon(Icons.storefront_rounded, size: 13, color: AppColors.secondary),
              const SizedBox(width: 4),
              Expanded(
                child: Text(
                  mat.vendorName.isNotEmpty && mat.vendorName != 'N/A'
                      ? 'Vendor: ${mat.vendorName}'
                      : 'Vendor: N/A',
                  style: const TextStyle(fontSize: 11, color: AppColors.secondary, fontWeight: FontWeight.w600),
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // Available Stock Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              const Text('Available Stock:', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
              Text(
                '${QuantityFormatter.formatClean(mat.currentBalance)} ${mat.units}',
                style: GoogleFonts.jetBrainsMono(
                  fontSize: 16,
                  fontWeight: FontWeight.w900,
                  color: const Color(0xFF10B981),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 3B. LOT NUMBER & FIFO SELECTION CARD
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildFifoLotCard(TeaTransferredMaterial mat) {
    final todayDoy = AppDateFormatter.formatDayOfYearLot(DateTime.now());

    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF06B6D4).withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          // Header
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  const Icon(Icons.confirmation_number_outlined, size: 16, color: Color(0xFF06B6D4)),
                  const SizedBox(width: 6),
                  Text(
                    'LOT NUMBER (DAY OF YEAR)',
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 0.5,
                      color: const Color(0xFF94A3B8),
                    ),
                  ),
                ],
              ),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                decoration: BoxDecoration(
                  color: const Color(0xFF06B6D4).withValues(alpha: 0.15),
                  borderRadius: BorderRadius.circular(4),
                ),
                child: Text(
                  'Today: Day $todayDoy',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 10,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF06B6D4),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),

          // FIFO Lots Suggestion Chips (Oldest First)
          if (_isLoadingLots)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 6),
              child: Row(
                children: [
                  SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2, color: Color(0xFF06B6D4))),
                  SizedBox(width: 8),
                  Text('Loading FIFO lots...', style: TextStyle(fontSize: 11, color: AppColors.textMuted)),
                ],
              ),
            )
          else if (_fifoLots.isNotEmpty) ...[
            Text(
              'Received Lots (FIFO order — oldest recommended):',
              style: GoogleFonts.inter(fontSize: 11, color: AppColors.textMuted),
            ),
            const SizedBox(height: 6),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: _fifoLots.map((lot) {
                final isSelected = _lotNoController.text.trim() == lot.lotNo.trim();
                return InkWell(
                  onTap: () {
                    setState(() {
                      _lotNoController.text = lot.lotNo;
                    });
                  },
                  borderRadius: BorderRadius.circular(8),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                    decoration: BoxDecoration(
                      color: isSelected
                          ? const Color(0xFF06B6D4).withValues(alpha: 0.25)
                          : const Color(0xFF1E293B),
                      borderRadius: BorderRadius.circular(8),
                      border: Border.all(
                        color: isSelected ? const Color(0xFF06B6D4) : const Color(0xFF334155),
                      ),
                    ),
                    child: Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        if (lot.isOldestFifo) ...[
                          const Icon(Icons.star_rounded, size: 13, color: Color(0xFFF59E0B)),
                          const SizedBox(width: 3),
                        ],
                        Text(
                          'Lot ${lot.lotNo}',
                          style: GoogleFonts.jetBrainsMono(
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                            color: isSelected ? const Color(0xFF06B6D4) : Colors.white,
                          ),
                        ),
                        const SizedBox(width: 4),
                        Text(
                          '(${QuantityFormatter.formatClean(lot.availableQty)} ${lot.uom})',
                          style: TextStyle(
                            fontSize: 10,
                            color: isSelected ? Colors.white70 : AppColors.textMuted,
                          ),
                        ),
                        if (lot.isOldestFifo) ...[
                          const SizedBox(width: 4),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                            decoration: BoxDecoration(
                              color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(3),
                            ),
                            child: const Text(
                              'FIFO',
                              style: TextStyle(fontSize: 8, fontWeight: FontWeight.w900, color: Color(0xFFF59E0B)),
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                );
              }).toList(),
            ),
            const SizedBox(height: 10),
          ],

          // Text Field for Lot Number
          TextFormField(
            controller: _lotNoController,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 14,
              fontWeight: FontWeight.bold,
              color: Colors.white,
            ),
            decoration: InputDecoration(
              filled: true,
              fillColor: const Color(0xFF090D16),
              prefixIcon: const Icon(Icons.tag_rounded, size: 18, color: Color(0xFF06B6D4)),
              hintText: 'e.g. $todayDoy (Day of Year)',
              hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF1E293B)),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF1E293B)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFF06B6D4)),
              ),
            ),
            validator: (v) {
              if (v == null || v.trim().isEmpty) {
                return 'Please enter or select a Lot Number';
              }
              return null;
            },
          ),
          const SizedBox(height: 4),
          Text(
            'Lot number is based on the Day of the Year (e.g. 001 - 366). Oldest lots are prioritized in FIFO order.',
            style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF64748B)),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 3C. DRIVER POWDER (FREE TO DRIVER) OPTION CARD
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildDriverPowderOptionCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: _isDriverPowder
            ? const Color(0xFFF59E0B).withValues(alpha: 0.12)
            : const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: _isDriverPowder
              ? const Color(0xFFF59E0B)
              : const Color(0xFF334155),
          width: _isDriverPowder ? 1.5 : 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(6),
                    decoration: BoxDecoration(
                      color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                      borderRadius: BorderRadius.circular(6),
                    ),
                    child: const Icon(Icons.local_shipping_rounded, size: 16, color: Color(0xFFF59E0B)),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'FREE TEA TO DRIVER (DRIVER POWDER)',
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          fontWeight: FontWeight.bold,
                          color: const Color(0xFFF59E0B),
                          letterSpacing: 0.4,
                        ),
                      ),
                      Text(
                        'CTC Bulk allowance recorded for driver',
                        style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFF94A3B8)),
                      ),
                    ],
                  ),
                ],
              ),
              Switch.adaptive(
                value: _isDriverPowder,
                activeColor: const Color(0xFFF59E0B),
                onChanged: (val) {
                  setState(() {
                    _isDriverPowder = val;
                    if (val) {
                      _operatorController.text = 'Driver Allowance';
                      if (_lotNoController.text.isEmpty) {
                        _lotNoController.text = 'DRIVER-LOT';
                      }
                    } else {
                      _operatorController.text = 'Tea Operator';
                      _lotNoController.text = AppDateFormatter.formatDayOfYearLot(DateTime.now());
                    }
                  });
                },
              ),
            ],
          ),
          if (_isDriverPowder) ...[
            const SizedBox(height: 10),
            TextFormField(
              controller: _driverNameController,
              style: const TextStyle(fontSize: 13, color: Colors.white),
              decoration: InputDecoration(
                labelText: 'Driver Name / Vehicle No. (Optional)',
                labelStyle: const TextStyle(fontSize: 12, color: Color(0xFFF59E0B)),
                hintText: 'e.g. Driver Ramesh / Vehicle TN 43 A 1234',
                hintStyle: const TextStyle(fontSize: 12, color: Color(0xFF64748B)),
                prefixIcon: const Icon(Icons.person_pin_rounded, size: 18, color: Color(0xFFF59E0B)),
                filled: true,
                fillColor: const Color(0xFF020617),
                contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: BorderSide(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(8),
                  borderSide: const BorderSide(color: Color(0xFFF59E0B)),
                ),
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'This quantity will be deducted directly from CTC Bulk stock and tagged as Driver Powder.',
              style: GoogleFonts.inter(fontSize: 10, color: const Color(0xFFF59E0B)),
            ),
          ],
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 4. SIMPLE CONSUMPTION INPUT CARD (No cut-off, No duplicate inputs!)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildSimpleConsumptionCard(double openingBalance, String unit) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFFF59E0B).withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                _isDriverPowder ? 'DRIVER POWDER QUANTITY (FREE TO DRIVER) *' : 'QUANTITY TO CONSUME *',
                style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold, color: Color(0xFFF59E0B)),
              ),
              if (_isDriverPowder)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                  decoration: BoxDecoration(
                    color: const Color(0xFFF59E0B).withValues(alpha: 0.2),
                    borderRadius: BorderRadius.circular(4),
                  ),
                  child: const Text(
                    'DRIVER ALLOWANCE',
                    style: TextStyle(fontSize: 9, fontWeight: FontWeight.bold, color: Color(0xFFF59E0B)),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 6),
          TextFormField(
            controller: _consumedQtyController,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            style: GoogleFonts.jetBrainsMono(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold),
            decoration: InputDecoration(
              hintText: _isDriverPowder ? 'Enter free powder given to driver' : 'Enter quantity to take',
              hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 13),
              suffixText: unit,
              suffixStyle: const TextStyle(color: Color(0xFFF59E0B), fontWeight: FontWeight.bold),
              filled: true,
              fillColor: const Color(0xFF020617),
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFF59E0B)),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(8),
                borderSide: const BorderSide(color: Color(0xFFF59E0B), width: 1.5),
              ),
            ),
            onChanged: (_) => _recalculate(),
            validator: (val) {
              if (val == null || val.trim().isEmpty) return 'Enter quantity';
              final num = double.tryParse(val.trim());
              if (num == null || num <= 0) return 'Must be > 0';
              if (num > (openingBalance + 0.0001)) {
                return 'Cannot exceed stock (${QuantityFormatter.formatClean(openingBalance)} $unit)';
              }
              return null;
            },
          ),
          const SizedBox(height: 8),

          // Quick Quantity Buttons
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildQuickButton('+5 $unit', () {
                  final cur = double.tryParse(_consumedQtyController.text.trim()) ?? 0.0;
                  _applyQuickConsumed(cur + 5);
                }),
                _buildQuickButton('+10 $unit', () {
                  final cur = double.tryParse(_consumedQtyController.text.trim()) ?? 0.0;
                  _applyQuickConsumed(cur + 10);
                }),
                _buildQuickButton('+25 $unit', () {
                  final cur = double.tryParse(_consumedQtyController.text.trim()) ?? 0.0;
                  _applyQuickConsumed(cur + 25);
                }),
                _buildQuickButton('+50 $unit', () {
                  final cur = double.tryParse(_consumedQtyController.text.trim()) ?? 0.0;
                  _applyQuickConsumed(cur + 50);
                }),
                _buildQuickButton('Use All', () {
                  _applyQuickConsumed(openingBalance);
                }, isPrimary: true),
              ],
            ),
          ),
          const SizedBox(height: 10),

          // Live Remaining Balance Indicator
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            decoration: BoxDecoration(
              color: const Color(0xFF020617),
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF334155)),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                const Text(
                  'Remaining Stock After Take:',
                  style: TextStyle(fontSize: 11, color: AppColors.textMuted),
                ),
                Text(
                  '${QuantityFormatter.formatClean(_expectedRemaining)} $unit',
                  style: GoogleFonts.jetBrainsMono(
                    fontSize: 14,
                    fontWeight: FontWeight.bold,
                    color: const Color(0xFF38BDF8),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildQuickButton(String label, VoidCallback onTap, {bool isPrimary = false}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
          decoration: BoxDecoration(
            color: isPrimary
                ? const Color(0xFFF59E0B).withValues(alpha: 0.25)
                : const Color(0xFF1E293B),
            borderRadius: BorderRadius.circular(6),
            border: Border.all(
              color: isPrimary ? const Color(0xFFF59E0B) : const Color(0xFF334155),
            ),
          ),
          child: Text(
            label,
            style: GoogleFonts.jetBrainsMono(
              fontSize: 11,
              fontWeight: FontWeight.bold,
              color: isPrimary ? const Color(0xFFF59E0B) : Colors.white,
            ),
          ),
        ),
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 5. OPERATOR & NOTES (COMPACT)
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildOperatorAndNotesCard() {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: const Color(0xFF0F172A),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: const Color(0xFF334155)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text('OPERATOR / PERSON *', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
          const SizedBox(height: 4),
          TextFormField(
            controller: _operatorController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Worker name',
              filled: true,
              fillColor: const Color(0xFF020617),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
            ),
            validator: (val) => val == null || val.trim().isEmpty ? 'Required' : null,
          ),
          const SizedBox(height: 8),

          const Text('NOTES (OPTIONAL)', style: TextStyle(fontSize: 10, fontWeight: FontWeight.bold, color: AppColors.textMuted)),
          const SizedBox(height: 4),
          TextFormField(
            controller: _notesController,
            style: const TextStyle(color: Colors.white, fontSize: 13),
            decoration: InputDecoration(
              hintText: 'Remarks / Batch notes',
              hintStyle: const TextStyle(color: Color(0xFF64748B), fontSize: 12),
              filled: true,
              fillColor: const Color(0xFF020617),
              contentPadding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
              border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: const BorderSide(color: Color(0xFF334155))),
            ),
          ),
        ],
      ),
    );
  }

  // ─────────────────────────────────────────────────────────────────────────
  // 6. SAVE BUTTON
  // ─────────────────────────────────────────────────────────────────────────
  Widget _buildBottomActionButton() {
    return SizedBox(
      width: double.infinity,
      height: 48,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          backgroundColor: const Color(0xFF10B981),
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
          elevation: 3,
        ),
        onPressed: _isSaving ? null : _submit,
        child: _isSaving
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
              )
            : Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.check_circle_rounded, size: 18),
                  const SizedBox(width: 8),
                  Text(
                    'Confirm & Record Consumption',
                    style: GoogleFonts.inter(fontWeight: FontWeight.bold, fontSize: 14),
                  ),
                ],
              ),
      ),
    );
  }
}
