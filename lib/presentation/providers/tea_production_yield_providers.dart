import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/tea_production_yield_model.dart';
import '../../data/repositories/tea_production_yield_repository.dart';

final teaYieldFromDateProvider = StateProvider.autoDispose<DateTime?>((ref) => null);
final teaYieldToDateProvider = StateProvider.autoDispose<DateTime?>((ref) => null);
final teaYieldLotSearchProvider = StateProvider.autoDispose<String>((ref) => '');
final teaYieldStatusFilterProvider = StateProvider.autoDispose<String>((ref) => 'ALL');

final teaProductionYieldListProvider = FutureProvider.autoDispose<List<TeaProductionYieldModel>>((ref) async {
  final repo = ref.watch(teaProductionYieldRepositoryProvider);
  final fromDate = ref.watch(teaYieldFromDateProvider);
  final toDate = ref.watch(teaYieldToDateProvider);
  final lotSearch = ref.watch(teaYieldLotSearchProvider);
  final statusFilter = ref.watch(teaYieldStatusFilterProvider);

  final allRows = await repo.fetchYieldReport(
    fromDate: fromDate,
    toDate: toDate,
    lotNo: lotSearch,
  );

  if (statusFilter == 'ALL') {
    return allRows;
  }
  return allRows.where((r) => r.status.toUpperCase() == statusFilter.toUpperCase()).toList();
});

final teaProductionYieldKpisProvider = Provider.autoDispose<TeaProductionYieldKpis>((ref) {
  final listAsync = ref.watch(teaProductionYieldListProvider);
  return listAsync.maybeWhen(
    data: (rows) => TeaProductionYieldKpis.fromRows(rows),
    orElse: () => const TeaProductionYieldKpis(
      totalLots: 0,
      totalInputKg: 0,
      totalOutputPackets: 0,
      totalOutputKg: 0,
      totalVarianceKg: 0,
      averageYieldPercentage: 0,
    ),
  );
});
