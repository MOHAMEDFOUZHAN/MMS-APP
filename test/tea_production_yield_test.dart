import 'package:flutter_test/flutter_test.dart';
import 'package:mms_app/data/models/tea_production_yield_model.dart';
import 'package:mms_app/data/repositories/tea_production_yield_repository.dart';

void main() {
  group('Tea Production Yield Model & KPI Unit Tests', () {
    test('TeaProductionYieldModel deserializes from JSON correctly', () {
      final json = {
        'lot_no': '316',
        'production_date': '2026-11-12',
        'shifts': ['Day Shift'],
        'total_input_kg': 100.0,
        'total_output_packets': 390.0,
        'total_output_kg': 97.5,
        'variance_kg': 2.5,
        'yield_percentage': 97.5,
        'status': 'RECONCILED',
        'consumed_items': [
          {
            'id': 1,
            'date': '2026-11-12',
            'material_code': '2006',
            'description': 'SREESIBBARI - ASSAM TEA',
            'tea_type': 'Assam Tea',
            'consumed_qty': 100.0,
            'unit': 'KG',
            'shift': 'Day Shift',
            'operator_name': 'Tea Lead',
            'notes': 'Optimal blend'
          }
        ],
        'storage_batches': [
          {
            'id': 101,
            'batch_no': '316',
            'material_code': '2021',
            'description': 'PREMIX TEA - 250 GM',
            'received_quantity': 390.0,
            'available_quantity': 390.0,
            'uom': 'PKT',
            'unit_weight_kg': 0.25,
            'total_weight_kg': 97.5,
            'rack_location': 'RACK-A1',
            'batch_date': '2026-11-12'
          }
        ]
      };

      final model = TeaProductionYieldModel.fromJson(json);

      expect(model.lotNo, '316');
      expect(model.totalInputKg, 100.0);
      expect(model.totalOutputPackets, 390.0);
      expect(model.totalOutputKg, 97.5);
      expect(model.varianceKg, 2.5);
      expect(model.yieldPercentage, 97.5);
      expect(model.status, 'RECONCILED');
      expect(model.isReconciled, isTrue);
      expect(model.isPendingPackaging, isFalse);
      expect(model.consumedItems.length, 1);
      expect(model.consumedItems.first.materialCode, '2006');
      expect(model.storageBatches.length, 1);
      expect(model.storageBatches.first.unitWeightKg, 0.25);
    });

    test('TeaProductionYieldKpis computes accurate totals and yield percentage', () {
      final rows = [
        TeaProductionYieldModel(
          lotNo: '315',
          productionDate: DateTime(2026, 11, 11),
          shifts: ['Day Shift'],
          totalInputKg: 50.0,
          totalOutputPackets: 196.0,
          totalOutputKg: 49.0,
          varianceKg: 1.0,
          yieldPercentage: 98.0,
          status: 'RECONCILED',
          consumedItems: [],
          storageBatches: [],
        ),
        TeaProductionYieldModel(
          lotNo: '316',
          productionDate: DateTime(2026, 11, 12),
          shifts: ['Day Shift'],
          totalInputKg: 100.0,
          totalOutputPackets: 380.0,
          totalOutputKg: 95.0,
          varianceKg: 5.0,
          yieldPercentage: 95.0,
          status: 'RECONCILED',
          consumedItems: [],
          storageBatches: [],
        ),
      ];

      final kpis = TeaProductionYieldKpis.fromRows(rows);

      expect(kpis.totalLots, 2);
      expect(kpis.totalInputKg, 150.0);
      expect(kpis.totalOutputPackets, 576.0);
      expect(kpis.totalOutputKg, 144.0);
      expect(kpis.totalVarianceKg, 6.0);
      // (144.0 / 150.0) * 100 = 96.0%
      expect(kpis.averageYieldPercentage, 96.0);
    });

    test('TeaProductionYieldKpis handles empty rows safely without division by zero', () {
      final kpis = TeaProductionYieldKpis.fromRows([]);

      expect(kpis.totalLots, 0);
      expect(kpis.totalInputKg, 0.0);
      expect(kpis.totalOutputPackets, 0.0);
      expect(kpis.totalOutputKg, 0.0);
      expect(kpis.totalVarianceKg, 0.0);
      expect(kpis.averageYieldPercentage, 0.0);
    });

    test('TeaProductionYieldModel handles edge case statuses properly', () {
      final pending = TeaProductionYieldModel.fromJson({
        'lot_no': '309',
        'production_date': null,
        'shifts': [],
        'total_input_kg': 95.0,
        'total_output_packets': 0.0,
        'total_output_kg': 0.0,
        'variance_kg': 95.0,
        'yield_percentage': 0.0,
        'status': 'PENDING_PACKAGING',
        'consumed_items': [],
        'storage_batches': [],
      });
      expect(pending.isPendingPackaging, isTrue);
      expect(pending.displayStatus, 'Pending Packaging');
      expect(pending.productionDate, isNull);
      expect(pending.shifts, isEmpty);

      final highLoss = TeaProductionYieldModel.fromJson({
        'lot_no': '310',
        'production_date': '2026-11-10',
        'shifts': ['Night Shift'],
        'total_input_kg': 100.0,
        'total_output_packets': 280.0,
        'total_output_kg': 70.0,
        'variance_kg': 30.0,
        'yield_percentage': 70.0,
        'status': 'HIGH_LOSS',
        'consumed_items': [],
        'storage_batches': [],
      });
      expect(highLoss.isHighLoss, isTrue);
      expect(highLoss.displayStatus, 'High Process Loss');

      final unmatched = TeaProductionYieldModel.fromJson({
        'lot_no': '311',
        'production_date': '2026-11-11',
        'shifts': [],
        'total_input_kg': 0.0,
        'total_output_packets': 100.0,
        'total_output_kg': 50.0,
        'variance_kg': -50.0,
        'yield_percentage': 0.0,
        'status': 'UNMATCHED_STORAGE',
        'consumed_items': [],
        'storage_batches': [],
      });
      expect(unmatched.isUnmatchedStorage, isTrue);
      expect(unmatched.displayStatus, 'Storage Only (No Consumption)');
    });
  });
}
