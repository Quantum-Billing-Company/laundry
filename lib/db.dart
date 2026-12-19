import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import 'device.dart';
import 'models.dart';
import 'server/remote_db.dart';

double r2(num v) => (v * 100).roundToDouble() / 100;

/// All data lives in one SQLite file: on this device, or on the shop's PC
/// when this device is connected to its server (see lib/server/).
class Db {
  Db._();
  static Database? _db;
  static const _name = 'quantum_laundry.db';

  /// Set at start-up on Windows (lib/windows_data.dart) and in tests; null uses sqflite's folder.
  static String? overridePath;

  static Future<String> path() async => overridePath ?? p.join(await getDatabasesPath(), _name);

  static Future<Database> get db async => _db ??= await _open();

  /// True when the data is on another device's server.
  static bool get remote => Device.isClient;

  static Future<Database> _open() async {
    if (Device.isClient) return RemoteDatabase(Device.serverUrl, Device.serverToken);
    return openDatabase(await path(), version: 1, onCreate: (d, v) async {
      final b = d.batch();
      for (final sql in schema) {
        b.execute(sql);
      }
      await b.commit(noResult: true);
    });
  }

  /// The whole database, version 1.
  static const schema = [
    'CREATE TABLE settings(key TEXT PRIMARY KEY, value TEXT)',
    'CREATE TABLE categories(id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL UNIQUE)',
    // The price list (a price per service), extras, and supplies in stock.
    '''CREATE TABLE products(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, barcode TEXT, category TEXT,
        price REAL NOT NULL DEFAULT 0, price_dry REAL NOT NULL DEFAULT 0, price_iron REAL NOT NULL DEFAULT 0,
        price_wash REAL NOT NULL DEFAULT 0, cost REAL NOT NULL DEFAULT 0, stock REAL NOT NULL DEFAULT 0,
        unit TEXT, low_stock REAL NOT NULL DEFAULT 0, track_stock INTEGER NOT NULL DEFAULT 0,
        active INTEGER NOT NULL DEFAULT 1)''',
    'CREATE INDEX idx_products_barcode ON products(barcode)',
    // Customers (C) and suppliers (S).
    '''CREATE TABLE parties(
        id INTEGER PRIMARY KEY AUTOINCREMENT, kind TEXT NOT NULL, name TEXT NOT NULL,
        phone TEXT, email TEXT, address TEXT, note TEXT, balance REAL NOT NULL DEFAULT 0,
        code TEXT, cr_no TEXT, vat_no TEXT, contact TEXT, discount_pct REAL NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_parties_kind ON parties(kind, name)',
    'CREATE INDEX idx_parties_phone ON parties(phone)',
    // Orders: the invoice and the laundry work it starts.
    '''CREATE TABLE sales(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER,
        subtotal REAL NOT NULL, discount REAL NOT NULL DEFAULT 0, tax REAL NOT NULL DEFAULT 0,
        total REAL NOT NULL, paid REAL NOT NULL, method TEXT, note TEXT,
        voided INTEGER NOT NULL DEFAULT 0, service REAL NOT NULL DEFAULT 0, staff_id INTEGER,
        status TEXT NOT NULL DEFAULT 'received', due_at TEXT, express INTEGER NOT NULL DEFAULT 0,
        express_fee REAL NOT NULL DEFAULT 0, rack TEXT, delivery INTEGER NOT NULL DEFAULT 0, address TEXT,
        delivery_fee REAL NOT NULL DEFAULT 0, ready_at TEXT, delivered_at TEXT, pieces REAL NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_sales_date ON sales(date)',
    'CREATE INDEX idx_sales_status ON sales(status, due_at)',
    'CREATE INDEX idx_sales_party ON sales(party_id)',
    '''CREATE TABLE sale_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER NOT NULL, product_id INTEGER,
        name TEXT NOT NULL, qty REAL NOT NULL, price REAL NOT NULL, cost REAL NOT NULL,
        service TEXT, note TEXT, staff_id INTEGER, commission_pct REAL NOT NULL DEFAULT 0)''',
    'CREATE INDEX idx_items_sale ON sale_items(sale_id)',
    // Signed ZATCA documents: the invoice (388) of a sale, and the credit
    // note (381) issued when a signed sale is voided.
    '''CREATE TABLE zatca_docs(
        id INTEGER PRIMARY KEY AUTOINCREMENT, sale_id INTEGER NOT NULL, type TEXT NOT NULL,
        uuid TEXT NOT NULL, icv INTEGER NOT NULL, hash TEXT NOT NULL, qr TEXT NOT NULL,
        xml TEXT NOT NULL, status TEXT NOT NULL DEFAULT 'pending', message TEXT, created TEXT NOT NULL)''',
    '''CREATE TABLE staff(
        id INTEGER PRIMARY KEY AUTOINCREMENT, name TEXT NOT NULL, phone TEXT,
        commission REAL NOT NULL DEFAULT 0, active INTEGER NOT NULL DEFAULT 1,
        role TEXT NOT NULL DEFAULT 'cashier', salary REAL NOT NULL DEFAULT 0,
        days TEXT, hours_from TEXT, hours_to TEXT)''',
    // Pickups and deliveries.
    '''CREATE TABLE appointments(
        id INTEGER PRIMARY KEY AUTOINCREMENT, start TEXT NOT NULL, minutes INTEGER NOT NULL DEFAULT 30,
        party_id INTEGER, name TEXT NOT NULL, phone TEXT, email TEXT, address TEXT, staff_id INTEGER,
        order_id INTEGER, status TEXT NOT NULL DEFAULT 'booked', note TEXT, reminded INTEGER NOT NULL DEFAULT 0,
        kind TEXT NOT NULL DEFAULT 'pickup')''',
    'CREATE INDEX idx_appointments_start ON appointments(start)',
    '''CREATE TABLE purchases(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER,
        total REAL NOT NULL, paid REAL NOT NULL, note TEXT)''',
    '''CREATE TABLE purchase_items(
        id INTEGER PRIMARY KEY AUTOINCREMENT, purchase_id INTEGER NOT NULL, product_id INTEGER,
        name TEXT NOT NULL, qty REAL NOT NULL, cost REAL NOT NULL)''',
    '''CREATE TABLE expenses(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, category TEXT,
        amount REAL NOT NULL, note TEXT)''',
    // Money received from (or paid to) a party. sale_id: paid on that order
    // when it was collected. kind: payment, or topup / bonus for prepaid credit.
    '''CREATE TABLE payments(
        id INTEGER PRIMARY KEY AUTOINCREMENT, date TEXT NOT NULL, party_id INTEGER NOT NULL,
        amount REAL NOT NULL, note TEXT, sale_id INTEGER, method TEXT, kind TEXT NOT NULL DEFAULT 'payment')''',
  ];

  static Future<void> close() async {
    await _db?.close();
    _db = null;
  }

  /// Opens the database again, e.g. after connecting to a server.
  static Future<void> reopen() async {
    await close();
    await db;
  }

  /// Replaces the database with [file] (a backup). Returns false if it is not one.
  static Future<bool> restore(String file) async {
    try {
      final test = await openReadOnlyDatabase(file);
      final t = await test.rawQuery(
          "SELECT name FROM sqlite_master WHERE type='table' AND name IN ('sales','sale_items','products','parties')");
      final cols = await test.rawQuery('PRAGMA table_info(sales)');
      await test.close();
      if (t.length < 4 || !cols.any((c) => c['name'] == 'due_at')) return false;
    } catch (_) {
      return false;
    }
    await close();
    await File(file).copy(await path());
    return true;
  }

  // ---------- settings ----------
  static Future<Map<String, String>> settings() async {
    final rows = await (await db).query('settings');
    return {for (final r in rows) r['key'] as String: (r['value'] ?? '') as String};
  }

  static Future<void> setSetting(String key, String value) async {
    await (await db).insert('settings', {'key': key, 'value': value},
        conflictAlgorithm: ConflictAlgorithm.replace);
  }

  // ---------- categories ----------
  static Future<List<String>> categories() async {
    final rows = await (await db).query('categories', orderBy: 'id');
    return rows.map((r) => r['name'] as String).toList();
  }

  static Future<void> addCategory(String name) async {
    await (await db).insert('categories', {'name': name}, conflictAlgorithm: ConflictAlgorithm.ignore);
  }

  static Future<void> deleteCategory(String name) async {
    await (await db).delete('categories', where: 'name=?', whereArgs: [name]);
  }

  // ---------- products ----------
  /// The price list. [supplies]: true for stock only, false for garments and extras only.
  static Future<List<Product>> products(
      {String q = '', String? category, bool lowOnly = false, bool? supplies}) async {
    final where = <String>['active=1'];
    final args = <Object?>[];
    if (q.isNotEmpty) {
      where.add('(name LIKE ? OR barcode = ?)');
      args.addAll(['%$q%', q]);
    }
    if (category != null) {
      where.add('category=?');
      args.add(category);
    }
    if (supplies != null) where.add('track_stock=${supplies ? 1 : 0}');
    if (lowOnly) where.add('track_stock=1 AND stock<=low_stock');
    final rows = await (await db).query('products', where: where.join(' AND '), whereArgs: args, orderBy: 'id');
    return rows.map(Product.fromMap).toList();
  }

  static Future<Product?> productByBarcode(String code) async {
    final rows = await (await db).query('products', where: 'barcode=? AND active=1', whereArgs: [code], limit: 1);
    return rows.isEmpty ? null : Product.fromMap(rows.first);
  }

  /// Ticks when products change outside the products screen.
  static final productsChanged = ValueNotifier<int>(0);

  static Future<void> saveProduct(Product pr) async {
    final d = await db;
    if (pr.id == null) {
      pr.id = await d.insert('products', pr.toMap());
    } else {
      await d.update('products', pr.toMap(), where: 'id=?', whereArgs: [pr.id]);
    }
    if ((pr.category ?? '').isNotEmpty) await addCategory(pr.category!);
  }

  /// Products are hidden, not deleted, so old orders keep their lines.
  static Future<void> deleteProduct(int id) async {
    await (await db).update('products', {'active': 0}, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> adjustStock(int id, double delta) async {
    await (await db).rawUpdate('UPDATE products SET stock=stock+? WHERE id=?', [delta, id]);
  }

  // ---------- parties (customers, suppliers) ----------
  /// Customers are found by name, phone, customer number, CR or VAT number.
  static Future<List<Party>> parties(String kind, {String q = '', int limit = 500}) async {
    final rows = await (await db).rawQuery(
        'SELECT * FROM parties WHERE kind=?'
        '${q.isEmpty ? '' : ' AND (name LIKE ? OR phone LIKE ? OR code=? OR cr_no LIKE ? OR vat_no LIKE ?)'}'
        ' ORDER BY name LIMIT $limit',
        q.isEmpty ? [kind] : [kind, '%$q%', '%$q%', q, '$q%', '$q%']);
    return rows.map(Party.fromMap).toList();
  }

  static Future<Party?> party(int id) async {
    final rows = await (await db).query('parties', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : Party.fromMap(rows.first);
  }

  /// A customer with this phone number (digits compared), if any.
  static Future<Party?> customerByPhone(String phone, {int? except}) async {
    final digits = phone.replaceAll(RegExp(r'\D'), '');
    if (digits.length < 6) return null;
    final tail = digits.substring(digits.length - 9 < 0 ? 0 : digits.length - 9);
    final rows = await (await db).query('parties',
        where: "kind='C' AND phone LIKE ? AND id<>?", whereArgs: ['%$tail', except ?? -1], limit: 1);
    return rows.isEmpty ? null : Party.fromMap(rows.first);
  }

  /// The next customer number: one more than the largest so far.
  static Future<String> nextClientNo() async {
    final r = (await (await db).rawQuery(
            "SELECT MAX(CAST(code AS INTEGER)) m FROM parties WHERE kind='C' AND code GLOB '[0-9]*'"))
        .first;
    return '${((r['m'] as num?)?.toInt() ?? 0) + 1}';
  }

  static Future<int> saveParty(Party pa) async {
    final d = await db;
    if (pa.isClient && (pa.code ?? '').trim().isEmpty) pa.code = await nextClientNo();
    final m = pa.toMap()..remove('balance');
    if (pa.id == null) return pa.id = await d.insert('parties', m);
    await d.update('parties', m, where: 'id=?', whereArgs: [pa.id]);
    return pa.id!;
  }

  /// Deletes a party with no balance and nothing recorded against it.
  static Future<bool> deleteParty(int id) async {
    final d = await db;
    final p = await party(id);
    if (p == null) return true;
    if (p.balance.abs() > 0.004) return false;
    for (final t in ['sales', 'purchases', 'payments']) {
      final n = await d.rawQuery('SELECT 1 FROM $t WHERE party_id=? LIMIT 1', [id]);
      if (n.isNotEmpty) return false;
    }
    await d.delete('parties', where: 'id=?', whereArgs: [id]);
    return true;
  }

  /// A payment on account. Positive balance = the customer owes us / we owe
  /// a supplier.
  static Future<void> addPayment(int partyId, double amount, String note, {String method = 'cash'}) async {
    final d = await db;
    await d.transaction((t) async {
      await t.insert('payments', {
        'date': DateTime.now().toIso8601String(),
        'party_id': partyId,
        'amount': amount,
        'note': note,
        'method': method,
      });
      await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [amount, partyId]);
    });
  }

  /// Prepaid credit: the customer pays [amount] and gets [bonus] on top
  /// (e.g. pay 100, get 120 to spend). Their balance goes down by both.
  static Future<void> topUp(int partyId, double amount, double bonus, {String method = 'cash'}) async {
    final d = await db;
    final now = DateTime.now().toIso8601String();
    await d.transaction((t) async {
      await t.insert('payments',
          {'date': now, 'party_id': partyId, 'amount': amount, 'note': '', 'method': method, 'kind': 'topup'});
      if (bonus > 0) {
        await t.insert('payments',
            {'date': now, 'party_id': partyId, 'amount': bonus, 'note': '', 'method': 'bonus', 'kind': 'bonus'});
      }
      await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [amount + bonus, partyId]);
    });
  }

  /// A customer's or supplier's documents and payments, newest first.
  static Future<List<Map<String, Object?>>> partyLedger(Party pa) async {
    final d = await db;
    final docs = pa.kind == 'C'
        ? await d.rawQuery(
            "SELECT 'sale' AS type, id, date, total AS amount, paid, method FROM sales WHERE party_id=? AND voided=0",
            [pa.id])
        : await d.rawQuery(
            "SELECT 'purchase' AS type, id, date, total AS amount, paid FROM purchases WHERE party_id=?", [pa.id]);
    // Payments made when an order was collected are in that order's paid.
    final pays = await d.rawQuery(
        "SELECT kind AS type, id, date, amount, note, method FROM payments WHERE party_id=? AND sale_id IS NULL",
        [pa.id]);
    final all = [...docs, ...pays];
    all.sort((a, b) => (b['date'] as String).compareTo(a['date'] as String));
    return all;
  }

  // ---------- orders (sales) ----------
  /// What a sale adds to its customer's balance: the unpaid part, and what
  /// was paid from prepaid credit (the credit is spent).
  static double _balanceEffect(Sale s) => r2(s.due + (s.method == 'wallet' ? s.paid : 0));

  static Future<int> saveSale(Sale s) async {
    final d = await db;
    s.pieces = s.items.where((i) => i.service != null).fold(0.0, (a, i) => a + i.qty);
    return d.transaction((t) async {
      final id = await t.insert('sales', s.toMap()..remove('id'));
      for (final it in s.items) {
        await t.insert('sale_items', {...it.toMap(), 'sale_id': id});
        if (it.productId != null) {
          await t.rawUpdate(
              'UPDATE products SET stock=stock-? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
        }
      }
      final effect = _balanceEffect(s);
      if (s.partyId != null && effect != 0) {
        await t.rawUpdate('UPDATE parties SET balance=balance+? WHERE id=?', [effect, s.partyId]);
      }
      return id;
    });
  }

  /// Voids an order: returns its supplies to stock and reverses its effect
  /// on the customer's balance.
  static Future<void> voidSale(int id) async {
    final d = await db;
    final s = await sale(id);
    if (s == null || s.voided) return;
    final effect = await _currentEffect(s);
    await d.transaction((t) async {
      await t.update('sales', {'voided': 1}, where: 'id=?', whereArgs: [id]);
      for (final it in s.items) {
        if (it.productId != null) {
          await t.rawUpdate(
              'UPDATE products SET stock=stock+? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
        }
      }
      if (s.partyId != null && effect != 0) {
        await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [effect, s.partyId]);
      }
      await t.update('appointments', {'status': 'cancelled'},
          where: "order_id=? AND status IN ('booked','confirmed')", whereArgs: [id]);
    });
  }

  /// The sale's whole effect on the balance so far, with its collection payments.
  static Future<double> _currentEffect(Sale s) async {
    final rows = await (await db).rawQuery(
        "SELECT SUM(amount) a FROM payments WHERE sale_id=? AND method='wallet'", [s.id]);
    final fromWallet = (rows.first['a'] as num?)?.toDouble() ?? 0;
    return r2(s.due + (s.method == 'wallet' ? s.paid : fromWallet));
  }

  /// Takes a payment on order [id] (at collection or earlier). Paid from
  /// prepaid credit ([method] wallet), the customer's balance is unchanged:
  /// the debt and the credit cancel out.
  static Future<void> payOrder(int id, double amount, String method) async {
    final s = await sale(id);
    if (s == null || amount <= 0) return;
    final pay = r2(amount > s.due ? s.due : amount);
    if (pay <= 0) return;
    final d = await db;
    await d.transaction((t) async {
      await t.rawUpdate('UPDATE sales SET paid=paid+? WHERE id=?', [pay, id]);
      await t.insert('payments', {
        'date': DateTime.now().toIso8601String(),
        'party_id': s.partyId ?? 0,
        'amount': pay,
        'note': '#${s.ticket}',
        'sale_id': id,
        'method': method,
      });
      if (s.partyId != null && method != 'wallet') {
        await t.rawUpdate('UPDATE parties SET balance=balance-? WHERE id=?', [pay, s.partyId]);
      }
    });
  }

  /// Moves order [id] to [status], stamping when it was ready or delivered.
  static Future<void> setOrderStatus(int id, String status) async {
    final now = DateTime.now().toIso8601String();
    await (await db).update(
        'sales',
        {
          'status': status,
          if (status == 'ready') 'ready_at': now,
          if (status == 'delivered') 'delivered_at': now,
          if (status == 'received' || status == 'washing') ...{'ready_at': null, 'delivered_at': null},
        },
        where: 'id=?',
        whereArgs: [id]);
    if (status == 'delivered') {
      await (await db).update('appointments', {'status': 'done'},
          where: "order_id=? AND kind='delivery' AND status IN ('booked','confirmed')", whereArgs: [id]);
    }
    ordersChanged.value++;
  }

  /// Sets where order [id] waits on the racks.
  static Future<void> setRack(int id, String rack) async {
    await (await db).update('sales', {'rack': rack.trim().isEmpty ? null : rack.trim()}, where: 'id=?', whereArgs: [id]);
  }

  /// Ticks when orders change outside the board.
  static final ordersChanged = ValueNotifier<int>(0);

  static Future<Sale?> sale(int id) async {
    final d = await db;
    final rows = await d.rawQuery('${_saleSelect}WHERE s.id=?', [id]);
    if (rows.isEmpty) return null;
    final items = await d.rawQuery(
        'SELECT i.*, st.name AS staff_name FROM sale_items i LEFT JOIN staff st ON st.id=i.staff_id '
        'WHERE i.sale_id=? ORDER BY i.id',
        [id]);
    return Sale.fromMap(rows.first, items.map(SaleItem.fromMap).toList());
  }

  static const _saleSelect = 'SELECT s.*, p.name AS party_name, p.phone AS party_phone, st.name AS staff_name '
      'FROM sales s LEFT JOIN parties p ON p.id=s.party_id LEFT JOIN staff st ON st.id=s.staff_id ';

  static Future<List<Sale>> sales(DateTime from, DateTime to, {int? partyId}) async {
    final rows = await (await db).rawQuery(
        '${_saleSelect}WHERE s.date>=? AND s.date<?${partyId == null ? '' : ' AND s.party_id=$partyId'}'
        ' ORDER BY s.date DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map((r) => Sale.fromMap(r, const [])).toList();
  }

  /// Orders on the board: [statuses] (all open ones when null), found by
  /// ticket, customer name or phone, late ones and express first.
  static Future<List<Sale>> orders({List<String>? statuses, String q = '', int? partyId, int limit = 300}) async {
    final where = <String>['s.voided=0'];
    final args = <Object?>[];
    if (statuses != null) {
      where.add('s.status IN (${List.filled(statuses.length, '?').join(',')})');
      args.addAll(statuses);
    } else {
      where.add("s.status<>'delivered'");
    }
    if (partyId != null) {
      where.add('s.party_id=?');
      args.add(partyId);
    }
    if (q.isNotEmpty) {
      final n = int.tryParse(q.replaceAll(RegExp(r'^[#A-Za-z]+'), ''));
      where.add('(s.id=? OR p.name LIKE ? OR p.phone LIKE ? OR s.rack=?)');
      args.addAll([n ?? -1, '%$q%', '%$q%', q]);
    }
    final rows = await (await db).rawQuery(
        '${_saleSelect}WHERE ${where.join(' AND ')} '
        'ORDER BY CASE WHEN s.status IN (\'received\',\'washing\') THEN 0 ELSE 1 END, s.express DESC, '
        "COALESCE(s.due_at, s.date), s.id LIMIT $limit",
        args);
    final list = rows.map((r) => Sale.fromMap(r, const [])).toList();
    if (statuses != null && statuses.contains('delivered')) {
      list.sort((a, b) => (b.deliveredAt ?? b.date).compareTo(a.deliveredAt ?? a.date));
    }
    return list;
  }

  /// The order with this ticket (barcode "ORD42", "00042" or "42").
  static Future<Sale?> orderByCode(String code) async {
    final c = code.trim().toUpperCase();
    final n = int.tryParse(c.replaceAll(RegExp(r'^(ORD|INV|#)'), '').split('-').first);
    if (n == null) return null;
    return sale(n);
  }

  /// The board's counts and today's figures.
  static Future<BoardCounts> board() async {
    final d = await db;
    final now = DateTime.now();
    final from = DateTime(now.year, now.month, now.day).toIso8601String();
    final to = DateTime(now.year, now.month, now.day + 1).toIso8601String();
    final rows = await d.rawQuery("SELECT status s, COUNT(*) c FROM sales WHERE voided=0 AND status<>'delivered' GROUP BY status");
    int c(String s) => (rows.where((r) => r['s'] == s).firstOrNull?['c'] as int?) ?? 0;
    final late = (await d.rawQuery(
            "SELECT COUNT(*) c FROM sales WHERE voided=0 AND status IN ('received','washing') AND due_at IS NOT NULL AND due_at<?",
            [now.toIso8601String()]))
        .first['c'] as int? ?? 0;
    final trips = (await d.rawQuery(
            "SELECT COUNT(*) c FROM appointments WHERE start>=? AND start<? AND status IN ('booked','confirmed')",
            [from, to]))
        .first['c'] as int? ?? 0;
    final rev = (await d.rawQuery('SELECT SUM(total) t FROM sales WHERE voided=0 AND date>=? AND date<?', [from, to]))
        .first['t'];
    return BoardCounts(c('received'), c('washing'), c('ready'), c('out'), late, trips, (rev as num?)?.toDouble() ?? 0);
  }

  /// A customer's orders, newest first.
  static Future<List<Sale>> clientSales(int partyId) => sales(DateTime(2000), _tomorrow, partyId: partyId);

  static DateTime get _tomorrow => DateTime.now().add(const Duration(days: 1));

  /// SQL for a sale line's net value (sale_items i JOIN sales s): after the
  /// order discount, with its share of the service charge, without tax.
  static const netLine = 'i.qty*i.price'
      ' * (CASE WHEN s.subtotal>0 THEN (s.subtotal-s.discount)/s.subtotal ELSE 1 END)'
      ' * (CASE WHEN (s.subtotal-s.discount+s.service)>0'
      ' THEN (s.total-s.tax)/(s.subtotal-s.discount+s.service) ELSE 1 END)';

  // ---------- staff ----------
  static Future<List<Staff>> staff({bool all = false, bool drivers = false}) async {
    final where = [if (!all) 'active=1', if (drivers) "role='driver'"];
    final rows = await (await db).query('staff', where: where.isEmpty ? null : where.join(' AND '), orderBy: 'name');
    return rows.map(Staff.fromMap).toList();
  }

  /// Drivers, or everyone when the shop has none.
  static Future<List<Staff>> drivers() async {
    final d = await staff(drivers: true);
    return d.isNotEmpty ? d : staff();
  }

  static Future<Staff?> staffMember(int? id) async {
    if (id == null) return null;
    final rows = await (await db).query('staff', where: 'id=?', whereArgs: [id]);
    return rows.isEmpty ? null : Staff.fromMap(rows.first);
  }

  static Future<int> saveStaff(Staff st) async {
    final d = await db;
    if (st.id == null) return st.id = await d.insert('staff', st.toMap());
    await d.update('staff', st.toMap(), where: 'id=?', whereArgs: [st.id]);
    return st.id!;
  }

  /// Staff are hidden, not deleted, so past orders keep their names.
  static Future<void> deleteStaff(int id) async {
    await (await db).update('staff', {'active': 0}, where: 'id=?', whereArgs: [id]);
  }

  /// Each staff member's sale lines in [from]..[to]: the line after the
  /// order discount and without tax, and the commission at the rate saved
  /// with the sale.
  static Future<List<StaffCommission>> commissions(DateTime from, DateTime to) async {
    final rows = await (await db).rawQuery(
        'SELECT i.staff_id id, COALESCE(st.name, \'#\' || i.staff_id) name, SUM(i.qty) q, SUM($netLine) n, '
        'SUM($netLine * i.commission_pct / 100) c '
        'FROM sale_items i JOIN sales s ON s.id=i.sale_id LEFT JOIN staff st ON st.id=i.staff_id '
        'WHERE s.voided=0 AND i.staff_id IS NOT NULL AND s.date>=? AND s.date<? '
        'GROUP BY i.staff_id ORDER BY c DESC, n DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    return [
      for (final r in rows) StaffCommission(r['id'] as int, r['name'] as String, n(r['q']), r2(n(r['n'])), r2(n(r['c']))),
    ];
  }

  // ---------- pickups and deliveries ----------
  static const _apptSelect = 'SELECT a.*, st.name AS staff_name FROM appointments a '
      'LEFT JOIN staff st ON st.id=a.staff_id ';

  static Future<List<Appointment>> appointments(DateTime from, DateTime to, {int? staffId, int? partyId}) async {
    final rows = await (await db).rawQuery(
        '${_apptSelect}WHERE a.start>=? AND a.start<?'
        '${staffId == null ? '' : ' AND a.staff_id=$staffId'}${partyId == null ? '' : ' AND a.party_id=$partyId'}'
        ' ORDER BY a.start',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map(Appointment.fromMap).toList();
  }

  /// A customer's pickups and deliveries, newest first.
  static Future<List<Appointment>> clientAppointments(int partyId) async {
    final rows = await (await db).rawQuery('${_apptSelect}WHERE a.party_id=? ORDER BY a.start DESC', [partyId]);
    return rows.map(Appointment.fromMap).toList();
  }

  /// An order's pickups and deliveries.
  static Future<List<Appointment>> orderAppointments(int orderId) async {
    final rows = await (await db).rawQuery('${_apptSelect}WHERE a.order_id=? ORDER BY a.start', [orderId]);
    return rows.map(Appointment.fromMap).toList();
  }

  static Future<Appointment?> appointment(int id) async {
    final rows = await (await db).rawQuery('${_apptSelect}WHERE a.id=?', [id]);
    return rows.isEmpty ? null : Appointment.fromMap(rows.first);
  }

  static Future<int> saveAppointment(Appointment a) async {
    final d = await db;
    if (a.id == null) {
      a.id = await d.insert('appointments', a.toMap());
    } else {
      await d.update('appointments', a.toMap(), where: 'id=?', whereArgs: [a.id]);
    }
    appointmentsChanged.value++;
    return a.id!;
  }

  static Future<void> setAppointment(int id, Map<String, Object?> values) async {
    await (await db).update('appointments', values, where: 'id=?', whereArgs: [id]);
  }

  static Future<void> deleteAppointment(int id) async {
    await (await db).delete('appointments', where: 'id=?', whereArgs: [id]);
  }

  /// Another live trip of the same driver overlapping [a].
  static Future<Appointment?> clash(Appointment a) async {
    if (a.staffId == null) return null;
    final rows = await (await db).rawQuery(
        "${_apptSelect}WHERE a.staff_id=? AND a.status IN ('booked','confirmed') AND a.id<>? AND a.start<? AND a.start>=?",
        [a.staffId, a.id ?? -1, a.end.toIso8601String(), a.start.subtract(const Duration(days: 1)).toIso8601String()]);
    for (final r in rows) {
      final o = Appointment.fromMap(r);
      if (o.end.isAfter(a.start)) return o;
    }
    return null;
  }

  /// Ticks when trips change outside the schedule screen.
  static final appointmentsChanged = ValueNotifier<int>(0);

  // ---------- ZATCA documents ----------
  static Future<int> addZatcaDoc(Map<String, Object?> row) async => (await db).insert('zatca_docs', row);

  static Future<Map<String, Object?>?> zatcaDoc(int saleId, String type) async {
    final rows = await (await db).query('zatca_docs',
        where: 'sale_id=? AND type=?', whereArgs: [saleId, type], orderBy: 'id DESC', limit: 1);
    return rows.isEmpty ? null : rows.first;
  }

  /// Documents not yet accepted by ZATCA, oldest first.
  static Future<List<Map<String, Object?>>> zatcaPending() async =>
      (await db).query('zatca_docs', where: "status<>'reported'", orderBy: 'id');

  static Future<void> setZatcaStatus(int id, String status, String message) async {
    await (await db).update('zatca_docs', {'status': status, 'message': message}, where: 'id=?', whereArgs: [id]);
  }

  // ---------- purchases ----------
  static Future<int> savePurchase(Purchase pu, {bool updateCost = true}) async {
    final d = await db;
    return d.transaction((t) async {
      final id = await t.insert('purchases', pu.toMap()..remove('id'));
      for (final it in pu.items) {
        await t.insert('purchase_items', {...it.toMap(), 'purchase_id': id});
        if (it.productId != null) {
          await t.rawUpdate('UPDATE products SET stock=stock+? WHERE id=? AND track_stock=1', [it.qty, it.productId]);
          if (updateCost) {
            await t.rawUpdate('UPDATE products SET cost=? WHERE id=?', [it.cost, it.productId]);
          }
        }
      }
      final due = r2(pu.total - pu.paid);
      if (pu.partyId != null && due != 0) {
        await t.rawUpdate('UPDATE parties SET balance=balance+? WHERE id=?', [due, pu.partyId]);
      }
      return id;
    });
  }

  static const _purchaseSelect =
      'SELECT u.*, p.name AS party_name FROM purchases u LEFT JOIN parties p ON p.id=u.party_id ';

  static Future<List<Purchase>> purchases(DateTime from, DateTime to) async {
    final rows = await (await db).rawQuery(
        '${_purchaseSelect}WHERE u.date>=? AND u.date<? ORDER BY u.date DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map((r) => Purchase.fromMap(r, const [])).toList();
  }

  static Future<Purchase?> purchase(int id) async {
    final d = await db;
    final rows = await d.rawQuery('${_purchaseSelect}WHERE u.id=?', [id]);
    if (rows.isEmpty) return null;
    final items = await d.query('purchase_items', where: 'purchase_id=?', whereArgs: [id], orderBy: 'id');
    return Purchase.fromMap(rows.first, items.map(PurchaseItem.fromMap).toList());
  }

  // ---------- expenses ----------
  static Future<void> saveExpense(Expense e) async {
    final d = await db;
    if (e.id == null) {
      e.id = await d.insert('expenses', e.toMap()..remove('id'));
    } else {
      await d.update('expenses', e.toMap(), where: 'id=?', whereArgs: [e.id]);
    }
  }

  static Future<void> deleteExpense(int id) async {
    await (await db).delete('expenses', where: 'id=?', whereArgs: [id]);
  }

  static Future<List<Expense>> expenses(DateTime from, DateTime to) async {
    final rows = await (await db).rawQuery(
        'SELECT * FROM expenses WHERE date>=? AND date<? ORDER BY date DESC',
        [from.toIso8601String(), to.toIso8601String()]);
    return rows.map(Expense.fromMap).toList();
  }

  // ---------- reports ----------
  /// Money received in [from]..[to]: paid at drop-off (not from prepaid
  /// credit), paid at collection, on account and top-ups.
  static Future<double> collected(DateTime from, DateTime to) async {
    final d = await db;
    final a = [from.toIso8601String(), to.toIso8601String()];
    final s = (await d.rawQuery(
            "SELECT SUM(paid) t FROM sales WHERE voided=0 AND method<>'wallet' AND date>=? AND date<?", a))
        .first['t'];
    final p = (await d.rawQuery(
            "SELECT SUM(p.amount) t FROM payments p JOIN parties x ON x.id=p.party_id "
            "WHERE x.kind='C' AND p.kind<>'bonus' AND COALESCE(p.method,'')<>'wallet' AND p.date>=? AND p.date<?",
            a))
        .first['t'];
    return r2(((s as num?)?.toDouble() ?? 0) + ((p as num?)?.toDouble() ?? 0));
  }

  static Future<Report> report(DateTime from, DateTime to) async {
    final d = await db;
    final a = [from.toIso8601String(), to.toIso8601String()];
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    final s = (await d.rawQuery(
        'SELECT COUNT(*) c, SUM(total) t, SUM(discount) dis, SUM(tax) tax '
        'FROM sales WHERE voided=0 AND date>=? AND date<?',
        a))
        .first;
    final cogs = (await d.rawQuery(
        'SELECT SUM(i.qty*i.cost) c FROM sale_items i JOIN sales s ON s.id=i.sale_id '
        'WHERE s.voided=0 AND s.date>=? AND s.date<?',
        a))
        .first;
    final exp = (await d.rawQuery('SELECT SUM(amount) t FROM expenses WHERE date>=? AND date<?', a)).first;
    final pur = (await d.rawQuery('SELECT SUM(total) t FROM purchases WHERE date>=? AND date<?', a)).first;
    final top = await d.rawQuery(
        'SELECT i.name, SUM(i.qty) q, SUM(i.qty*i.price) t FROM sale_items i JOIN sales s ON s.id=i.sale_id '
        'WHERE s.voided=0 AND s.date>=? AND s.date<? GROUP BY i.name ORDER BY t DESC LIMIT 10',
        a);
    final byExp = await d.rawQuery(
        "SELECT COALESCE(NULLIF(category,''),'-') c, SUM(amount) t FROM expenses WHERE date>=? AND date<? "
        'GROUP BY c ORDER BY t DESC',
        a);
    final recv = (await d.rawQuery("SELECT SUM(balance) t FROM parties WHERE kind='C' AND balance>0")).first;
    final payable = (await d.rawQuery("SELECT SUM(balance) t FROM parties WHERE kind='S'")).first;
    final stock = (await d.rawQuery(
            'SELECT SUM(stock*cost) c, SUM(stock*price) p FROM products WHERE active=1 AND track_stock=1 AND stock>0'))
        .first;
    // Sales are stored tax-inclusive; revenue excludes tax collected.
    final revenue = n(s['t']) - n(s['tax']);
    return Report(
      count: (s['c'] as int?) ?? 0,
      sales: n(s['t']),
      tax: n(s['tax']),
      discount: n(s['dis']),
      collected: await collected(from, to),
      cogs: n(cogs['c']),
      gross: revenue - n(cogs['c']),
      expenses: n(exp['t']),
      purchases: n(pur['t']),
      receivable: n(recv['t']),
      payable: n(payable['t']),
      stockCost: n(stock['c']),
      stockValue: n(stock['p']),
      top: top.map((r) => (r['name'] as String, n(r['q']), n(r['t']))).toList(),
      expenseByCategory: byExp.map((r) => (r['c'] as String, n(r['t']))).toList(),
    );
  }

  /// Sales totals across [from]..[to] (to exclusive): one bar a day for up to
  /// 62 days, otherwise one a month. Returns (bucket start, total, monthly).
  static Future<(List<(DateTime, double)>, bool)> series(DateTime from, DateTime to) async {
    final monthly = to.difference(from).inDays > 62;
    final len = monthly ? 7 : 10;
    final rows = await (await db).rawQuery(
        'SELECT substr(date,1,$len) d, SUM(total) t FROM sales WHERE voided=0 AND date>=? AND date<? GROUP BY d',
        [from.toIso8601String(), to.toIso8601String()]);
    final m = {for (final r in rows) r['d'] as String: (r['t'] as num?)?.toDouble() ?? 0};
    final out = <(DateTime, double)>[];
    var d = monthly ? DateTime(from.year, from.month) : DateTime(from.year, from.month, from.day);
    while (d.isBefore(to) && out.length < 400) {
      out.add((d, m[d.toIso8601String().substring(0, len)] ?? 0));
      d = monthly ? DateTime(d.year, d.month + 1) : DateTime(d.year, d.month, d.day + 1);
    }
    return (out, monthly);
  }

  /// Daily totals for the last [days] days (oldest first).
  static Future<List<(DateTime, double)>> daily(int days) async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).subtract(Duration(days: days - 1));
    final rows = await (await db).rawQuery(
        'SELECT substr(date,1,10) d, SUM(total) t FROM sales WHERE voided=0 AND date>=? GROUP BY d',
        [start.toIso8601String()]);
    final m = {for (final r in rows) r['d'] as String: (r['t'] as num).toDouble()};
    return List.generate(days, (i) {
      final day = start.add(Duration(days: i));
      final k = day.toIso8601String().substring(0, 10);
      return (day, m[k] ?? 0);
    });
  }
}
