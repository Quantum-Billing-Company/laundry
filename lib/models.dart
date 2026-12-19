double _d(Object? v) => (v as num?)?.toDouble() ?? 0;
DateTime? _dt(Object? v) => v == null || (v as String).isEmpty ? null : DateTime.tryParse(v);
String? _s(String? v) => (v ?? '').trim().isEmpty ? null : v!.trim();

/// The laundry services a garment can get. Each item on the price list has
/// its own price for each service (0 = not offered).
const services = ['wash_iron', 'dry_clean', 'iron', 'wash'];

/// An item on the price list (a shirt, a thobe, a blanket, a kilo of
/// washing...) with a price per service, a supply the shop buys and keeps in
/// stock (detergent, hangers, bags), or an extra sold as it is (stain
/// removal, starch). Garments and extras do not track stock.
class Product {
  int? id;
  String name;
  String? barcode;
  String? category;

  /// Wash & iron, the main service; the only price of an extra or a supply.
  double price;

  /// Dry cleaning, iron (press) only and wash only; 0 = not offered.
  double priceDry;
  double priceIron;
  double priceWash;
  double cost;
  double stock;
  String? unit;
  double lowStock;
  bool trackStock;

  Product({
    this.id,
    required this.name,
    this.barcode,
    this.category,
    this.price = 0,
    this.priceDry = 0,
    this.priceIron = 0,
    this.priceWash = 0,
    this.cost = 0,
    this.stock = 0,
    this.unit,
    this.lowStock = 0,
    this.trackStock = false,
  });

  bool get isLow => trackStock && stock <= lowStock;

  /// A garment priced per service (any price besides the main one).
  bool get isGarment => !trackStock && (priceDry > 0 || priceIron > 0 || priceWash > 0);

  /// The price of [service]; 0 when the item does not take it.
  double priceOf(String? service) => switch (service) {
        'dry_clean' => priceDry,
        'iron' => priceIron,
        'wash' => priceWash,
        _ => price,
      };

  /// The services this item takes, in the usual order.
  List<String> get offered => [for (final s in services) if (priceOf(s) > 0) s];

  factory Product.fromMap(Map<String, Object?> m) => Product(
        id: m['id'] as int?,
        name: m['name'] as String,
        barcode: m['barcode'] as String?,
        category: m['category'] as String?,
        price: _d(m['price']),
        priceDry: _d(m['price_dry']),
        priceIron: _d(m['price_iron']),
        priceWash: _d(m['price_wash']),
        cost: _d(m['cost']),
        stock: _d(m['stock']),
        unit: m['unit'] as String?,
        lowStock: _d(m['low_stock']),
        trackStock: (m['track_stock'] as int? ?? 0) == 1,
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'barcode': (barcode ?? '').isEmpty ? null : barcode,
        'category': (category ?? '').isEmpty ? null : category,
        'price': price,
        'price_dry': priceDry,
        'price_iron': priceIron,
        'price_wash': priceWash,
        'cost': cost,
        'stock': stock,
        'unit': unit,
        'low_stock': lowStock,
        'track_stock': trackStock ? 1 : 0,
      };
}

/// A customer (kind 'C') or a supplier ('S').
class Party {
  int? id;
  String kind;
  String name;
  String? phone;
  String? email;

  /// Where to pick up and deliver.
  String? address;

  /// Preferences, e.g. "starch collars, fold shirts".
  String? note;

  /// Positive: the customer owes the shop (we owe a supplier). Negative:
  /// prepaid credit the customer can spend on orders.
  double balance;

  /// Customer number, given automatically.
  String? code;

  /// Commercial registration and VAT numbers, for a business customer
  /// (a hotel, a restaurant, a clinic).
  String? crNo;
  String? vatNo;

  /// Who to deal with at a business.
  String? contact;

  /// A standing discount on every order, in percent (0 = none).
  double discountPct;

  Party({
    this.id,
    required this.kind,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.note,
    this.balance = 0,
    this.code,
    this.crNo,
    this.vatNo,
    this.contact,
    this.discountPct = 0,
  });

  bool get isClient => kind == 'C';
  bool get isBusiness => (crNo ?? '').isNotEmpty || (vatNo ?? '').isNotEmpty;

  /// Prepaid money the customer can spend on orders.
  double get credit => balance < 0 ? -balance : 0;

  factory Party.fromMap(Map<String, Object?> m) => Party(
        id: m['id'] as int?,
        kind: m['kind'] as String,
        name: m['name'] as String,
        phone: m['phone'] as String?,
        email: m['email'] as String?,
        address: m['address'] as String?,
        note: m['note'] as String?,
        balance: _d(m['balance']),
        code: m['code'] as String?,
        crNo: m['cr_no'] as String?,
        vatNo: m['vat_no'] as String?,
        contact: m['contact'] as String?,
        discountPct: _d(m['discount_pct']),
      );

  Map<String, Object?> toMap() => {
        'kind': kind,
        'name': name,
        'phone': phone,
        'email': email,
        'address': address,
        'note': note,
        'balance': balance,
        'code': _s(code),
        'cr_no': _s(crNo),
        'vat_no': _s(vatNo),
        'contact': _s(contact),
        'discount_pct': discountPct,
      };
}

/// One line of an order: a garment with its service, or an extra.
class SaleItem {
  int? productId;
  String name;
  double qty;
  double price;
  double cost;

  /// wash_iron, dry_clean, iron or wash; null for extras and supplies.
  String? service;

  /// Colour, brand, stains or damage noted at the counter.
  String? note;

  /// Who did the work (optional), the staff member's commission rate at the
  /// time of the sale, and their name for display.
  int? staffId;
  double commissionPct;
  String? staffName;

  SaleItem({
    this.productId,
    required this.name,
    required this.qty,
    required this.price,
    required this.cost,
    this.service,
    this.note,
    this.staffId,
    this.commissionPct = 0,
    this.staffName,
  });

  double get total => qty * price;

  factory SaleItem.fromMap(Map<String, Object?> m) => SaleItem(
        productId: m['product_id'] as int?,
        name: m['name'] as String,
        qty: _d(m['qty']),
        price: _d(m['price']),
        cost: _d(m['cost']),
        service: m['service'] as String?,
        note: m['note'] as String?,
        staffId: m['staff_id'] as int?,
        commissionPct: _d(m['commission_pct']),
        staffName: m['staff_name'] as String?,
      );

  Map<String, Object?> toMap() => {
        'product_id': productId,
        'name': name,
        'qty': qty,
        'price': price,
        'cost': cost,
        'service': service,
        'note': _s(note),
        'staff_id': staffId,
        'commission_pct': commissionPct,
      };
}

/// A laundry order: the invoice given at drop-off and the work it starts.
/// It moves from received to washing, ready, out for delivery and delivered.
class Sale {
  int? id;
  DateTime date;
  int? partyId;
  String? partyName;
  String? partyPhone;
  double subtotal;
  double discount;
  double service;
  double tax;
  double total;
  double paid;

  /// cash, card, transfer, credit (pay later) or wallet (prepaid credit).
  String method;
  String? note;
  bool voided;
  List<SaleItem> items;

  /// The staff member who took the order.
  int? staffId;
  String? staffName;

  /// received, washing, ready, out (for delivery) or delivered.
  String status;

  /// When the order was promised.
  DateTime? dueAt;

  /// Express: done first and charged extra.
  bool express;

  /// The express surcharge included in the subtotal.
  double expressFee;

  /// Where the finished order waits, e.g. "B-12".
  String? rack;

  /// Delivered to the customer's address rather than collected.
  bool delivery;
  String? address;

  /// The delivery charge included in the subtotal.
  double deliveryFee;

  /// When it was ready and when it left the shop.
  DateTime? readyAt;
  DateTime? deliveredAt;

  /// Garments in the order (not kilos), for tags and the board.
  double pieces;

  Sale({
    this.id,
    required this.date,
    this.partyId,
    this.partyName,
    this.partyPhone,
    required this.subtotal,
    this.discount = 0,
    this.service = 0,
    this.tax = 0,
    required this.total,
    required this.paid,
    this.method = 'cash',
    this.note,
    this.voided = false,
    this.items = const [],
    this.staffId,
    this.staffName,
    this.status = 'received',
    this.dueAt,
    this.express = false,
    this.expressFee = 0,
    this.rack,
    this.delivery = false,
    this.address,
    this.deliveryFee = 0,
    this.readyAt,
    this.deliveredAt,
    this.pieces = 0,
  });

  static const statuses = ['received', 'washing', 'ready', 'out', 'delivered'];

  /// What the customer still owes on this order.
  double get due => total - paid;

  /// Still in the shop or on its way.
  bool get open => !voided && status != 'delivered';

  /// Past its promised time and not ready yet.
  bool isLate([DateTime? now]) =>
      open && (status == 'received' || status == 'washing') && dueAt != null && dueAt!.isBefore(now ?? DateTime.now());

  /// The next step on the board, or null when it is done.
  String? get nextStatus {
    if (!open) return null;
    final i = statuses.indexOf(status);
    if (i < 0 || i >= statuses.length - 1) return null;
    final next = statuses[i + 1];
    // Collected at the counter: ready goes straight to delivered.
    if (next == 'out' && !delivery) return 'delivered';
    return next;
  }

  /// The ticket number printed on the receipt and the tags.
  String get ticket => ticketOf(id);

  factory Sale.fromMap(Map<String, Object?> m, List<SaleItem> items) => Sale(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        partyId: m['party_id'] as int?,
        partyName: m['party_name'] as String?,
        partyPhone: m['party_phone'] as String?,
        subtotal: _d(m['subtotal']),
        discount: _d(m['discount']),
        service: _d(m['service']),
        tax: _d(m['tax']),
        total: _d(m['total']),
        paid: _d(m['paid']),
        method: (m['method'] as String?) ?? 'cash',
        note: m['note'] as String?,
        voided: (m['voided'] as int? ?? 0) == 1,
        items: items,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        status: (m['status'] as String?) ?? 'received',
        dueAt: _dt(m['due_at']),
        express: (m['express'] as int? ?? 0) == 1,
        expressFee: _d(m['express_fee']),
        rack: m['rack'] as String?,
        delivery: (m['delivery'] as int? ?? 0) == 1,
        address: m['address'] as String?,
        deliveryFee: _d(m['delivery_fee']),
        readyAt: _dt(m['ready_at']),
        deliveredAt: _dt(m['delivered_at']),
        pieces: _d(m['pieces']),
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'party_id': partyId,
        'subtotal': subtotal,
        'discount': discount,
        'service': service,
        'tax': tax,
        'total': total,
        'paid': paid,
        'method': method,
        'note': note,
        'staff_id': staffId,
        'status': status,
        'due_at': dueAt?.toIso8601String(),
        'express': express ? 1 : 0,
        'express_fee': expressFee,
        'rack': _s(rack),
        'delivery': delivery ? 1 : 0,
        'address': _s(address),
        'delivery_fee': deliveryFee,
        'ready_at': readyAt?.toIso8601String(),
        'delivered_at': deliveredAt?.toIso8601String(),
        'pieces': pieces,
      };
}

/// An order number as printed: five digits, e.g. 00042.
String ticketOf(int? id) => '${id ?? 0}'.padLeft(5, '0');

class PurchaseItem {
  int? productId;
  String name;
  double qty;
  double cost;

  PurchaseItem({this.productId, required this.name, required this.qty, required this.cost});

  double get total => qty * cost;

  factory PurchaseItem.fromMap(Map<String, Object?> m) => PurchaseItem(
      productId: m['product_id'] as int?, name: m['name'] as String, qty: _d(m['qty']), cost: _d(m['cost']));

  Map<String, Object?> toMap() => {'product_id': productId, 'name': name, 'qty': qty, 'cost': cost};
}

/// A bill from a supplier: detergents, hangers, bags, spare parts.
class Purchase {
  int? id;
  DateTime date;
  int? partyId;
  String? partyName;
  double total;
  double paid;
  String? note;
  List<PurchaseItem> items;

  Purchase({
    this.id,
    required this.date,
    this.partyId,
    this.partyName,
    required this.total,
    required this.paid,
    this.note,
    this.items = const [],
  });

  factory Purchase.fromMap(Map<String, Object?> m, List<PurchaseItem> items) => Purchase(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        partyId: m['party_id'] as int?,
        partyName: m['party_name'] as String?,
        total: _d(m['total']),
        paid: _d(m['paid']),
        note: m['note'] as String?,
        items: items,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'party_id': partyId,
        'total': total,
        'paid': paid,
        'note': note,
      };
}

/// A running cost: rent, electricity, water, salaries, machine repairs.
class Expense {
  int? id;
  DateTime date;
  String? category;
  double amount;
  String? note;

  Expense({this.id, required this.date, this.category, required this.amount, this.note});

  factory Expense.fromMap(Map<String, Object?> m) => Expense(
        id: m['id'] as int?,
        date: DateTime.parse(m['date'] as String),
        category: m['category'] as String?,
        amount: _d(m['amount']),
        note: m['note'] as String?,
      );

  Map<String, Object?> toMap() => {
        'id': id,
        'date': date.toIso8601String(),
        'category': category,
        'amount': amount,
        'note': note,
      };
}

class Report {
  final int count;
  final double sales, tax, discount, collected, cogs, gross, expenses, purchases;
  final double receivable, payable, stockCost, stockValue;
  final List<(String, double, double)> top;
  final List<(String, double)> expenseByCategory;

  const Report({
    required this.count,
    required this.sales,
    required this.tax,
    required this.discount,
    required this.collected,
    required this.cogs,
    required this.gross,
    required this.expenses,
    required this.purchases,
    required this.receivable,
    required this.payable,
    required this.stockCost,
    required this.stockValue,
    required this.top,
    required this.expenseByCategory,
  });

  double get net => gross - expenses;
}

/// A member of the shop's staff: who takes orders, washes, presses or
/// drives. Staff may earn a commission on what they sell.
class Staff {
  int? id;
  String name;
  String? phone;
  double commission;
  bool active;

  /// manager, cashier, washer, presser, driver or other.
  String role;

  /// Monthly salary, shown in the staff report.
  double salary;

  /// Working days (DateTime.monday..sunday) and hours ('HH:mm').
  List<int> days;
  String from;
  String to;

  Staff({
    this.id,
    required this.name,
    this.phone,
    this.commission = 0,
    this.active = true,
    this.role = 'cashier',
    this.salary = 0,
    List<int>? days,
    this.from = '08:00',
    this.to = '22:00',
  }) : days = days ?? const [1, 2, 3, 4, 6, 7];

  bool get isDriver => role == 'driver';

  static const roles = ['manager', 'cashier', 'washer', 'presser', 'driver', 'other'];

  factory Staff.fromMap(Map<String, Object?> m) => Staff(
        id: m['id'] as int?,
        name: m['name'] as String,
        phone: m['phone'] as String?,
        commission: _d(m['commission']),
        active: (m['active'] as int? ?? 1) == 1,
        role: m['role'] as String? ?? 'cashier',
        salary: _d(m['salary']),
        days: [
          for (final p in ((m['days'] as String?) ?? '1,2,3,4,6,7').split(','))
            if (int.tryParse(p) != null) int.parse(p)
        ],
        from: m['hours_from'] as String? ?? '08:00',
        to: m['hours_to'] as String? ?? '22:00',
      );

  Map<String, Object?> toMap() => {
        'name': name,
        'phone': phone,
        'commission': commission,
        'active': active ? 1 : 0,
        'role': role,
        'salary': salary,
        'days': days.join(','),
        'hours_from': from,
        'hours_to': to,
      };
}

/// A pickup from or a delivery to a customer's address, usually by a driver,
/// and the order it belongs to.
class Appointment {
  int? id;
  DateTime start;
  int minutes;
  int? partyId;
  String name;
  String? phone;
  String? email;

  /// Where to go.
  String? address;
  int? staffId;
  String? staffName;

  /// The order delivered (or made from a pickup).
  int? orderId;

  /// booked, confirmed, done, cancelled or no_show.
  String status;
  String? note;
  bool reminded;

  /// pickup or delivery.
  String kind;

  Appointment({
    this.id,
    required this.start,
    this.minutes = 30,
    this.partyId,
    required this.name,
    this.phone,
    this.email,
    this.address,
    this.staffId,
    this.staffName,
    this.orderId,
    this.status = 'booked',
    this.note,
    this.reminded = false,
    this.kind = 'pickup',
  });

  DateTime get end => start.add(Duration(minutes: minutes));

  /// Still to happen.
  bool get open => status == 'booked' || status == 'confirmed';

  static const statuses = ['booked', 'confirmed', 'done', 'cancelled', 'no_show'];
  static const kinds = ['pickup', 'delivery'];

  factory Appointment.fromMap(Map<String, Object?> m) => Appointment(
        id: m['id'] as int?,
        start: DateTime.parse(m['start'] as String),
        minutes: m['minutes'] as int? ?? 30,
        partyId: m['party_id'] as int?,
        name: m['name'] as String? ?? '',
        phone: m['phone'] as String?,
        email: m['email'] as String?,
        address: m['address'] as String?,
        staffId: m['staff_id'] as int?,
        staffName: m['staff_name'] as String?,
        orderId: m['order_id'] as int?,
        status: m['status'] as String? ?? 'booked',
        note: m['note'] as String?,
        reminded: (m['reminded'] as int? ?? 0) == 1,
        kind: m['kind'] as String? ?? 'pickup',
      );

  Map<String, Object?> toMap() => {
        'start': start.toIso8601String(),
        'minutes': minutes,
        'party_id': partyId,
        'name': name,
        'phone': phone,
        'email': email,
        'address': _s(address),
        'staff_id': staffId,
        'order_id': orderId,
        'status': status,
        'note': note,
        'reminded': reminded ? 1 : 0,
        'kind': kind,
      };
}

/// One staff member's work in a period: sale lines, net sales and commission.
class StaffCommission {
  final int staffId;
  final String name;
  final double services, net, commission;
  const StaffCommission(this.staffId, this.name, this.services, this.net, this.commission);
}

/// The counts on the orders board and the home screen.
class BoardCounts {
  final int received, washing, ready, out, late, deliveriesToday;
  final double revenueToday;
  const BoardCounts(this.received, this.washing, this.ready, this.out, this.late, this.deliveriesToday, this.revenueToday);

  /// Orders being worked on in the shop.
  int get inProcess => received + washing;
}
