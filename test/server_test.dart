import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:laundry_manager/app_state.dart';
import 'package:laundry_manager/db.dart';
import 'package:laundry_manager/models.dart';
import 'package:laundry_manager/server/protocol.dart';
import 'package:laundry_manager/server/remote_db.dart';
import 'package:laundry_manager/server/shop_server.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The shop server on this machine, and a device using its database over
/// HTTP exactly as a till on the shop's Wi-Fi does.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late RemoteDatabase remote;
  late String url;

  setUpAll(() async {
    // flutter_test answers every HTTP request with 400; this test talks to a real server.
    HttpOverrides.global = null;
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    final dir = Directory.systemTemp.createTempSync('server');
    Db.overridePath = '${dir.path}/shop.db';
    await app.load();
    await app.set('store_name', 'Clean & Fresh');
    await ShopServer.start(port: 0);
    url = 'http://127.0.0.1:${ShopServer.port}';
    remote = RemoteDatabase(url, await ShopServer.code());
  });

  tearDownAll(() async {
    await remote.close();
    await ShopServer.stop();
  });

  test('ping answers with the shop name, and a wrong code is refused', () async {
    final m = await remote.client.ping();
    expect(m['store'], 'Clean & Fresh');
    final bad = ServerClient(url, 'WRONG');
    await expectLater(() => bad.call('rawQuery', {'sql': 'SELECT 1'}), throwsA(isA<ServerException>()));
    await expectLater(() => bad.ping(), throwsA(isA<ServerException>()));
    bad.close();
  });

  test('inserts, queries, updates and deletes go to the server\'s file', () async {
    final id = await remote.insert('parties', Party(kind: 'C', name: 'Huda', phone: '0551234567').toMap());
    final local = await Db.party(id);
    expect(local?.name, 'Huda', reason: 'the PC sees what the till wrote');
    final rows = await remote.query('parties', where: 'id=?', whereArgs: [id]);
    expect(rows.single['phone'], '0551234567');
    expect(await remote.update('parties', {'balance': 12.5}, where: 'id=?', whereArgs: [id]), 1);
    final raw = await remote.rawQuery('SELECT balance FROM parties WHERE id=?', [id]);
    expect(raw.single['balance'], 12.5);
    expect(await remote.rawUpdate('UPDATE parties SET balance=balance+? WHERE id=?', [1, id]), 1);
    expect((await Db.party(id))!.balance, 13.5);
    expect(await remote.delete('parties', where: 'id=?', whereArgs: [id]), 1);
    expect(await Db.party(id), isNull);
  });

  test('a transaction commits as one, and an error rolls it all back', () async {
    final id = await remote.transaction((t) async {
      final a = await t.insert('expenses', Expense(date: DateTime.now(), amount: 10, category: 'Rent').toMap()..remove('id'));
      await t.insert('expenses', Expense(date: DateTime.now(), amount: 5, category: 'Water').toMap()..remove('id'));
      return a;
    });
    expect((await Db.expenses(DateTime(2000), DateTime(2100))).where((e) => e.id! >= id).length, 2);
    final before = (await Db.expenses(DateTime(2000), DateTime(2100))).length;
    await expectLater(
      remote.transaction((t) async {
        await t.insert('expenses', Expense(date: DateTime.now(), amount: 99).toMap()..remove('id'));
        throw StateError('cashier pressed cancel');
      }),
      throwsStateError,
    );
    expect((await Db.expenses(DateTime(2000), DateTime(2100))).length, before);
  });

  test('a whole order saved through the server keeps balances right', () async {
    final pid = await Db.saveParty(Party(kind: 'C', name: 'Omar'));
    // The same code path the app uses, on the remote database.
    final id = await remote.transaction((t) async {
      final id = await t.insert('sales', Sale(date: DateTime.now(), partyId: pid, subtotal: 20, total: 20, paid: 5).toMap()..remove('id'));
      await t.insert('sale_items', {...SaleItem(name: 'Thobe', qty: 2, price: 10, cost: 0, service: 'wash_iron').toMap(), 'sale_id': id});
      await t.rawUpdate('UPDATE parties SET balance=balance+? WHERE id=?', [15, pid]);
      return id;
    });
    final s = await Db.sale(id);
    expect(s?.items.single.service, 'wash_iron');
    expect((await Db.party(pid))!.balance, 15);
  });

  test('blobs and nulls pass unchanged', () async {
    final v = decodeRow(encodeRow({'a': null, 'b': List<int>.generate(5, (i) => i), 'c': 1.5, 'd': 'x'}));
    expect(v['a'], isNull);
    expect(v['b'], [0, 1, 2, 3, 4]);
    expect(v['c'], 1.5);
  });

  test('pairing links and typed addresses', () {
    final link = pairingLink('192.168.1.20', 8787, 'ABCD2345');
    expect(parsePairing(link), ('http://192.168.1.20:8787', 'ABCD2345'));
    expect(parsePairing('https://example.com'), isNull);
    expect(normalizeServerUrl('192.168.1.20', 8787), 'http://192.168.1.20:8787');
    expect(normalizeServerUrl('192.168.1.20:9000', 8787), 'http://192.168.1.20:9000');
    expect(normalizeServerUrl('', 8787), '');
  });
}
