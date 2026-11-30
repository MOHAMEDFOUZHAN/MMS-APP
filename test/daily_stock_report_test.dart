import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mms_app/data/models/report_models.dart';
import 'package:mms_app/presentation/providers/app_providers.dart';
import 'package:mms_app/presentation/reports/daily_stock_ledger_report.dart';

void main() {
  final sampleRows = [
    DailyLedgerRow(
      materialCode: 'CTC-BULK',
      description: 'CTC TEA (BULK)',
      category: 'TEA',
      unit: 'KG',
      openingStock: 13421.0,
      purchased: 0.0,
      transferOut: 1055.0,
      returnIn: 0.0,
      closingStock: 11771.0,
    ),
    DailyLedgerRow(
      materialCode: '2020',
      description: 'PREMIX TEA - L 500GMS',
      category: 'TEA',
      unit: 'KG',
      openingStock: 0.0,
      purchased: 500.0,
      transferOut: 0.0,
      returnIn: 0.0,
      closingStock: 500.0,
    ),
  ];

  testWidgets('DailyStockLedgerReport standalone renders on mobile without errors', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dailyLedgerReportProvider.overrideWith((ref, date) async => sampleRows),
        ],
        child: const MaterialApp(
          home: DailyStockLedgerReport(isEmbedded: false),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Daily Stock Report'), findsOneWidget);
    expect(find.text('CTC-BULK'), findsOneWidget);
  });

  testWidgets('DailyStockLedgerReport embedded renders on mobile without errors', (tester) async {
    tester.view.physicalSize = const Size(360, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          dailyLedgerReportProvider.overrideWith((ref, date) async => sampleRows),
        ],
        child: const MaterialApp(
          home: DailyStockLedgerReport(isEmbedded: true),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Daily Stock Report'), findsOneWidget);
    expect(find.text('CTC-BULK'), findsOneWidget);
  });
}
