import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import '../models/tea_production_yield_model.dart';

final teaProductionYieldRepositoryProvider = Provider<TeaProductionYieldRepository>((ref) {
  return TeaProductionYieldRepository(Supabase.instance.client);
});

class TeaProductionYieldKpis {
  final int totalLots;
  final double totalInputKg;
  final double totalOutputPackets;
  final double totalOutputKg;
  final double totalVarianceKg;
  final double averageYieldPercentage;

  const TeaProductionYieldKpis({
    required this.totalLots,
    required this.totalInputKg,
    required this.totalOutputPackets,
    required this.totalOutputKg,
    required this.totalVarianceKg,
    required this.averageYieldPercentage,
  });

  factory TeaProductionYieldKpis.fromRows(List<TeaProductionYieldModel> rows) {
    if (rows.isEmpty) {
      return const TeaProductionYieldKpis(
        totalLots: 0,
        totalInputKg: 0,
        totalOutputPackets: 0,
        totalOutputKg: 0,
        totalVarianceKg: 0,
        averageYieldPercentage: 0,
      );
    }
    double input = 0;
    double packets = 0;
    double output = 0;
    for (final r in rows) {
      input += r.totalInputKg;
      packets += r.totalOutputPackets;
      output += r.totalOutputKg;
    }
    final variance = input - output;
    final avgYield = input > 0 ? (output / input) * 100 : 0.0;

    return TeaProductionYieldKpis(
      totalLots: rows.length,
      totalInputKg: input,
      totalOutputPackets: packets,
      totalOutputKg: output,
      totalVarianceKg: variance,
      averageYieldPercentage: avgYield,
    );
  }
}

class TeaProductionYieldRepository {
  final SupabaseClient _client;

  TeaProductionYieldRepository(this._client);

  Future<List<TeaProductionYieldModel>> fetchYieldReport({
    DateTime? fromDate,
    DateTime? toDate,
    String? lotNo,
  }) async {
    try {
      final params = <String, dynamic>{
        'p_from_date': fromDate != null ? fromDate.toIso8601String().split('T')[0] : null,
        'p_to_date': toDate != null ? toDate.toIso8601String().split('T')[0] : null,
        'p_lot_no': (lotNo != null && lotNo.trim().isNotEmpty) ? lotNo.trim() : null,
      };

      final response = await _client.rpc('get_tea_production_yield_report', params: params);
      final list = (response as List<dynamic>? ?? [])
          .map((r) => TeaProductionYieldModel.fromJson(Map<String, dynamic>.from(r as Map)))
          .toList();
      return list;
    } catch (e) {
      debugPrint('Error fetching tea production yield report: $e');
      rethrow;
    }
  }
}
