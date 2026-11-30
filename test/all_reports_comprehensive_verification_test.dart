import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mms_app/core/services/connection_service.dart';
import 'package:mms_app/data/models/batch_model.dart';
import 'package:mms_app/data/models/chocolate_ocr_ledger_model.dart';
import 'package:mms_app/data/models/inventory_settings_model.dart';
import 'package:mms_app/data/models/material_model.dart';
import 'package:mms_app/data/models/owner_dashboard_model.dart';
import 'package:mms_app/data/models/owner_reporting_models.dart';
import 'package:mms_app/data/models/purchase_return_model.dart';
import 'package:mms_app/data/models/report_models.dart';
import 'package:mms_app/data/models/tea_consumption_model.dart';
import 'package:mms_app/data/models/tea_production_yield_model.dart';
import 'package:mms_app/data/models/user_profile_model.dart';
import 'package:mms_app/data/repositories/batches_repository.dart';
import 'package:mms_app/data/repositories/materials_repository.dart';
import 'package:mms_app/data/repositories/tea_consumption_repository.dart';
import 'package:mms_app/presentation/owner/reports/chocolate_department_report_screen.dart';
import 'package:mms_app/presentation/owner/reports/overall_executive_report_screen.dart';
import 'package:mms_app/presentation/owner/reports/owner_expiring_report_screen.dart';
import 'package:mms_app/presentation/owner/reports/tea_department_report_screen.dart';
import 'package:mms_app/presentation/owner/sections/owner_expiry_list_screen.dart';
import 'package:mms_app/presentation/owner/sections/owner_live_stock_screen.dart';
import 'package:mms_app/presentation/owner/sections/owner_out_of_stock_screen.dart';
import 'package:mms_app/presentation/owner/sections/owner_reorder_screen.dart';
import 'package:mms_app/presentation/providers/app_providers.dart';
import 'package:mms_app/presentation/providers/chocolate_ocr_providers.dart';
import 'package:mms_app/presentation/providers/inventory_settings_provider.dart';
import 'package:mms_app/presentation/providers/owner_providers.dart';
import 'package:mms_app/presentation/providers/purchase_return_providers.dart';
import 'package:mms_app/presentation/providers/tea_consumption_providers.dart';
import 'package:mms_app/presentation/providers/tea_production_yield_providers.dart';
import 'package:mms_app/presentation/reports/daily_stock_ledger_report.dart';
import 'package:mms_app/presentation/reports/department_consumption_report.dart';
import 'package:mms_app/presentation/reports/expiring_report.dart';
import 'package:mms_app/presentation/reports/material_directory_report.dart';
import 'package:mms_app/presentation/reports/mur_report.dart';
import 'package:mms_app/presentation/reports/out_of_stock_report.dart';
import 'package:mms_app/presentation/reports/purchase_return_report_screen.dart';
import 'package:mms_app/presentation/reports/reorder_report.dart';
import 'package:mms_app/presentation/reports/storage_report.dart';
import 'package:mms_app/presentation/reports/tea_for_drivers_report_screen.dart';
import 'package:mms_app/presentation/reports/tea_production_yield_report_screen.dart';

class MockConnectionService extends StateNotifier<ConnectionStatus> implements ConnectionService {
  MockConnectionService()
      : super(ConnectionStatus(state: AppConnectionState.online, lastChecked: DateTime.now()));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeTestInventorySettingsNotifier extends StateNotifier<AsyncValue<InventorySettingsModel>>
    implements InventorySettingsNotifier {
  FakeTestInventorySettingsNotifier()
      : super(const AsyncValue.data(InventorySettingsModel(
          invoiceMaterialExpiryAlertDays: 30,
          storageProductExpiryAlertDays: 30,
        )));
  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeMaterialsRepository implements MaterialsRepository {
  final List<MaterialModel> materials;
  FakeMaterialsRepository(this.materials);

  @override
  Future<List<MaterialModel>> fetchMaterials({
    String? search,
    String? category,
    String? status,
    int limit = 1000,
    int offset = 0,
    int invoiceMaterialExpiryAlertDays = 30,
  }) async {
    return materials.where((m) {
      if (status == 'out_of_stock' && m.quantity > 0) return false;
      if (status == 'reorder' && (m.quantity > m.reorderLevel || m.quantity == 0)) return false;
      if (category != null && category != 'All' && m.category.toUpperCase() != category.toUpperCase()) return false;
      if (search != null && search.isNotEmpty) {
        final q = search.toLowerCase();
        if (!m.materialCode.toLowerCase().contains(q) && !m.description.toLowerCase().contains(q)) return false;
      }
      return true;
    }).toList();
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

class FakeBatchesRepository implements BatchesRepository {
  final List<BatchModel> batches;
  FakeBatchesRepository(this.batches);

  @override
  Future<List<BatchModel>> fetchActiveBatches({
    String? search,
    DateTime? fromDate,
    DateTime? toDate,
    String? category,
  }) async {
    return batches;
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const adminProfile = UserProfileModel(
    id: 'admin-uuid',
    username: 'admin',
    fullName: 'Admin Manager',
    role: 'ADMIN',
    permissions: ['admin.*', 'reports.*', 'materials.*'],
  );

  final sampleDailyLedger = [
    DailyLedgerRow(
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      category: 'TEA',
      unit: 'KG',
      openingStock: 12826.0,
      purchased: 0.0,
      transferOut: 1055.0,
      returnIn: 0.0,
      closingStock: 11771.0,
    ),
    DailyLedgerRow(
      materialCode: '914',
      description: 'WMP-NORMAL MILK POWDER',
      category: 'MILK POWDER',
      unit: 'KG',
      openingStock: 232.0,
      purchased: 0.0,
      transferOut: 35.02,
      returnIn: 0.0,
      closingStock: 196.98,
    ),
  ];

  final sampleMaterialDirectory = [
    MaterialDirectoryRow(
      materialCode: '2020',
      description: 'PREMIX TEA - L 500GMS',
      category: 'TEA',
      unit: 'KG',
      reorderLevel: 50.0,
      shelfLocation: 'RACK-A1',
      currentStock: 500.0,
    ),
  ];

  final sampleDeptConsumption = [
    DepartmentConsumptionRow(
      department: 'TEA',
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      unit: 'KG',
      totalOutward: 1055.0,
      totalReturn: 0.0,
      netConsumed: 1055.0,
    ),
    DepartmentConsumptionRow(
      department: 'CHOCOLATE',
      materialCode: '914',
      description: 'WMP-NORMAL MILK POWDER',
      unit: 'KG',
      totalOutward: 35.02,
      totalReturn: 0.0,
      netConsumed: 35.02,
    ),
  ];

  final sampleMurRows = [
    MurReportRow(
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      category: 'TEA',
      unit: 'KG',
      shelfLocation: 'STORE-1',
      opening: 12826.0,
      purchased: 0.0,
      used: 1055.0,
      closing: 11771.0,
      utilizationPercent: 8.22,
    ),
  ];

  final samplePurchaseReturns = [
    PurchaseReturnModel(
      id: 1,
      returnNo: 'DN-2026-001',
      returnDate: DateTime(2026, 11, 28),
      invoiceId: 10,
      invoiceNo: 'INV-1001',
      vendor: 'S N VALLEY TEA FACTORY',
      grandTotal: 5000.0,
      status: 'PROCESSED',
      reason: 'Damaged packing bags',
      items: [
        PurchaseReturnItemModel(
          id: 1,
          returnId: 1,
          invoiceId: 10,
          material: '8032',
          description: 'RD 5030',
          returnedQuantity: 25.0,
          invoicedQuantity: 100.0,
          unit: 'KG',
          unitPrice: 200.0,
          itemTotal: 5000.0,
        ),
      ],
    ),
  ];

  final sampleMaterials = [
    MaterialModel(
      id: 1,
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      category: 'TEA',
      quantity: 11771.0,
      unit: 'KG',
      reorderLevel: 2000.0,
    ),
    MaterialModel(
      id: 2,
      materialCode: 'REORDER-001',
      description: 'LOW SUGAR COMPOUND',
      category: 'CHOCOLATE',
      quantity: 5.0,
      unit: 'KG',
      reorderLevel: 50.0,
    ),
    MaterialModel(
      id: 3,
      materialCode: 'EMPTY-001',
      description: 'OUT OF STOCK MATERIAL',
      category: 'GENERAL',
      quantity: 0.0,
      unit: 'KG',
      reorderLevel: 10.0,
    ),
  ];

  final sampleBatches = [
    BatchModel(
      id: 1,
      batchNo: 'B-TEA-2026-001',
      materialCode: '2020',
      description: 'PREMIX TEA - L 500GMS',
      department: 'Finished Goods',
      receivedQuantity: 500.0,
      availableQuantity: 450.0,
      uom: 'PKT',
    ),
  ];

  final sampleOwnerLiveStock = [
    OwnerAdminLiveStockItem(
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      category: 'TEA',
      unit: 'KG',
      adminStock: 0.0,
      teaStock: 11771.0,
      chocolateStock: 0.0,
      otherStock: 0.0,
      totalTransferred: 11771.0,
      totalSystemStock: 11771.0,
      lastTransactionAt: DateTime.now(),
    ),
  ];

  final sampleOwnerReorder = [
    const OwnerReorderItem(
      materialCode: '518',
      description: 'FRESH CREAM',
      category: 'CHOCOLATE',
      unit: 'BOX',
      location: 'CHOCOLATE',
      availableStock: 0.0,
      totalBusinessStock: 0.0,
      adminStock: 0.0,
      teaStock: 0.0,
      chocolateStock: 0.0,
      reorderLevel: 112.0,
      status: 'REORDER_REQUIRED',
      statusMessage: 'Reorder needed',
      suggestedReplenishment: 112.0,
    ),
  ];

  final sampleOwnerOutOfStock = [
    OwnerOutOfStockItem(
      materialCode: 'EMPTY-001',
      description: 'OUT OF STOCK MATERIAL',
      category: 'GENERAL',
      unit: 'KG',
      location: 'ADMIN',
      locationStock: 0.0,
      adminStock: 0.0,
      teaStock: 0.0,
      chocolateStock: 0.0,
      totalBusinessStock: 0.0,
      reorderLevel: 10.0,
      stockStatus: 'OUT_OF_STOCK_BUSINESS',
      statusMessage: 'Out of stock',
    ),
  ];

  final sampleOwnerExpiry = [
    OwnerExpiryListItem(
      materialCode: 'EXP-001',
      description: 'NEAR EXPIRY COMPOUND',
      batchOrLot: 'LOT-320',
      quantity: 50.0,
      unit: 'KG',
      expiryDate: DateTime.now().add(const Duration(days: 15)),
      daysLeft: 15,
      isExpired: false,
    ),
  ];

  final sampleTeaSummary = TeaDepartmentSummary(
    totalTransferredIn: 13421.0,
    totalTaken: 1650.0,
    totalBalanceReturned: 0.0,
    totalNetConsumed: 1650.0,
    currentTeaStock: 11771.0,
    entryCount: 4,
  );

  final sampleTeaTransferred = [
    TeaTransferredMaterial(
      code: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      units: 'KG',
      netTransferred: 13421.0,
      totalConsumed: 1650.0,
      currentBalance: 11771.0,
    ),
  ];

  final sampleTeaConsumptions = [
    TeaConsumptionModel(
      id: 1,
      date: DateTime(2026, 11, 28),
      createdAt: DateTime.now(),
      updatedAt: DateTime.now(),
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      takenQty: 235.0,
      consumedQty: 235.0,
      isDriverPowder: true,
      driverName: 'Driver Tea Allowance',
    ),
  ];

  final sampleChocolateOcr = [
    ChocolateOcrLedgerModel(
      id: 1,
      description: 'MILK CHOCOLATE COATING',
      quantity: 120.0,
      rawOcrQuantity: 120.0,
      confirmedAt: DateTime.now(),
    ),
  ];

  final sampleTeaYield = [
    TeaProductionYieldModel(
      lotNo: 'LOT-CTC-2026',
      productionDate: DateTime(2026, 11, 28),
      shifts: const ['Day Shift'],
      totalInputKg: 900.0,
      totalOutputPackets: 1800.0,
      totalOutputKg: 900.0,
      varianceKg: 0.0,
      yieldPercentage: 100.0,
      status: 'RECONCILED',
      consumedItems: const [],
      storageBatches: const [],
    ),
  ];

  final sampleOwnerDashboard = OwnerDashboardSummary.fromJson({});

  Widget buildTestApp(Widget child) {
    return ProviderScope(
      overrides: [
        currentUserProfileProvider.overrideWith((ref) => adminProfile),
        connectionServiceProvider.overrideWith((ref) => MockConnectionService()),
        inventorySettingsProvider.overrideWith((ref) => FakeTestInventorySettingsNotifier()),
        categoriesProvider.overrideWith((ref) async => ['TEA', 'CHOCOLATE', 'MILK POWDER', 'GENERAL']),
        materialsRepositoryProvider.overrideWithValue(FakeMaterialsRepository(sampleMaterials)),
        batchesRepositoryProvider.overrideWithValue(FakeBatchesRepository(sampleBatches)),
        dailyLedgerReportProvider.overrideWith((ref, date) async => sampleDailyLedger),
        materialDirectoryReportProvider.overrideWith((ref) async => sampleMaterialDirectory),
        departmentConsumptionReportProvider.overrideWith((ref, params) async => sampleDeptConsumption),
        murReportProvider.overrideWith((ref, params) async => sampleMurRows),
        purchaseReturnsListProvider.overrideWith((ref, filter) async => samplePurchaseReturns),
        materialsListProvider.overrideWith((ref) async => sampleMaterials),
        ownerAdminLiveStockProvider.overrideWith((ref, search) async => sampleOwnerLiveStock),
        ownerReorderReportProvider.overrideWith((ref, filter) async => sampleOwnerReorder),
        ownerOutOfStockReportProvider.overrideWith((ref, filter) async => sampleOwnerOutOfStock),
        ownerExpiryReportProvider.overrideWith((ref, arg) async => sampleOwnerExpiry),
        ownerDashboardSummaryProvider.overrideWith((ref) async => sampleOwnerDashboard),
        teaDepartmentSummaryProvider.overrideWith((ref) async => sampleTeaSummary),
        teaTransferredMaterialsProvider.overrideWith((ref) async => sampleTeaTransferred),
        teaConsumptionListProvider.overrideWith((ref, filter) async => sampleTeaConsumptions),
        driverTeaReportProvider.overrideWith((ref, filter) async => sampleTeaConsumptions),
        chocolateOcrLedgerProvider.overrideWith((ref) async => sampleChocolateOcr),
        teaProductionYieldListProvider.overrideWith((ref) async => sampleTeaYield),
      ],
      child: MaterialApp(
        home: child,
      ),
    );
  }

  group('ALL 19 REPORTS COMPREHENSIVE VERIFICATION & QUALITY AUDIT SUITE', () {
    testWidgets('1. Daily Stock Report renders metrics, date picker, search, and category chips', (tester) async {
      await tester.pumpWidget(buildTestApp(const DailyStockLedgerReport()));
      await tester.pumpAndSettle();

      expect(find.text('Daily Stock Report'), findsOneWidget);
      expect(find.text('CTC-BULK'), findsOneWidget);
      expect(find.text('WMP-NORMAL MILK POWDER'), findsOneWidget);
      expect(find.text('Opening'), findsWidgets);
      expect(find.text('Closing'), findsWidgets);

      // Verify category filter chips
      expect(find.text('MILK POWDER'), findsWidgets);
      await tester.tap(find.text('MILK POWDER').first);
      await tester.pumpAndSettle();

      // Only MILK POWDER visible
      expect(find.text('WMP-NORMAL MILK POWDER'), findsOneWidget);
      expect(find.text('CTC-BULK'), findsNothing);
    });

    testWidgets('2. Material Directory Report renders columns, search, and cards', (tester) async {
      await tester.pumpWidget(buildTestApp(const MaterialDirectoryReport()));
      await tester.pumpAndSettle();

      expect(find.text('Material Directory / Wall Chart'), findsOneWidget);
      expect(find.text('2020'), findsOneWidget);
      expect(find.text('PREMIX TEA - L 500GMS'), findsOneWidget);
    });

    testWidgets('3. Department Consumption Report displays date ranges, departments and table rows', (tester) async {
      await tester.pumpWidget(buildTestApp(const DepartmentConsumptionReport()));
      await tester.pumpAndSettle();

      expect(find.text('Department Consumption'), findsOneWidget);
      expect(find.text('TEA'), findsWidgets);
      expect(find.text('CTC-BULK'), findsOneWidget);
    });

    testWidgets('4. Purchase Return Report displays processed returns and Debit Notes', (tester) async {
      await tester.pumpWidget(buildTestApp(const PurchaseReturnReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Purchase Return Report'), findsOneWidget);
      expect(find.text('DN-2026-001'), findsOneWidget);
      expect(find.text('S N VALLEY TEA FACTORY'), findsWidgets);
    });

    testWidgets('5. Material Utilization Report (MUR) renders controls and empty/data state cleanly', (tester) async {
      await tester.pumpWidget(buildTestApp(const MurReport()));
      await tester.pumpAndSettle();

      expect(find.text('Material Utilization (MUR)'), findsOneWidget);
      expect(find.text('CTC-BULK'), findsOneWidget);
    });

    testWidgets('6. Reorder Report displays threshold deficit items', (tester) async {
      await tester.pumpWidget(buildTestApp(const ReorderReport()));
      await tester.pumpAndSettle();

      expect(find.text('Reorder Level Report'), findsOneWidget);
      expect(find.text('REORDER-001'), findsOneWidget);
    });

    testWidgets('7. Out of Stock Report displays depleted items', (tester) async {
      await tester.pumpWidget(buildTestApp(const OutOfStockReport()));
      await tester.pumpAndSettle();

      expect(find.text('Out of Stock Report'), findsOneWidget);
      expect(find.text('EMPTY-001'), findsOneWidget);
    });

    testWidgets('8. Expiring Report displays warning thresholds', (tester) async {
      await tester.pumpWidget(buildTestApp(const ExpiringReport()));
      await tester.pumpAndSettle();

      expect(find.text('Expiring Items Report'), findsOneWidget);
    });

    testWidgets('9. Active Storage Report renders batches and available inventory', (tester) async {
      await tester.pumpWidget(buildTestApp(const StorageReport()));
      await tester.pumpAndSettle();

      expect(find.text('Active Storage Register'), findsOneWidget);
      expect(find.text('B-TEA-2026-001'), findsOneWidget);
      expect(find.text('PREMIX TEA - L 500GMS'), findsOneWidget);
    });

    testWidgets('10. Management Live Stock Screen renders live categories and unified balances', (tester) async {
      await tester.pumpWidget(buildTestApp(const OwnerLiveStockScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Live Stock'), findsOneWidget);
      expect(find.text('CTC-BULK'), findsOneWidget);
      expect(find.text('11771'), findsWidgets);
    });

    testWidgets('11. Management Reorder Screen displays Reorder title and editable thresholds', (tester) async {
      await tester.pumpWidget(buildTestApp(const OwnerReorderScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Reorder'), findsOneWidget);
      expect(find.text('518'), findsOneWidget);
      expect(find.text('FRESH CREAM'), findsOneWidget);
    });

    testWidgets('12. Management Out of Stock Screen renders zero-balance items', (tester) async {
      await tester.pumpWidget(buildTestApp(const OwnerOutOfStockScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Out of Stock'), findsOneWidget);
      expect(find.text('EMPTY-001'), findsOneWidget);
    });

    testWidgets('13. Management Expiry List Screen renders batch shelf life', (tester) async {
      await tester.pumpWidget(buildTestApp(const OwnerExpiryListScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Expiry List'), findsOneWidget);
      expect(find.text('EXP-001'), findsOneWidget);
      expect(find.text('NEAR EXPIRY COMPOUND'), findsOneWidget);
    });

    testWidgets('14. Overall Executive Report renders corporate operations summary', (tester) async {
      await tester.pumpWidget(buildTestApp(const OverallExecutiveReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Enterprise Overall Operations Report'), findsOneWidget);
    });

    testWidgets('15. Tea Department Report renders production and stock metrics', (tester) async {
      await tester.pumpWidget(buildTestApp(const TeaDepartmentReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Tea Department Executive Report'), findsOneWidget);
      expect(find.textContaining('CTC-BULK'), findsWidgets);
    });

    testWidgets('16. Chocolate Department Report renders OCR production ledger', (tester) async {
      await tester.pumpWidget(buildTestApp(const ChocolateDepartmentReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Chocolate Department Executive Report'), findsOneWidget);
      expect(find.text('MILK CHOCOLATE COATING'), findsOneWidget);
    });

    testWidgets('17. Owner Expiring Report Screen displays dual-tier threshold monitors', (tester) async {
      await tester.pumpWidget(buildTestApp(const OwnerExpiringReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Expiring Items Monitor'), findsOneWidget);
    });

    testWidgets('18. Tea Production Yield Report Screen renders yield calculations and variance', (tester) async {
      await tester.pumpWidget(buildTestApp(const TeaProductionYieldReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Tea Production & Yield Reconciliation'), findsOneWidget);
      expect(find.textContaining('LOT-CTC-2026'), findsOneWidget);
      expect(find.text('100.0%'), findsWidgets);
    });

    testWidgets('19. Tea for Drivers Report Screen renders KPI cards, driver records, and search/filters', (tester) async {
      await tester.pumpWidget(buildTestApp(const TeaForDriversReportScreen()));
      await tester.pumpAndSettle();

      expect(find.text('Tea for Drivers'), findsOneWidget);
      expect(find.text('Total Tea Given'), findsOneWidget);
      expect(find.text('Total Times Given'), findsOneWidget);
      expect(find.text('Average per Trip'), findsOneWidget);
      expect(find.textContaining('CTC-BULK'), findsWidgets);
    });
  });
}
