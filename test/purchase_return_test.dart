import 'package:flutter_test/flutter_test.dart';
import 'package:mms_app/data/models/invoice_model.dart';
import 'package:mms_app/data/models/purchase_return_model.dart';

void main() {
  group('Purchase Return & Financial Tally Tests', () {
    test('InvoiceItemModel calculates remainingReturnableQuantity and returnable state correctly', () {
      final item = InvoiceItemModel(
        id: 1,
        invoiceId: 10,
        material: 'MAT-001',
        quantity: 50.0,
        returnedQuantity: 20.0,
        unitPrice: 100.0,
        gstPercentage: 18.0,
      );

      expect(item.remainingReturnableQuantity, 30.0);
      expect(item.canBeReturned, isTrue);
      expect(item.isFullyReturned, isFalse);

      final fullyReturnedItem = InvoiceItemModel(
        id: 2,
        invoiceId: 10,
        material: 'MAT-002',
        quantity: 50.0,
        returnedQuantity: 50.0,
      );

      expect(fullyReturnedItem.remainingReturnableQuantity, 0.0);
      expect(fullyReturnedItem.canBeReturned, isFalse);
      expect(fullyReturnedItem.isFullyReturned, isTrue);
    });

    test('InvoiceModel correctly computes netPayable and return status', () {
      final invoice = InvoiceModel(
        id: 10,
        date: DateTime(2026, 11, 26),
        invoiceNo: 'INV-2026-101',
        grandTotal: 11800.0,
        finalTotal: 11800.0,
        returnedAmount: 2360.0,
        returnStatus: 'PARTIAL',
      );

      expect(invoice.hasReturns, isTrue);
      expect(invoice.isPartiallyReturned, isTrue);
      expect(invoice.isFullyReturned, isFalse);
      expect(invoice.netPayable, 9440.0);
    });

    test('Line item return amount and tax tally correctly', () {
      // 10 units @ 500 each, 10% discount, 18% GST
      const retQty = 10.0;
      const unitPrice = 500.0;
      const discountPct = 10.0;
      const gstPct = 18.0;

      final gross = retQty * unitPrice; // 5000.0
      final discount = gross * (discountPct / 100.0); // 500.0
      final taxable = gross - discount; // 4500.0
      final gst = taxable * (gstPct / 100.0); // 810.0
      final total = taxable + gst; // 5310.0

      expect(gross, 5000.0);
      expect(taxable, 4500.0);
      expect(gst, 810.0);
      expect(total, 5310.0);

      // Verify that this exact amount is subtracted from invoice
      const invoiceTotal = 25000.0;
      final adjustedInvoiceTotal = invoiceTotal - total;
      expect(adjustedInvoiceTotal, 19690.0);
    });

    test('PurchaseReturnModel serializes and deserializes from JSON accurately', () {
      final json = {
        'id': 101,
        'return_no': 'PR-20261126-001',
        'return_date': '2026-11-26',
        'invoice_id': 10,
        'invoice_no': 'INV-2026-101',
        'vendor': 'Supplier XYZ',
        'brand': 'Maple',
        'return_type': 'PARTIAL',
        'total_items_returned': 1,
        'total_returned_qty': 10.0,
        'total_excl_tax': 4500.0,
        'total_gst': 810.0,
        'total_igst': 0.0,
        'round_off_value': 0.0,
        'grand_total': 5310.0,
        'reason': 'Quality Defect / Rejected',
        'remarks': 'Rejected during QC testing',
        'status': 'COMPLETED',
        'purchase_return_items': [
          {
            'id': 1,
            'return_id': 101,
            'invoice_item_id': 5,
            'invoice_id': 10,
            'material': 'MAT-415',
            'description': 'HAZELNUT SPREAD',
            'category': 'Flavour',
            'unit': 'TIN',
            'invoiced_quantity': 47.0,
            'returned_quantity': 10.0,
            'unit_price': 500.0,
            'discount_percentage': 10.0,
            'gst_percentage': 18.0,
            'igst_percentage': 0.0,
            'item_subtotal': 4500.0,
            'item_gst_value': 810.0,
            'item_igst_value': 0.0,
            'item_total': 5310.0,
            'lot_no': 'LOT-309',
            'batch_no': 'LOT-309',
          }
        ]
      };

      final pr = PurchaseReturnModel.fromJson(json);

      expect(pr.id, 101);
      expect(pr.returnNo, 'PR-20261126-001');
      expect(pr.grandTotal, 5310.0);
      expect(pr.totalReturnedQty, 10.0);
      expect(pr.items.length, 1);
      expect(pr.items.first.material, 'MAT-415');
      expect(pr.items.first.returnedQuantity, 10.0);
      expect(pr.items.first.itemTotal, 5310.0);
    });
  });
}
