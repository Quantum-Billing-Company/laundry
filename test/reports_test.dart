import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:laundry_manager/app_state.dart';
import 'package:laundry_manager/db.dart';
import 'package:laundry_manager/models.dart';
import 'package:laundry_manager/receipt.dart';
import 'package:laundry_manager/reports_data.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Every report runs its SQL against a real SQLite file with a little data.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime.now();
  final from = DateTime(now.year, now.month);
  final to = DateTime(now.year, now.month + 1);

  setUpAll(() async {
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final f = File(await Db.path());
    if (f.existsSync()) f.deleteSync();
    await app.set('lang', 'en');

    await Db.saveProduct(Product(name: 'Thobe', category: 'Men', price: 6, priceDry: 12, priceIron: 3));
    await Db.saveProduct(Product(name: 'Detergent', price: 10, cost: 6, stock: 2, lowStock: 5, trackStock: true));
    final ali = await Db.saveParty(Party(kind: 'C', name: 'Ali', phone: '0500000000'));
    final supplier = await Db.saveParty(Party(kind: 'S', name: 'Gulf Detergents'));
    final staff = await Db.saveStaff(Staff(name: 'Sara', commission: 10, salary: 3000));
    final day = DateTime(now.year, now.month, 1, 10);
    // Tax inclusive at 15 %: 115 total of which 15 tax; Ali pays 100 and owes 15.
    final id = await Db.saveSale(Sale(
      date: day,
      partyId: ali,
      staffId: staff,
      subtotal: 115,
      tax: 15,
      total: 115,
      paid: 100,
      method: 'card',
      express: true,
      expressFee: 5,
      dueAt: day.add(const Duration(days: 2)),
      items: [
        SaleItem(productId: 1, name: 'Thobe', qty: 10, price: 6, cost: 0, service: 'wash_iron', staffId: staff, commissionPct: 10),
        SaleItem(productId: 1, name: 'Thobe', qty: 3, price: 12, cost: 0, service: 'dry_clean'),
        SaleItem(productId: 2, name: 'Detergent', qty: 1, price: 14, cost: 6),
        SaleItem(name: 'Express surcharge', qty: 1, price: 5, cost: 0),
      ],
    ));
    await Db.setOrderStatus(id, 'ready');
    final voided = await Db.saveSale(Sale(date: day, subtotal: 10, total: 10, paid: 10, items: [
      SaleItem(productId: 2, name: 'Detergent', qty: 1, price: 10, cost: 6),
    ]));
    await Db.voidSale(voided);
    await Db.topUp(ali, 50, 10);
    await Db.saveAppointment(Appointment(start: day, name: 'Ali', kind: 'pickup', status: 'done', staffId: staff));
    await Db.saveExpense(Expense(date: day, category: 'Rent', amount: 50, note: 'Shop'));
    await Db.savePurchase(
        Purchase(date: day, partyId: supplier, total: 40, paid: 30, items: [PurchaseItem(productId: 2, name: 'Detergent', qty: 1, cost: 4)]),
        updateCost: false);
  });

  Map<String, String> rows(List<Section> sections) => {
        for (final s in sections)
          for (final r in s.$2) '${s.$1}/${r.$1}': r.$2,
      };

  test('every report builds, with a PDF', () async {
    for (final kind in ['financial_summary', ...reportKinds]) {
      final s = await reportSections(kind, from, to);
      expect(s, isNotEmpty, reason: kind);
      final pdf = await reportPdf(reportTitle(kind, from, to), s);
      expect(latin1.decode(pdf.sublist(0, 5)), '%PDF-', reason: kind);
    }
  });

  test('sales report leaves out voided invoices', () async {
    final r = rows(await reportSections('sales_report', from, to));
    expect(r['${tr('sales')}/${tr('invoices_count')}'], '1');
    expect(r['${tr('sales')}/${tr('due')}'], contains('15'));
    expect(r.keys, contains('${tr('by_method')}/${tr('card')} (1)'));
    expect(r.keys, contains('${tr('by_customer')}/Ali (1)'));
    expect(r['${tr('voided')}/${tr('invoices_count')}'], '1');
  });

  test('orders, services and items reports count pieces', () async {
    final o = rows(await reportSections('orders_report', from, to));
    expect(o['${tr('orders_report')}/${tr('taken_orders')}'], '1');
    expect(o['${tr('orders_report')}/${tr('pieces')}'], '13');
    expect(o.keys.any((k) => k.startsWith('${tr('not_collected')}/#')), isTrue);
    final sv = rows(await reportSections('services_report', from, to));
    expect(sv.keys.any((k) => k.contains(tr('svc_dry_clean')) && k.endsWith('(3)')), isTrue);
    final g = rows(await reportSections('garments_report', from, to));
    expect(g['${tr('garments_report')}/${tr('pieces')}'], '13');
    final c = rows(await reportSections('clients_report', from, to));
    expect(c['${tr('clients')}/${tr('topups')}'], contains('50'));
    expect(c['${tr('clients')}/${tr('bonus_given')}'], contains('10'));
  });

  test('tax, balances, expenses, purchases and stock', () async {
    final tax = rows(await reportSections('tax_report', from, to));
    expect(tax.values, contains(contains('15')));
    // Ali owed 15 and then prepaid 60: no longer a receivable.
    final recv = rows(await reportSections('receivables', from, to));
    expect(recv.keys.any((k) => k.contains('Ali')), isFalse);
    final pay = rows(await reportSections('payables', from, to));
    expect(pay.keys.any((k) => k.contains('Gulf Detergents')), isTrue);
    final exp = rows(await reportSections('expense_report', from, to));
    expect(exp.keys.any((k) => k.contains('/Rent (1)')), isTrue);
    final pur = rows(await reportSections('purchase_report', from, to));
    expect(pur.keys.any((k) => k.contains('Gulf Detergents (1)')), isTrue);
    final inv = rows(await reportSections('inventory_report', from, to));
    expect(inv.keys.any((k) => k.endsWith('/Detergent')), isTrue, reason: 'low stock');
  });
}
