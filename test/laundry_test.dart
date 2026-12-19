import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:laundry_manager/app_state.dart';
import 'package:laundry_manager/db.dart';
import 'package:laundry_manager/laundry.dart';
import 'package:laundry_manager/models.dart';
import 'package:laundry_manager/print_docs.dart';
import 'package:laundry_manager/samples.dart';
import 'package:laundry_manager/screens/sell.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The order's life on a real SQLite file: taking it, paying on collection,
/// prepaid credit, the board, cancelling, and the cart's sums.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Party huda;

  setUpAll(() async {
    await initializeDateFormatting();
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('laundry');
    Db.overridePath = '${dir.path}/laundry.db';
    await app.load();
    await app.set('lang', 'en');
    await app.set('sound', '0');
    await addSamplePriceList();
    huda = Party(kind: 'C', name: 'Huda', phone: '0551234567', address: 'Al Malqa');
    await Db.saveParty(huda);
  });

  Future<Party> customer() async => (await Db.party(huda.id!))!;

  Sale order({double total = 30, double paid = 0, String method = 'credit', DateTime? due}) => Sale(
        date: DateTime.now(),
        partyId: huda.id,
        subtotal: total,
        total: total,
        paid: paid,
        method: method,
        dueAt: due,
        items: [
          SaleItem(productId: 1, name: 'Thobe', qty: 3, price: 6, cost: 0, service: 'wash_iron'),
          SaleItem(productId: 2, name: 'Shirt', qty: 2, price: 5, cost: 0, service: 'iron', note: 'starch'),
          SaleItem(name: 'Stain removal', qty: 1, price: 2, cost: 0),
        ],
      );

  test('the sample price list has garments, kilos, extras and supplies', () async {
    final all = await Db.products();
    expect(all.where((p) => p.isGarment).length, greaterThan(15));
    expect(all.any((p) => (p.unit ?? '') == 'kg'), isTrue);
    expect((await Db.products(supplies: true)).every((p) => p.trackStock), isTrue);
    expect(await Db.categories(), contains('Household'));
  });

  test('an order paid on collection: the customer owes it until then', () async {
    final id = await Db.saveSale(order());
    final s = (await Db.sale(id))!;
    expect(s.pieces, 5, reason: 'garments only, not the extra');
    expect(s.status, 'received');
    expect(s.items[1].note, 'starch');
    expect((await customer()).balance, 30);

    await Db.setOrderStatus(id, 'washing');
    await Db.setOrderStatus(id, 'ready');
    expect((await Db.sale(id))!.readyAt, isNotNull);
    await Db.payOrder(id, 50, 'cash'); // more than due: only the due is taken
    final paid = (await Db.sale(id))!;
    expect(paid.paid, 30);
    expect(paid.due, 0);
    expect((await customer()).balance, 0);
    await Db.setOrderStatus(id, 'delivered');
    final done = (await Db.sale(id))!;
    expect(done.deliveredAt, isNotNull);
    expect(done.open, isFalse);
    expect(await Db.collected(DateTime(2000), DateTime(2100)), greaterThanOrEqualTo(30));
  });

  test('prepaid credit pays orders and the bonus is credit too', () async {
    await Db.topUp(huda.id!, 100, 20);
    expect((await customer()).credit, 120);
    // Paid from credit at drop-off.
    final a = await Db.saveSale(order(total: 30, paid: 30, method: 'wallet'));
    expect((await Db.sale(a))!.due, 0);
    expect((await customer()).credit, 90);
    // Left to pay, then paid from credit at collection.
    final b = await Db.saveSale(order(total: 40));
    expect((await customer()).credit, 50, reason: 'the debt nets against the credit');
    await Db.payOrder(b, 40, 'wallet');
    expect((await Db.sale(b))!.due, 0);
    expect((await customer()).credit, 50, reason: 'already counted');
    // Cancelling the wallet order gives the credit back.
    await Db.voidSale(a);
    expect((await customer()).credit, 80);
    await Db.voidSale(b);
    expect((await customer()).credit, 120);
    final ledger = await Db.partyLedger(await customer());
    expect(ledger.where((r) => r['type'] == 'topup').length, 1);
    expect(ledger.where((r) => r['type'] == 'bonus').length, 1);
  });

  test('the board counts and finds orders', () async {
    final late = await Db.saveSale(order(due: DateTime.now().subtract(const Duration(hours: 2))));
    final ready = await Db.saveSale(order());
    await Db.setOrderStatus(ready, 'ready');
    await Db.setRack(ready, 'B-12');
    final b = await Db.board();
    expect(b.late, greaterThanOrEqualTo(1));
    expect(b.ready, greaterThanOrEqualTo(1));
    expect(b.received, greaterThanOrEqualTo(1));
    final inShop = await Db.orders(statuses: ['received', 'washing']);
    expect(inShop.first.id, late, reason: 'late orders first');
    expect((await Db.orders(q: '0551234567')).length, greaterThanOrEqualTo(2));
    expect((await Db.orders(q: 'B-12')).single.id, ready);
    expect((await Db.orderByCode('ORD$ready'))?.id, ready);
    expect((await Db.orderByCode(ticketOf(ready)))?.id, ready);
    expect(await Db.orderByCode('nothing'), isNull);
  });

  test('cancelling an order reverses its debt and cancels its delivery', () async {
    final before = (await customer()).balance;
    final id = await Db.saveSale(order(total: 25, paid: 5, method: 'cash'));
    await Db.saveAppointment(Appointment(start: DateTime.now(), name: 'Huda', kind: 'delivery', orderId: id));
    expect((await customer()).balance, before + 20);
    await Db.voidSale(id);
    expect((await customer()).balance, before);
    expect((await Db.orderAppointments(id)).single.status, 'cancelled');
  });

  test('a customer is found by phone, whatever its format', () async {
    expect((await Db.customerByPhone('+966 55 123 4567'))?.id, huda.id);
    expect(await Db.customerByPhone('+966 55 123 4567', except: huda.id), isNull);
  });

  test('the cart: express on garments, delivery, discount and tax', () async {
    await app.set('express_pct', '50');
    await app.set('tax_mode', 'exclusive');
    await app.set('tax_rate', '15');
    final thobe = Product(id: 1, name: 'Thobe', price: 6, priceDry: 12, priceIron: 3);
    final starch = Product(id: 99, name: 'Starch', price: 2);
    final c = Cart();
    c.add(thobe, service: 'wash_iron', qty: 2);
    c.add(thobe, service: 'wash_iron');
    c.add(thobe, service: 'dry_clean');
    c.add(starch);
    expect(c.lines.length, 3, reason: 'same item and service merge');
    expect(c.pieces, 4);
    expect(c.itemsTotal, 6 * 3 + 12 + 2);
    c.express = true;
    expect(c.expressFee, 15, reason: 'half of the garments, not the starch');
    c.delivery = true;
    c.deliveryFee = 10;
    expect(c.subtotal, 32 + 15 + 10);
    c.discountPct = true;
    c.discountValue = 10;
    expect(c.discount, 3.2);
    expect(c.total, r2((57 - 3.2) * 1.15));
    final items = c.items();
    expect(items.where((i) => i.service == null).length, 3, reason: 'starch, express and delivery lines');
    expect(items.fold(0.0, (a, i) => a + i.total), c.subtotal);
    await app.set('tax_mode', 'none');
  });

  test('promised time: rounded up to the hour, express sooner', () async {
    await app.set('ready_hours', '48');
    await app.set('express_hours', '6');
    final t = DateTime(2026, 12, 7, 10, 20);
    expect(promisedAt(t), DateTime(2026, 12, 9, 11));
    expect(promisedAt(t, express: true), DateTime(2026, 12, 7, 17));
    expect(promisedAt(DateTime(2026, 12, 7, 10)), DateTime(2026, 12, 9, 10));
  });

  test('the customer statement builds', () async {
    final pdf = await statementPdf(await customer());
    expect(String.fromCharCodes(pdf.sublist(0, 5)), '%PDF-');
  });
}
