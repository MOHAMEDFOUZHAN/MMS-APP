import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_config.dart';
import '../../core/errors/app_exception.dart';
import '../models/report_models.dart';

class ReportsRepository {
  SupabaseClient get _client => SupabaseConfig.client;

  /// 1. Material Directory / Wall Chart Report
  Future<List<MaterialDirectoryRow>> fetchMaterialDirectory() async {
    try {
      // Fetch locations
      final locRes = await _client.from('category_locations').select('category, location');
      final locMap = <String, String>{};
      for (final r in locRes as List<dynamic>) {
        locMap[r['category']?.toString() ?? ''] = r['location']?.toString() ?? '';
      }

      // Fetch materials
      final matRes = await _client.from('materials').select();
      final aggMap = <String, MaterialDirectoryRow>{};

      for (final r in matRes as List<dynamic>) {
        final code = r['material_code']?.toString() ?? '';
        final desc = r['description']?.toString() ?? '';
        final cat = r['category']?.toString() ?? 'General';
        final unit = r['unit']?.toString() ?? 'kg';
        final qty = (r['quantity'] as num?)?.toDouble() ?? 0.0;
        final reorder = (r['reorder_level'] as num?)?.toDouble() ?? 0.0;
        final shelf = locMap[cat] ?? 'Not Assigned';

        if (aggMap.containsKey(code)) {
          final existing = aggMap[code]!;
          aggMap[code] = MaterialDirectoryRow(
            materialCode: code,
            description: existing.description.isNotEmpty ? existing.description : desc,
            category: cat,
            unit: unit,
            currentStock: existing.currentStock + qty,
            reorderLevel: reorder > 0 ? reorder : existing.reorderLevel,
            shelfLocation: shelf,
          );
        } else {
          aggMap[code] = MaterialDirectoryRow(
            materialCode: code,
            description: desc,
            category: cat,
            unit: unit,
            currentStock: qty,
            reorderLevel: reorder,
            shelfLocation: shelf,
          );
        }
      }

      final list = aggMap.values.toList()
        ..sort((a, b) => a.materialCode.compareTo(b.materialCode));
      return list;
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// 2. Daily Stock Report
  Future<List<DailyLedgerRow>> fetchDailyStockLedger(DateTime date) async {
    try {
      final dateStr = date.toIso8601String().split('T')[0];
      final todayStr = DateTime.now().toIso8601String().split('T')[0];
      final isPastDate = dateStr.compareTo(todayStr) < 0;

      final materialsRes = await _client.from('materials').select();
      final purchasesRes = await _client
          .from('invoice_items')
          .select('material, quantity, invoices!inner(date)')
          .eq('invoices.date', dateStr);

      final transfersRes = await _client
          .from('transfers')
          .select('code, outward, return_units')
          .eq('date', dateStr);

      final purchaseReturnsRes = await _client
          .from('purchase_return_items')
          .select('material, returned_quantity, purchase_returns!inner(return_date)')
          .eq('purchase_returns.return_date', dateStr);

      final purchaseMap = <String, double>{};
      for (final p in purchasesRes as List<dynamic>) {
        final code = p['material']?.toString() ?? '';
        final q = (p['quantity'] as num?)?.toDouble() ?? 0.0;
        purchaseMap[code] = (purchaseMap[code] ?? 0.0) + q;
      }

      for (final pr in purchaseReturnsRes as List<dynamic>) {
        final code = pr['material']?.toString() ?? '';
        final retQ = (pr['returned_quantity'] as num?)?.toDouble() ?? 0.0;
        purchaseMap[code] = (purchaseMap[code] ?? 0.0) - retQ;
      }

      final transferOutMap = <String, double>{};
      final returnInMap = <String, double>{};
      for (final t in transfersRes as List<dynamic>) {
        final code = t['code']?.toString() ?? '';
        final outQty = (t['outward'] as num?)?.toDouble() ?? 0.0;
        final retQty = (t['return_units'] as num?)?.toDouble() ?? 0.0;
        transferOutMap[code] = (transferOutMap[code] ?? 0.0) + outQty;
        returnInMap[code] = (returnInMap[code] ?? 0.0) + retQty;
      }

      // If viewing a historical date, roll back movements after dateStr to derive
      // accurate Closing Stock for that date, then derive Opening Stock.
      final netAfterMap = <String, double>{};
      if (isPastDate) {
        final purchasesAfterRes = await _client
            .from('invoice_items')
            .select('material, quantity, invoices!inner(date)')
            .gt('invoices.date', dateStr);

        final purchaseReturnsAfterRes = await _client
            .from('purchase_return_items')
            .select('material, returned_quantity, purchase_returns!inner(return_date)')
            .gt('purchase_returns.return_date', dateStr);

        final transfersAfterRes = await _client
            .from('transfers')
            .select('code, outward, return_units')
            .gt('date', dateStr);

        final adjustmentsAfterRes = await _client
            .from('stock_adjustments')
            .select('material_code, operation, amount, created_at')
            .gt('created_at', '${dateStr}T23:59:59.999999');

        for (final p in purchasesAfterRes as List<dynamic>) {
          final code = p['material']?.toString() ?? '';
          final q = (p['quantity'] as num?)?.toDouble() ?? 0.0;
          netAfterMap[code] = (netAfterMap[code] ?? 0.0) + q;
        }
        for (final pr in purchaseReturnsAfterRes as List<dynamic>) {
          final code = pr['material']?.toString() ?? '';
          final retQ = (pr['returned_quantity'] as num?)?.toDouble() ?? 0.0;
          netAfterMap[code] = (netAfterMap[code] ?? 0.0) - retQ;
        }
        for (final t in transfersAfterRes as List<dynamic>) {
          final code = t['code']?.toString() ?? '';
          final outQty = (t['outward'] as num?)?.toDouble() ?? 0.0;
          final retQty = (t['return_units'] as num?)?.toDouble() ?? 0.0;
          netAfterMap[code] = (netAfterMap[code] ?? 0.0) - outQty + retQty;
        }
        for (final sa in adjustmentsAfterRes as List<dynamic>) {
          final code = sa['material_code']?.toString() ?? '';
          final op = (sa['operation']?.toString() ?? '').trim().toLowerCase();
          final amt = (sa['amount'] as num?)?.toDouble() ?? 0.0;
          netAfterMap[code] = (netAfterMap[code] ?? 0.0) + (op == 'subtract' ? -amt : amt);
        }
      }

      // Aggregate materials by code first
      final groupedMaterials = <String, ({String desc, String cat, String unit, double liveQty})>{};
      for (final m in materialsRes as List<dynamic>) {
        final code = m['material_code']?.toString() ?? '';
        final desc = m['description']?.toString() ?? '';
        final cat = m['category']?.toString() ?? 'General';
        final unit = m['unit']?.toString() ?? 'kg';
        final currQty = (m['quantity'] as num?)?.toDouble() ?? 0.0;

        if (groupedMaterials.containsKey(code)) {
          final existing = groupedMaterials[code]!;
          groupedMaterials[code] = (
            desc: existing.desc.isNotEmpty ? existing.desc : desc,
            cat: existing.cat.isNotEmpty && existing.cat != 'General' ? existing.cat : cat,
            unit: existing.unit.isNotEmpty ? existing.unit : unit,
            liveQty: existing.liveQty + currQty,
          );
        } else {
          groupedMaterials[code] = (desc: desc, cat: cat, unit: unit, liveQty: currQty);
        }
      }

      double cleanZero(double v) => v.abs() < 0.0001 ? 0.0 : v;

      final rows = groupedMaterials.entries.map((entry) {
        final code = entry.key;
        final info = entry.value;
        final pur = purchaseMap[code] ?? 0.0;
        final tOut = transferOutMap[code] ?? 0.0;
        final rIn = returnInMap[code] ?? 0.0;
        final netAfter = netAfterMap[code] ?? 0.0;

        final closingStock = cleanZero(info.liveQty - netAfter);
        // Opening + Inward - Outward + Returns = Closing  =>  Opening = Closing - Inward + Outward - Returns
        final openingStock = cleanZero(closingStock - pur + tOut - rIn);

        return DailyLedgerRow(
          materialCode: code,
          description: info.desc,
          category: info.cat,
          unit: info.unit,
          openingStock: openingStock,
          purchased: pur,
          transferOut: tOut,
          returnIn: rIn,
          closingStock: closingStock,
        );
      }).toList()
        ..sort((a, b) => a.materialCode.compareTo(b.materialCode));

      return rows;
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Inward invoice details for a specific material on a given date (or all inward for that date)
  Future<List<DailyInwardDetail>> fetchInwardDetails({
    required DateTime date,
    String? materialCode,
  }) async {
    try {
      final dateStr = date.toIso8601String().split('T')[0];
      var query = _client.from('invoice_items').select(
        'id, invoice_id, material, quantity, unit, unit_price, lot_no, batch_no, invoices!inner(id, invoice_no, date, vendor, remarks)',
      ).eq('invoices.date', dateStr);

      if (materialCode != null && materialCode.isNotEmpty) {
        query = query.eq('material', materialCode);
      }

      final res = await query.order('id', ascending: false);
      return (res as List<dynamic>)
          .map((item) => DailyInwardDetail.fromJson(item as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// 3. Department Consumption Report
  Future<List<DepartmentConsumptionRow>> fetchDepartmentConsumption(
    DateTime fromDate,
    DateTime toDate, {
    String? department,
  }) async {
    try {
      var query = _client.from('transfers').select();

      query = query
          .gte('date', fromDate.toIso8601String().split('T')[0])
          .lte('date', toDate.toIso8601String().split('T')[0]);

      if (department != null && department.isNotEmpty && department != 'All') {
        query = query.ilike('department', department.trim());
      }

      final response = await query;
      final aggMap = <String, DepartmentConsumptionRow>{};

      for (final t in response as List<dynamic>) {
        final dept = t['department']?.toString().trim() ?? 'General';
        final code = t['code']?.toString() ?? '';
        final desc = t['description']?.toString() ?? code;
        final unit = t['units']?.toString() ?? 'kg';
        final outQty = (t['outward'] as num?)?.toDouble() ?? 0.0;
        final retQty = (t['return_units'] as num?)?.toDouble() ?? 0.0;
        final key = '$dept::$code';

        if (aggMap.containsKey(key)) {
          final existing = aggMap[key]!;
          final newOut = existing.totalOutward + outQty;
          final newRet = existing.totalReturn + retQty;
          aggMap[key] = DepartmentConsumptionRow(
            department: dept,
            materialCode: code,
            description: existing.description.isNotEmpty ? existing.description : desc,
            unit: unit,
            totalOutward: newOut,
            totalReturn: newRet,
            netConsumed: newOut - newRet,
          );
        } else {
          aggMap[key] = DepartmentConsumptionRow(
            department: dept,
            materialCode: code,
            description: desc,
            unit: unit,
            totalOutward: outQty,
            totalReturn: retQty,
            netConsumed: outQty - retQty,
          );
        }
      }

      return aggMap.values.toList()
        ..sort((a, b) => a.department.compareTo(b.department));
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// 4. Material Utilization Report (MUR) with Historical Backtracking
  Future<List<MurReportRow>> fetchMurReport({
    required DateTime startDate,
    required DateTime endDate,
    String? category,
  }) async {
    try {
      final response = await _client.rpc('get_mur_report', params: {
        'p_start_date': startDate.toIso8601String().split('T')[0],
        'p_end_date': endDate.toIso8601String().split('T')[0],
        'p_category': (category != null && category != 'All') ? category : null,
      });

      return (response as List<dynamic>)
          .map((json) => MurReportRow.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw AppException.from(e);
    }
  }
}
