import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:laundry_manager/booking.dart';
import 'package:laundry_manager/laundry.dart';
import 'package:laundry_manager/models.dart';

void main() {
  setUpAll(() => initializeDateFormatting());

  // No settings loaded: Arabic is the default language and the built-in
  // message wording is used.
  test('pickup confirmation and reminder fill every field', () {
    final a = Appointment(
      start: DateTime(2026, 12, 9, 16, 5),
      name: 'Ali',
      phone: '0500000000',
      address: 'Al Malqa, Riyadh',
      staffName: 'Sami',
      orderId: 42,
      kind: 'delivery',
    );
    final confirm = bookingMessage(a);
    final remind = bookingMessage(a, reminder: true);
    for (final m in [confirm, remind]) {
      expect(m, contains('Ali'));
      expect(m, contains('2026/12/09'));
      expect(m, contains('16:05'));
      expect(m, contains('Al Malqa, Riyadh'));
      expect(m, isNot(contains('{')));
      expect(m, isNot(contains('kind_')));
    }
    expect(confirm, isNot(remind));
  });

  test('a trip without an address leaves no gaps', () {
    final m = bookingMessage(Appointment(start: DateTime(2026, 1, 2, 9), name: 'Mona'));
    expect(m, isNot(contains('{')));
    expect(m, isNot(contains('  ')));
    expect(m, isNot(endsWith(' ')));
  });

  test('order ready and received messages fill every field', () {
    final s = Sale(
      id: 42,
      date: DateTime(2026, 12, 9, 10),
      partyName: 'Huda',
      subtotal: 30,
      total: 30,
      paid: 10,
      pieces: 6,
      rack: 'B-12',
      dueAt: DateTime(2026, 12, 11, 18),
    );
    final ready = orderMessage(s);
    expect(ready, contains('Huda'));
    expect(ready, contains('00042'));
    expect(ready, contains('20'), reason: 'still due');
    expect(ready, isNot(contains('{')));
    final received = orderMessage(s, key: 'received_msg');
    expect(received, contains('6'));
    expect(received, contains('2026/12/11'));
    expect(received, isNot(contains('{')));
  });

  test('trip end time and map round trip', () {
    final a = Appointment(
        start: DateTime(2026, 12, 9, 23, 30),
        minutes: 45,
        name: 'X',
        staffId: 2,
        orderId: 4,
        address: 'Olaya',
        reminded: true,
        kind: 'delivery');
    expect(a.end, DateTime(2026, 12, 10, 0, 15));
    final b = Appointment.fromMap({...a.toMap(), 'id': 5, 'staff_name': 'Sami'});
    expect(b.id, 5);
    expect(b.minutes, 45);
    expect(b.staffId, 2);
    expect(b.staffName, 'Sami');
    expect(b.orderId, 4);
    expect(b.address, 'Olaya');
    expect(b.reminded, isTrue);
    expect(b.status, 'booked');
    expect(b.kind, 'delivery');
    expect(b.open, isTrue);
    expect(Appointment.fromMap({'start': '2026-01-01T08:00:00.000'}).kind, 'pickup');
  });

  test('a sale line keeps its service, note, staff member and commission rate', () {
    final it = SaleItem(
        name: 'Thobe', qty: 3, price: 6, cost: 0, service: 'dry_clean', note: 'white, ink stain', staffId: 3, commissionPct: 12.5);
    final back = SaleItem.fromMap({...it.toMap(), 'staff_name': 'Sara'});
    expect(back.service, 'dry_clean');
    expect(back.note, 'white, ink stain');
    expect(back.staffId, 3);
    expect(back.commissionPct, 12.5);
    expect(back.staffName, 'Sara');
  });

  test('a garment has a price per service', () {
    final p = Product(name: 'Suit', price: 0, priceDry: 30, priceIron: 12);
    expect(p.isGarment, isTrue);
    expect(p.offered, ['dry_clean', 'iron']);
    expect(p.priceOf('dry_clean'), 30);
    expect(p.priceOf('wash_iron'), 0);
    final back = Product.fromMap({...p.toMap(), 'id': 1});
    expect(back.priceDry, 30);
    expect(back.priceIron, 12);
    expect(Product(name: 'Starch', price: 2).isGarment, isFalse);
    expect(Product(name: 'Detergent', price: 90, trackStock: true).isGarment, isFalse);
  });

  test('the order moves through the board', () {
    Sale o(String st, {bool delivery = false}) =>
        Sale(date: DateTime(2026), subtotal: 1, total: 1, paid: 1, status: st, delivery: delivery);
    expect(o('received').nextStatus, 'washing');
    expect(o('washing').nextStatus, 'ready');
    expect(o('ready').nextStatus, 'delivered', reason: 'collected at the counter');
    expect(o('ready', delivery: true).nextStatus, 'out');
    expect(o('out', delivery: true).nextStatus, 'delivered');
    expect(o('delivered').nextStatus, isNull);
    final late = Sale(date: DateTime(2026), subtotal: 1, total: 1, paid: 0, dueAt: DateTime(2026, 1, 2));
    expect(late.isLate(DateTime(2026, 1, 3)), isTrue);
    expect(late.isLate(DateTime(2026, 1, 1)), isFalse);
    expect(Sale(id: 7, date: DateTime(2026), subtotal: 0, total: 0, paid: 0).ticket, '00007');
  });

  test('service codes for tags', () {
    expect(serviceCode('wash_iron'), 'W+I');
    expect(serviceCode('dry_clean'), 'DC');
    expect(serviceCode(null), '');
  });
}
