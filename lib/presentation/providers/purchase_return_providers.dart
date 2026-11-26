import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../../data/models/purchase_return_model.dart';
import '../../data/repositories/purchase_return_repository.dart';

final purchaseReturnRepositoryProvider = Provider<PurchaseReturnRepository>((ref) {
  return PurchaseReturnRepository();
});

class PurchaseReturnsFilter {
  final String? search;
  final DateTime? fromDate;
  final DateTime? toDate;
  final String? vendor;

  const PurchaseReturnsFilter({
    this.search,
    this.fromDate,
    this.toDate,
    this.vendor,
  });

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is PurchaseReturnsFilter &&
          runtimeType == other.runtimeType &&
          search == other.search &&
          fromDate == other.fromDate &&
          toDate == other.toDate &&
          vendor == other.vendor;

  @override
  int get hashCode => Object.hash(search, fromDate, toDate, vendor);
}

final purchaseReturnsListProvider = FutureProvider.autoDispose.family<List<PurchaseReturnModel>, PurchaseReturnsFilter>((ref, filter) async {
  final repo = ref.watch(purchaseReturnRepositoryProvider);
  return repo.fetchPurchaseReturns(
    search: filter.search,
    fromDate: filter.fromDate,
    toDate: filter.toDate,
    vendor: filter.vendor,
  );
});

final invoiceReturnsProvider = FutureProvider.autoDispose.family<List<PurchaseReturnModel>, int>((ref, invoiceId) async {
  final repo = ref.watch(purchaseReturnRepositoryProvider);
  return repo.fetchReturnsForInvoice(invoiceId);
});

final purchaseReturnDetailsProvider = FutureProvider.autoDispose.family<PurchaseReturnModel, int>((ref, returnId) async {
  final repo = ref.watch(purchaseReturnRepositoryProvider);
  return repo.fetchPurchaseReturnDetails(returnId);
});
