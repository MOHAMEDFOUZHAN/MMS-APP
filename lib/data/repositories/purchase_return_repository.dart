import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_config.dart';
import '../../core/errors/app_exception.dart';
import '../../core/services/device_id_service.dart';
import '../../core/utils/text_standardizer.dart';
import '../models/purchase_return_model.dart';

class PurchaseReturnRepository {
  PurchaseReturnRepository();

  SupabaseClient get _client => SupabaseConfig.client;

  /// Fetch list of purchase returns with search and date range filters
  Future<List<PurchaseReturnModel>> fetchPurchaseReturns({
    String? search,
    DateTime? fromDate,
    DateTime? toDate,
    String? vendor,
    int limit = 50,
    int offset = 0,
  }) async {
    try {
      var query = _client.from('purchase_returns').select('*, purchase_return_items(*)');

      if (fromDate != null) {
        query = query.gte('return_date', fromDate.toIso8601String().split('T')[0]);
      }
      if (toDate != null) {
        query = query.lte('return_date', toDate.toIso8601String().split('T')[0]);
      }
      if (vendor != null && vendor.isNotEmpty && vendor != 'All') {
        query = query.eq('vendor', vendor);
      }

      if (search != null && search.trim().isNotEmpty) {
        final term = TextStandardizer.collapseSpaces(search);
        query = query.or('return_no.ilike.%$term%,invoice_no.ilike.%$term%,vendor.ilike.%$term%,brand.ilike.%$term%,reason.ilike.%$term%');
      }

      final response = await query
          .order('return_date', ascending: false)
          .order('id', ascending: false)
          .range(offset, offset + limit - 1);

      return (response as List<dynamic>)
          .map((json) => PurchaseReturnModel.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Fetch all returns linked to a specific invoice
  Future<List<PurchaseReturnModel>> fetchReturnsForInvoice(int invoiceId) async {
    try {
      final response = await _client
          .from('purchase_returns')
          .select('*, purchase_return_items(*)')
          .eq('invoice_id', invoiceId)
          .order('return_date', ascending: false)
          .order('id', ascending: false);

      return (response as List<dynamic>)
          .map((json) => PurchaseReturnModel.fromJson(json as Map<String, dynamic>))
          .toList();
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Fetch single purchase return details
  Future<PurchaseReturnModel> fetchPurchaseReturnDetails(int returnId) async {
    try {
      final response = await _client
          .from('purchase_returns')
          .select('*, purchase_return_items(*)')
          .eq('id', returnId)
          .single();

      return PurchaseReturnModel.fromJson(response);
    } catch (e) {
      throw AppException.from(e);
    }
  }

  /// Create a purchase return (atomic RPC)
  Future<Map<String, dynamic>> createPurchaseReturn({
    required Map<String, dynamic> returnHeader,
    required List<Map<String, dynamic>> items,
    String? idempotencyKey,
  }) async {
    final deviceId = await DeviceIdService.getDeviceId();
    final idKey = idempotencyKey ??
        'IDEMP-$deviceId-PR-${DateTime.now().millisecondsSinceEpoch}-${DeviceIdService.generateUuid().substring(0, 6)}';

    final cleanHeader = Map<String, dynamic>.from(returnHeader);
    cleanHeader['idempotency_key'] = idKey;

    if (cleanHeader['return_no'] != null) {
      cleanHeader['return_no'] = TextStandardizer.normalizeBusinessText(cleanHeader['return_no'].toString());
    }
    if (cleanHeader['reason'] != null) {
      cleanHeader['reason'] = TextStandardizer.normalizeBusinessText(cleanHeader['reason'].toString());
    }
    if (cleanHeader['remarks'] != null) {
      cleanHeader['remarks'] = TextStandardizer.normalizeBusinessText(cleanHeader['remarks'].toString());
    }

    final cleanItems = items.map((item) {
      final m = Map<String, dynamic>.from(item);
      if (m['material'] != null) {
        m['material'] = TextStandardizer.normalizeCode(m['material'].toString());
      }
      if (m['description'] != null) {
        m['description'] = TextStandardizer.normalizeBusinessText(m['description'].toString());
      }
      if (m['category'] != null) {
        m['category'] = TextStandardizer.normalizeBusinessText(m['category'].toString());
      }
      if (m['unit'] != null) {
        m['unit'] = TextStandardizer.normalizeBusinessText(m['unit'].toString());
      }
      if (m['lot_no'] != null) {
        m['lot_no'] = TextStandardizer.normalizeBusinessText(m['lot_no'].toString());
      }
      return m;
    }).toList();

    try {
      final response = await _client.rpc('create_purchase_return', params: {
        'p_return': cleanHeader,
        'p_items': cleanItems,
        'p_idempotency_key': idKey,
      });

      return Map<String, dynamic>.from(response as Map);
    } catch (e) {
      throw AppException.from(e);
    }
  }
}
