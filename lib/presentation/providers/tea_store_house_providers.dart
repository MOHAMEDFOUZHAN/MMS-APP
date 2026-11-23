import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/tea_store_house_model.dart';
import '../../data/repositories/tea_store_house_repository.dart';

final teaStoreHouseRepositoryProvider = Provider<TeaStoreHouseRepository>((ref) {
  return TeaStoreHouseRepository();
});

/// Currently selected Assam Tea material code ('ALL' or specific code like '2007')
final teaStoreHouseSelectedMaterialProvider = StateProvider<String?>((ref) => null);

/// Filter configuration for transaction history
@immutable
class TeaStoreHouseFilter {
  final String? materialCode;
  final String? search;
  final String? type;
  final DateTime? fromDate;
  final DateTime? toDate;

  const TeaStoreHouseFilter({
    this.materialCode,
    this.search,
    this.type,
    this.fromDate,
    this.toDate,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is TeaStoreHouseFilter &&
          runtimeType == other.runtimeType &&
          materialCode == other.materialCode &&
          search == other.search &&
          type == other.type &&
          fromDate == other.fromDate &&
          toDate == other.toDate;

  @override
  int get hashCode => Object.hash(materialCode, search, type, fromDate, toDate);
}

/// Active filter provider
final teaStoreHouseFilterProvider = StateProvider<TeaStoreHouseFilter>((ref) {
  return const TeaStoreHouseFilter();
});

/// Summary of Assam Tea Store House
final teaStoreHouseSummaryProvider =
    FutureProvider.autoDispose.family<TeaStoreHouseSummary, String?>((ref, materialCode) async {
  final repo = ref.watch(teaStoreHouseRepositoryProvider);
  return repo.fetchSummary(materialCode: materialCode);
});

/// Transaction history provider
final teaStoreHouseTransactionsProvider =
    FutureProvider.autoDispose.family<List<TeaStoreHouseTransaction>, TeaStoreHouseFilter>((ref, filter) async {
  final repo = ref.watch(teaStoreHouseRepositoryProvider);
  return repo.fetchTransactions(
    materialCode: filter.materialCode,
    search: filter.search,
    type: filter.type,
    fromDate: filter.fromDate,
    toDate: filter.toDate,
  );
});

