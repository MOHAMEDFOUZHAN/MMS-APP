import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../../core/config/supabase_config.dart';
import '../../core/errors/app_exception.dart';
import '../../core/utils/text_standardizer.dart';
import '../models/tea_store_house_model.dart';

class TeaStoreHouseRepository {
  SupabaseClient get _client => SupabaseConfig.client;

  /// Fetch live inventory summary exclusively for Assam Tea
  Future<TeaStoreHouseSummary> fetchSummary({String? materialCode}) async {
    try {
      final params = <String, dynamic>{};
      if (materialCode != null && materialCode.trim().isNotEmpty) {
        params['p_material_code'] = materialCode.trim();
      }

      final response = await _client.rpc('get_tea_store_house_summary', params: params);
      if (response is Map) {
        return TeaStoreHouseSummary.fromJson(Map<String, dynamic>.from(response));
      }
      throw AppException('Invalid server response format for store house summary');
    } catch (e) {
      debugPrint('Error fetching tea store house summary: $e');
      throw AppException.from(e);
    }
  }

  /// Fetch chronological transaction history for Assam Tea Store House
  Future<List<TeaStoreHouseTransaction>> fetchTransactions({
    String? materialCode,
    String? search,
    String? type,
    DateTime? fromDate,
    DateTime? toDate,
    int limit = 100,
    int offset = 0,
  }) async {
    try {
      final params = <String, dynamic>{
        'p_limit': limit,
        'p_offset': offset,
      };

      if (materialCode != null && materialCode.trim().isNotEmpty && materialCode != 'ALL') {
        params['p_material_code'] = materialCode.trim();
      }
      if (search != null && search.trim().isNotEmpty) {
        params['p_search'] = TextStandardizer.collapseSpaces(search);
      }
      if (type != null && type.trim().isNotEmpty && type != 'ALL') {
        params['p_type'] = type.trim().toUpperCase();
      }
      if (fromDate != null) {
        params['p_from_date'] = fromDate.toIso8601String().split('T')[0];
      }
      if (toDate != null) {
        params['p_to_date'] = toDate.toIso8601String().split('T')[0];
      }

      final response = await _client.rpc('get_tea_store_house_transactions', params: params);
      if (response is List) {
        return response
            .map((row) => TeaStoreHouseTransaction.fromJson(Map<String, dynamic>.from(row as Map)))
            .toList();
      }
      return [];
    } catch (e) {
      debugPrint('Error fetching tea store house transactions: $e');
      throw AppException.from(e);
    }
  }

  /// Authoritatively take Assam Tea from Store House with backend stock validation
  Future<TeaStoreHouseTransaction> takeStock({
    required String materialCode,
    required double quantity,
    required String person,
    String? notes,
    String? idempotencyKey,
  }) async {
    if (quantity <= 0.0001) {
      throw AppException('Quantity taken must be greater than zero.');
    }

    final normalizedPerson = TextStandardizer.normalizeBusinessText(person);
    if (normalizedPerson.isEmpty) {
      throw AppException('Person taking the material is required.');
    }

    final idKey = idempotencyKey ??
        'tk_sh_${materialCode}_${DateTime.now().millisecondsSinceEpoch}';

    try {
      final response = await _client.rpc('take_tea_store_house_stock', params: {
        'p_material_code': materialCode.trim(),
        'p_quantity': quantity,
        'p_person': normalizedPerson,
        'p_notes': notes != null ? TextStandardizer.normalizeBusinessText(notes) : null,
        'p_idempotency_key': idKey,
      });

      if (response is Map) {
        return TeaStoreHouseTransaction.fromJson(Map<String, dynamic>.from(response));
      }
      throw AppException('Failed to record stock take transaction.');
    } catch (e) {
      debugPrint('Error taking tea store house stock: $e');
      throw AppException.from(e);
    }
  }
}

