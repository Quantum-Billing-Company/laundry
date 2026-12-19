import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:laundry_manager/app_state.dart';
import 'package:laundry_manager/db.dart';
import 'package:laundry_manager/device.dart';
import 'package:laundry_manager/models.dart';
import 'package:laundry_manager/samples.dart';
import 'package:laundry_manager/screens/appointments.dart';
import 'package:laundry_manager/screens/clients.dart';
import 'package:laundry_manager/screens/expenses.dart';
import 'package:laundry_manager/screens/home.dart';
import 'package:laundry_manager/screens/invoices.dart';
import 'package:laundry_manager/screens/onboarding.dart';
import 'package:laundry_manager/screens/orders.dart';
import 'package:laundry_manager/screens/parties.dart';
import 'package:laundry_manager/screens/products.dart';
import 'package:laundry_manager/screens/purchases.dart';
import 'package:laundry_manager/screens/reports.dart';
import 'package:laundry_manager/screens/sell.dart';
import 'package:laundry_manager/screens/server.dart';
import 'package:laundry_manager/screens/settings.dart';
import 'package:laundry_manager/screens/staff.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Opens every main screen, in English and Arabic, on a phone and a wide
/// screen, with data in the database: a layout overflow or an exception
/// while building fails the test.
void main() {
  late Party client;
  late Staff driver;
  late int orderId, readyId;
  late Cart cart;

  setUpAll(() async {
    await initializeDateFormatting();
    PackageInfo.setMockInitialValues(
        appName: 'Quantum Laundry', packageName: 'laundry_manager', version: '1.0.0', buildNumber: '1', buildSignature: '');
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('screens');
    Db.overridePath = '${dir.path}/screens.db';
    Device.overrideDir = dir.path;
    await Device.load();
    await app.load();
    await app.set('lang', 'en');
    await app.set('store_name', 'Clean & Fresh Laundry');
    await app.set('onboarded', '1');
    await app.set('sound', '0');
    await app.set('country', 'SA');
    await app.set('multi_staff', '1');
    await addSamplePriceList();
    final me = Staff(name: 'Huda Alharbi', role: 'manager', commission: 5);
    await Db.saveStaff(me);
    driver = Staff(name: 'Sami the driver', role: 'driver');
    await Db.saveStaff(driver);
    await app.set('main_staff_id', '${me.id}');
    client = Party(
      kind: 'C',
      name: 'Al Noor Hotel and Serviced Apartments Company',
      phone: '0500000001',
      crNo: '1010101010',
      vatNo: '300000000000003',
      contact: 'Omar Abdullah Alqahtani',
      address: 'King Fahd Road, Riyadh',
      note: 'Fold the towels, hang the shirts',
      discountPct: 10,
    );
    await Db.saveParty(client);
    await Db.topUp(client.id!, 200, 20);
    await Db.saveParty(Party(kind: 'S', name: 'Gulf Detergents'));
    final now = DateTime.now();
    Sale o({String status = 'received', bool express = false}) => Sale(
          date: now,
          partyId: client.id,
          staffId: me.id,
          subtotal: 120,
          tax: 15.65,
          total: 120,
          paid: 50,
          method: 'cash',
          status: status,
          express: express,
          delivery: true,
          address: 'King Fahd Road',
          rack: 'B-12',
          dueAt: now.subtract(const Duration(hours: 1)),
          items: [
            SaleItem(productId: 1, name: 'Thobe', qty: 6, price: 6, cost: 0, service: 'wash_iron', note: 'white, collar stain'),
            SaleItem(productId: 5, name: 'Suit (2 pieces)', qty: 2, price: 30, cost: 0, service: 'dry_clean'),
            SaleItem(name: 'Delivery charge', qty: 1, price: 24, cost: 0),
          ],
        );
    orderId = await Db.saveSale(o(express: true));
    readyId = await Db.saveSale(o(status: 'ready'));
    await Db.saveSale(o(status: 'washing'));
    await Db.saveAppointment(Appointment(
        start: now, name: client.name, partyId: client.id, staffId: driver.id, kind: 'delivery', orderId: readyId, address: 'Olaya'));
    await Db.saveAppointment(Appointment(start: now.add(const Duration(hours: 2)), name: 'Mona', kind: 'pickup', address: 'Malqa'));
    await Db.savePurchase(
        Purchase(date: now, total: 300, paid: 300, items: [PurchaseItem(name: 'Detergent 20 L', qty: 4, cost: 75)]),
        updateCost: false);
    await Db.saveExpense(Expense(date: now, category: 'Electricity', amount: 900));
    await app.set('tax_mode', 'inclusive');
    await app.set('tax_rate', '15');
    cart = Cart();
    cart.setCustomer(client);
    cart.add(Product(id: 1, name: 'Thobe', price: 6, priceDry: 12), service: 'wash_iron', qty: 4);
  });

  final screens = <String, Widget Function()>{
    'home': () => const HomeScreen(),
    'onboarding': () => const OnboardingScreen(),
    'new order': () => SellScreen(customer: client),
    'checkout': () => CheckoutScreen(cart: cart),
    'orders': () => const OrdersScreen(),
    'ready orders': () => const OrdersScreen(tab: 1),
    'order': () => OrderScreen(id: orderId),
    'ready order': () => OrderScreen(id: readyId),
    'just taken': () => OrderScreen(id: orderId, justSold: true, change: 5),
    'invoices': () => const InvoicesScreen(),
    'clients': () => const ClientsScreen(),
    'client': () => ClientScreen(id: client.id!),
    'client form': () => ClientForm(client: client),
    'price list': () => const ProductsScreen(),
    'product form': () => ProductForm(product: Product(name: 'Abaya', price: 10, priceDry: 15, priceIron: 5)),
    'schedule': () => const AppointmentsScreen(),
    'trip form': () => AppointmentForm(day: DateTime.now(), client: client, kind: 'delivery', orderId: orderId),
    'purchase form': () => const PurchaseForm(),
    'expenses': () => const ExpensesScreen(),
    'staff': () => const StaffScreen(),
    'staff form': () => StaffForm(staff: driver),
    'suppliers': () => const PartiesScreen(kind: 'S'),
    'reports': () => const ReportsScreen(),
    'settings': () => const SettingsScreen(),
    'shop server': () => const ServerScreen(),
  };

  for (final lang in ['en', 'ar']) {
    for (final size in [const Size(400, 860), const Size(1280, 860)]) {
      for (final e in screens.entries) {
        testWidgets('${e.key} • $lang • ${size.width.toInt()}', (tester) async {
          tester.view.physicalSize = size;
          tester.view.devicePixelRatio = 1;
          addTearDown(tester.view.reset);
          await tester.runAsync(() async {
            await app.set('lang', lang);
            await tester.pumpWidget(MaterialApp(
              locale: Locale(lang),
              supportedLocales: const [Locale('en'), Locale('ar')],
              localizationsDelegates: const [
                GlobalMaterialLocalizations.delegate,
                GlobalWidgetsLocalizations.delegate,
                GlobalCupertinoLocalizations.delegate,
              ],
              home: e.value(),
            ));
            // Let the screen's database reads finish.
            for (var i = 0; i < 6; i++) {
              await Future<void>.delayed(const Duration(milliseconds: 60));
              await tester.pump();
            }
          });
          await tester.pump();
          expect(tester.takeException(), isNull);
          expect(find.byType(Scaffold), findsWidgets);
        });
      }
    }
  }

  Future<void> openTabs(WidgetTester tester, Widget screen, int tabs) async {
    tester.view.physicalSize = const Size(400, 860);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await app.set('lang', 'en');
      await tester.pumpWidget(MaterialApp(home: screen));
      for (var i = 0; i < 8; i++) {
        await Future<void>.delayed(const Duration(milliseconds: 60));
        await tester.pump();
      }
    });
    expect(find.byType(Tab), findsNWidgets(tabs));
    for (var tab = 1; tab < tabs; tab++) {
      await tester.ensureVisible(find.byType(Tab).at(tab));
      await tester.pumpAndSettle();
      await tester.runAsync(() async {
        await tester.tap(find.byType(Tab).at(tab));
        for (var i = 0; i < 8; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 60));
          await tester.pump();
        }
      });
      await tester.pump();
      expect(tester.takeException(), isNull, reason: 'tab $tab');
    }
  }

  testWidgets('the customer opens each tab', (tester) => openTabs(tester, ClientScreen(id: client.id!), 3));
  testWidgets('the orders board opens each tab', (tester) => openTabs(tester, const OrdersScreen(), 4));

  test('every string has English and Arabic', () {
    for (final k in ['os_received', 'svc_dry_clean', 'server', 'top_up', 'ready_msg']) {
      expect(app.tIn('en', k), isNot(k));
      expect(app.tIn('ar', k), isNot(app.tIn('en', k)));
    }
  });
}
