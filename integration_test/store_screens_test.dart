// Store and website screenshots: fills a demo laundry and opens the main
// screens. Run by .github/workflows/screenshots.yml with
// --dart-define=SHOT_LANG=en or ar.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:laundry_manager/app_state.dart';
import 'package:laundry_manager/db.dart';
import 'package:laundry_manager/device.dart';
import 'package:laundry_manager/main.dart';
import 'package:laundry_manager/models.dart';
import 'package:laundry_manager/samples.dart';
import 'package:laundry_manager/update_check.dart';
import 'package:path_provider/path_provider.dart';

const lang = String.fromEnvironment('SHOT_LANG', defaultValue: 'en');
final ar = lang == 'ar';
String s(String en, String a) => ar ? a : en;

Future<void> seed() async {
  await app.set('lang', lang);
  await app.set('store_name', s('Clean & Fresh Laundry', 'مغسلة النظافة والانتعاش'));
  await app.set('country', 'SA');
  await app.set('currency', s('SAR', 'ر.س'));
  await app.set('tax_mode', 'inclusive');
  await app.set('tax_rate', '15');
  await app.set('sound', '0');
  await app.set('multi_staff', '1');
  await app.set('delivery_fee', '15');
  await addSamplePriceList();
  final products = await Db.products();
  Product p(String en, String a) => products.firstWhere((x) => x.name == s(en, a));

  final me = Staff(name: s('Huda Al-Harbi', 'هدى الحربي'), role: 'manager');
  final driver = Staff(name: s('Sami Ahmed', 'سامي أحمد'), role: 'driver');
  await Db.saveStaff(me);
  await Db.saveStaff(driver);
  await Db.saveStaff(Staff(name: s('Rafiq Islam', 'رفيق إسلام'), role: 'washer'));
  await Db.saveStaff(Staff(name: s('Joseph Cruz', 'جوزيف كروز'), role: 'presser'));
  await app.set('main_staff_id', '${me.id}');

  final clients = <Party>[];
  for (final (name, phone, address, note) in [
    (s('Omar Al-Qahtani', 'عمر القحطاني'), '0551234567', s('Al Nakheel, Riyadh', 'النخيل، الرياض'), s('Light starch on thobes', 'نشا خفيف على الثياب')),
    (s('Fatimah Al-Zahrani', 'فاطمة الزهراني'), '0559876543', s('Al Malqa, Riyadh', 'الملقا، الرياض'), null),
    (s('Al Noor Hotel', 'فندق النور'), '0503344556', s('Olaya, Riyadh', 'العليا، الرياض'), s('Fold towels, hang shirts', 'طي المناشف وتعليق القمصان')),
    (s('Khalid Al-Shehri', 'خالد الشهري'), '0541122334', null, null),
    (s('Noura Al-Otaibi', 'نورة العتيبي'), '0567788990', s('Hittin, Riyadh', 'حطين، الرياض'), null),
  ]) {
    final c = Party(kind: 'C', name: name, phone: phone, address: address, note: note);
    await Db.saveParty(c);
    clients.add(c);
  }
  await Db.topUp(clients[0].id!, 200, 20);
  await Db.saveParty(Party(kind: 'S', name: s('Gulf Detergents', 'منظفات الخليج')));

  final now = DateTime.now();
  final orders = [
    (0, 'received', true, false, [(p('Thobe', 'ثوب'), 'wash_iron', 6.0), (p('Shemagh / ghutra', 'شماغ / غترة'), 'wash_iron', 4.0)]),
    (1, 'washing', false, true, [(p('Abaya', 'عباية'), 'dry_clean', 3.0), (p('Dress', 'فستان'), 'wash_iron', 2.0)]),
    (2, 'washing', false, true, [(p('Towel', 'منشفة'), 'wash_iron', 40.0), (p('Bed sheet', 'شرشف'), 'wash_iron', 20.0)]),
    (3, 'ready', false, false, [(p('Suit (2 pieces)', 'بدلة (قطعتان)'), 'dry_clean', 1.0), (p('Shirt', 'قميص'), 'wash_iron', 5.0)]),
    (4, 'ready', false, true, [(p('Blanket (double)', 'بطانية مزدوج'), 'wash_iron', 2.0)]),
    (0, 'delivered', false, false, [(p('Thobe', 'ثوب'), 'wash_iron', 5.0)]),
  ];
  for (final (i, (c, status, express, delivery, lines)) in orders.indexed) {
    final items = [
      for (final (prod, svc, qty) in lines)
        SaleItem(productId: prod.id, name: prod.name, qty: qty, price: prod.priceOf(svc), cost: 0, service: svc),
      if (delivery) SaleItem(name: tr('delivery_fee'), qty: 1, price: 15, cost: 0),
    ];
    final total = items.fold<double>(0, (a, x) => a + x.qty * x.price);
    final tax = total - total / 1.15;
    await Db.saveSale(Sale(
      date: now.subtract(Duration(hours: 30 - i * 5)),
      partyId: clients[c].id,
      staffId: me.id,
      subtotal: total - tax,
      tax: tax,
      total: total,
      paid: status == 'delivered' ? total : (i.isEven ? total : 0),
      method: 'cash',
      status: status,
      express: express,
      delivery: delivery,
      address: delivery ? clients[c].address : null,
      rack: status == 'ready' ? 'B-${12 + i}' : null,
      dueAt: now.add(Duration(hours: express ? 4 : 20 + i * 3)),
      items: items,
    ));
  }
  final day = DateTime(now.year, now.month, now.day);
  await Db.saveAppointment(Appointment(
      start: day.add(const Duration(hours: 10)), name: clients[4].name, partyId: clients[4].id, staffId: driver.id,
      kind: 'delivery', address: clients[4].address));
  await Db.saveAppointment(Appointment(
      start: day.add(const Duration(hours: 12, minutes: 30)), name: clients[1].name, partyId: clients[1].id,
      staffId: driver.id, kind: 'pickup', address: clients[1].address));
  await Db.saveAppointment(Appointment(
      start: day.add(const Duration(hours: 17)), name: clients[2].name, partyId: clients[2].id, staffId: driver.id,
      kind: 'pickup', address: clients[2].address));
  await Db.saveExpense(Expense(date: now.subtract(const Duration(days: 1)), category: s('Detergent', 'منظفات'), amount: 420));
  await app.set('onboarded', '1');
}

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('store screens $lang', (t) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/store_shots_$lang.db');
    if (f.existsSync()) f.deleteSync();
    Db.overridePath = f.path;
    Device.overrideDir = dir.path;
    await Device.load();
    await app.load();
    await seed();

    await t.pumpWidget(const LaundryApp());
    await binding.convertFlutterSurfaceToImage();

    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await t.pump(const Duration(milliseconds: 150));
      }
    }

    var n = 0;
    Future<void> shot(String name) async {
      await settle();
      n++;
      await binding.takeScreenshot('${lang}_${n.toString().padLeft(2, '0')}_$name');
    }

    Future<void> home() async {
      navKey.currentState?.popUntil((r) => r.isFirst);
      await settle();
    }

    Future<bool> open(String label) async {
      final f = find.text(label);
      if (f.evaluate().isEmpty) return false;
      await t.tap(f.last);
      await settle();
      return true;
    }

    await shot('home');
    if (await open(tr('new_order'))) {
      for (final name in [s('Thobe', 'ثوب'), s('Thobe', 'ثوب'), s('Shirt', 'قميص'), s('Abaya', 'عباية')]) {
        final g = find.text(name);
        if (g.evaluate().isNotEmpty) {
          await t.tap(g.first);
          await settle();
        }
      }
      await shot('new_order');
    }
    await home();
    if (await open(tr('orders'))) {
      await shot('orders');
      if (await open(s('Omar Al-Qahtani', 'عمر القحطاني'))) await shot('order');
    }
    await home();
    for (final (k, name) in [
      ('schedule', 'schedule'),
      ('clients', 'clients'),
      ('products', 'price_list'),
      ('reports', 'reports'),
    ]) {
      if (await open(tr(k))) await shot(name);
      await home();
    }
  });
}
