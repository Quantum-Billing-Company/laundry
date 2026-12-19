import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../laundry.dart';
import '../models.dart';
import '../sound.dart';
import '../widgets.dart';
import '../zatca/service.dart';
import 'clients.dart';
import 'orders.dart';
import 'products.dart';
import 'scanner.dart';
import 'staff.dart';

/// A garment with its service, or an extra, in the order being taken.
class CartLine {
  final Product product;
  String? service;
  double qty;
  double price;
  String? note;

  /// Who does this item (optional): their commission is counted on it.
  Staff? staff;
  CartLine(this.product, {this.service, this.qty = 1, this.staff, this.note}) : price = product.priceOf(service);
  double get total => qty * price;

  /// A garment (has a service), counted as pieces.
  bool get isGarment => service != null;

  String get title => service == null ? product.name : '${product.name} · ${serviceName(service)}';

  SaleItem toItem() => SaleItem(
        productId: product.id,
        name: product.name,
        qty: qty,
        price: price,
        cost: product.cost,
        service: service,
        note: note,
        staffId: staff?.id,
        commissionPct: staff?.commission ?? 0,
      );
}

class Cart extends ChangeNotifier {
  final lines = <CartLine>[];
  double discountValue = 0;
  bool discountPct = false;
  double servicePct = app.servicePct;
  Party? customer;

  /// Who takes the order; given to items as they are added (for commission).
  Staff? staff;

  /// Done first, at the express surcharge, and promised sooner.
  bool express = false;

  /// Delivered to the customer's address, for the delivery charge.
  bool delivery = false;
  String address = '';
  double deliveryFee = app.deliveryFee;

  /// When the order is promised; null = worked out from express and the settings.
  DateTime? dueAt;
  String rack = '';

  /// Sets the customer, their address and their standing discount.
  void setCustomer(Party? p) {
    customer = p;
    address = p?.address ?? '';
    if ((p?.discountPct ?? 0) > 0) {
      discountPct = true;
      discountValue = p!.discountPct;
    }
    notifyListeners();
  }

  /// Sets the staff member for every item, and for items added later.
  void setStaff(Staff? st) {
    staff = st;
    for (final l in lines) {
      l.staff = st;
    }
    notifyListeners();
  }

  /// Garments and extras, before the express and delivery charges.
  double get itemsTotal => r2(lines.fold(0.0, (a, l) => a + l.total));

  /// The garments' part, which express is charged on.
  double get garmentsTotal => r2(lines.where((l) => l.isGarment).fold(0.0, (a, l) => a + l.total));

  double get expressFee => express ? expressOf(garmentsTotal) : 0;
  double get deliveryCharge => delivery ? r2(deliveryFee) : 0;

  /// The discount as an amount, capped by the max-discount setting.
  double get discount {
    final a = discountPct ? itemsTotal * discountValue / 100 : discountValue;
    return r2(a.clamp(0, itemsTotal * app.maxDiscountPct / 100).toDouble());
  }

  /// Service charge: a percent of the order after discount.
  double get service => r2((subtotal - discount).clamp(0, double.infinity) * servicePct / 100);

  /// When the order will be ready.
  DateTime get promised => dueAt ?? promisedAt(DateTime.now(), express: express);

  void add(Product p, {String? service, double qty = 1, bool scanned = false}) {
    if (scanned) {
      Sounds.scan();
    } else {
      Sounds.add();
    }
    // Lines typed in (no product) and lines with a note are never merged.
    final i = p.id == null
        ? -1
        : lines.indexWhere((l) => l.product.id == p.id && l.service == service && l.note == null && l.staff?.id == staff?.id);
    if (i >= 0) {
      lines[i].qty += qty;
    } else {
      lines.add(CartLine(p, service: service, qty: qty, staff: staff));
    }
    notifyListeners();
  }

  void setQty(CartLine l, double q) {
    if (q <= 0) {
      lines.remove(l);
    } else {
      l.qty = q;
    }
    notifyListeners();
  }

  void clear() {
    lines.clear();
    discountValue = 0;
    discountPct = false;
    servicePct = app.servicePct;
    customer = null;
    staff = null;
    express = false;
    delivery = false;
    address = '';
    deliveryFee = app.deliveryFee;
    dueAt = null;
    rack = '';
    notifyListeners();
  }

  void changed() => notifyListeners();

  /// Pieces: garments only (a kilo of washing counts as its kilos).
  double get pieces => lines.where((l) => l.isGarment).fold(0.0, (a, l) => a + l.qty);
  double get count => lines.fold(0.0, (a, l) => a + l.qty);

  /// Items with the express and delivery charges.
  double get subtotal => r2(itemsTotal + expressFee + deliveryCharge);
  (double, double) get taxTotal => app.applyTax((subtotal - discount).clamp(0, double.infinity).toDouble() + service);
  double get tax => taxTotal.$1;
  double get total => taxTotal.$2;

  /// The order's lines, with the express and delivery charges as lines of
  /// their own so receipts and e-invoices show them.
  List<SaleItem> items() => [
        for (final l in lines) l.toItem(),
        if (expressFee > 0) SaleItem(name: tr('express_fee'), qty: 1, price: expressFee, cost: 0),
        if (deliveryCharge > 0) SaleItem(name: tr('delivery_fee'), qty: 1, price: deliveryCharge, cost: 0),
      ];
}

class SellScreen extends StatefulWidget {
  const SellScreen({super.key, this.customer, this.pickup});

  /// Filled in when the order starts from a customer or a pickup.
  final Party? customer;
  final Appointment? pickup;

  @override
  State<SellScreen> createState() => _SellScreenState();
}

class _SellScreenState extends State<SellScreen> {
  final cart = Cart();
  final _q = TextEditingController();
  List<Product> _items = [];
  List<String> _cats = [];
  String? _cat;
  String _service = services.first;

  @override
  void initState() {
    super.initState();
    _start();
    _load();
  }

  Future<void> _start() async {
    final c = widget.customer ?? (widget.pickup?.partyId == null ? null : await Db.party(widget.pickup!.partyId!));
    if (c != null && c.id != null) cart.setCustomer(c);
    if ((widget.pickup?.address ?? '').isNotEmpty) cart.address = widget.pickup!.address!;
    cart.setStaff(await defaultStaff());
  }

  /// A line typed in: a repair, an alteration or anything not on the list.
  Future<void> _addLine() async {
    final name = TextEditingController();
    final price = TextEditingController();
    final qty = TextEditingController(text: '1');
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('add_line')),
        content: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, autofocus: true, decoration: InputDecoration(labelText: tr('description'))),
          const SizedBox(height: 12),
          Row(children: [
            Expanded(child: NumField(controller: qty, label: tr('qty'))),
            const SizedBox(width: 8),
            Expanded(child: NumField(controller: price, label: tr('unit_price'))),
          ]),
        ]),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('ok'))),
        ],
      ),
    );
    final q = parseNum(qty.text) ?? 1;
    if (ok != true || name.text.trim().isEmpty || q <= 0) return;
    cart.add(Product(name: name.text.trim(), price: parseNum(price.text) ?? 0), qty: q);
  }

  Future<void> _load() async {
    final items = await Db.products(q: _q.text.trim(), category: _cat);
    final cats = await Db.categories();
    if (mounted) {
      setState(() {
        _items = items;
        _cats = cats;
      });
    }
  }

  /// Adds [p] with the chosen service, or asks which one when it doesn't take it.
  Future<void> _tap(Product p, {bool scanned = false}) async {
    if (!p.isGarment) {
      cart.add(p, scanned: scanned);
      return;
    }
    var s = _service;
    if (p.priceOf(s) <= 0) {
      final pick = await _pickService(p);
      if (pick == null) return;
      s = pick;
    }
    cart.add(p, service: s, scanned: scanned);
  }

  Future<String?> _pickService(Product p) => showModalBottomSheet<String>(
        context: context,
        builder: (ctx) => SafeArea(
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            ListTile(title: Text(p.name, style: const TextStyle(fontWeight: FontWeight.bold)), subtitle: Text(tr('choose_service'))),
            for (final s in p.offered)
              ListTile(
                leading: Icon(_serviceIcon(s)),
                title: Text(serviceName(s)),
                trailing: Text(app.money(p.priceOf(s))),
                onTap: () => Navigator.pop(ctx, s),
              ),
          ]),
        ),
      );

  Future<void> _byCode(String code) async {
    final p = await Db.productByBarcode(code.trim());
    if (!mounted) return;
    if (p == null) {
      toast(context, tr('not_found'));
    } else {
      await _tap(p, scanned: true);
      _q.clear();
      _load();
    }
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code != null) _byCode(code);
  }

  Future<void> _checkout() async {
    final done = await Navigator.push<bool>(
        context, MaterialPageRoute(builder: (_) => CheckoutScreen(cart: cart, pickup: widget.pickup)));
    if (done == true) {
      if (widget.pickup != null && mounted) {
        Navigator.pop(context);
        return;
      }
      cart.clear();
      cart.setStaff(await defaultStaff());
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final wide = MediaQuery.sizeOf(context).width > 800;
    final grid = Column(children: [
      _CustomerBar(cart: cart),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: SegmentedButton<String>(
            segments: [
              for (final s in services)
                ButtonSegment(value: s, icon: Icon(_serviceIcon(s), size: 18), label: Text(serviceName(s))),
            ],
            selected: {_service},
            showSelectedIcon: false,
            onSelectionChanged: (v) => setState(() => _service = v.first),
          ),
        ),
      ),
      Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 0),
        child: TextField(
          controller: _q,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.search_rounded),
            hintText: tr('search_or_scan'),
            suffixIcon: hasCameraScan
                ? IconButton(icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: _scan)
                : null,
          ),
          onChanged: (_) => _load(),
          // Hardware (USB/Bluetooth) scanners type the code and press Enter.
          onSubmitted: _byCode,
        ),
      ),
      if (_cats.isNotEmpty)
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
          child: Row(children: [
            for (final c in [null, ..._cats])
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: ChoiceChip(
                  label: Text(c ?? tr('all')),
                  selected: _cat == c,
                  onSelected: (_) {
                    setState(() => _cat = c);
                    _load();
                  },
                ),
              ),
          ]),
        ),
      Expanded(
        child: _items.isEmpty
            ? Center(
                child: TextButton.icon(
                  icon: const Icon(Icons.add_rounded),
                  label: Text(tr('add_product')),
                  onPressed: () async {
                    await Navigator.push(context, MaterialPageRoute(builder: (_) => const ProductForm()));
                    _load();
                  },
                ),
              )
            : GridView.builder(
                padding: const EdgeInsets.all(8),
                gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: 150, childAspectRatio: 0.95, mainAxisSpacing: 6, crossAxisSpacing: 6),
                itemCount: _items.length,
                itemBuilder: (_, i) {
                  final p = _items[i];
                  final price = p.isGarment ? p.priceOf(_service) : p.price;
                  final off = p.isGarment && price <= 0;
                  final out = p.trackStock && p.stock <= 0;
                  return Card(
                    clipBehavior: Clip.antiAlias,
                    color: out ? cs.errorContainer : null,
                    child: InkWell(
                      onTap: () => _tap(p),
                      onLongPress: () => _askQty(p),
                      child: Padding(
                        padding: const EdgeInsets.all(8),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          Icon(productIcon(p), color: off ? cs.outline : cs.primary, size: 30),
                          const SizedBox(height: 4),
                          Expanded(
                            child: Center(
                              child: Text(p.name,
                                  textAlign: TextAlign.center,
                                  maxLines: 2,
                                  overflow: TextOverflow.ellipsis,
                                  style: TextStyle(fontWeight: FontWeight.w600, color: off ? cs.outline : null)),
                            ),
                          ),
                          Text(off ? '—' : app.money(price),
                              textAlign: TextAlign.center,
                              style: TextStyle(color: off ? cs.outline : cs.primary, fontWeight: FontWeight.bold)),
                          if (p.trackStock)
                            Text(app.number(p.stock),
                                textAlign: TextAlign.center,
                                style: TextStyle(fontSize: 11, color: p.isLow ? Colors.orange.shade800 : cs.outline)),
                        ]),
                      ),
                    ),
                  );
                },
              ),
      ),
    ]);

    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('new_order')),
        actions: [
          IconButton(tooltip: tr('add_line'), icon: const Icon(Icons.playlist_add_rounded), onPressed: _addLine),
        ],
      ),
      body: wide
          ? Row(children: [
              Expanded(flex: 3, child: grid),
              const VerticalDivider(width: 1),
              Expanded(flex: 2, child: CartPanel(cart: cart, onCheckout: _checkout)),
            ])
          : grid,
      bottomNavigationBar: wide
          ? null
          : ListenableBuilder(
              listenable: cart,
              builder: (context, _) => SafeArea(
                child: Padding(
                  padding: const EdgeInsets.all(8),
                  child: FilledButton(
                    onPressed: cart.lines.isEmpty ? null : _checkout,
                    style: FilledButton.styleFrom(padding: const EdgeInsets.all(14)),
                    child: Row(children: [
                      Badge(
                        label: Text(app.number(cart.count)),
                        isLabelVisible: cart.lines.isNotEmpty,
                        child: const Icon(Icons.local_laundry_service_rounded),
                      ),
                      const SizedBox(width: 16),
                      Expanded(child: Text(tr('checkout'))),
                      Text(app.money(cart.total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                    ]),
                  ),
                ),
              ),
            ),
    );
  }

  Future<void> _askQty(Product p) async {
    final c = TextEditingController(text: '1');
    final q = await showDialog<double>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(p.name),
        content: NumField(controller: c, label: '${tr('qty')}${p.unit == null ? '' : ' (${p.unit})'}', autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, parseNum(c.text)), child: Text(tr('ok'))),
        ],
      ),
    );
    if (q == null || q <= 0) return;
    if (!p.isGarment) {
      cart.add(p, qty: q);
      return;
    }
    var s = _service;
    if (p.priceOf(s) <= 0) {
      final pick = await _pickService(p);
      if (pick == null) return;
      s = pick;
    }
    cart.add(p, service: s, qty: q);
  }
}

IconData _serviceIcon(String s) => switch (s) {
      'dry_clean' => Icons.dry_cleaning_rounded,
      'iron' => Icons.iron_rounded,
      'wash' => Icons.water_drop_rounded,
      _ => Icons.local_laundry_service_rounded,
    };

/// The customer of the order being taken, with search and quick add.
class _CustomerBar extends StatelessWidget {
  const _CustomerBar({required this.cart});
  final Cart cart;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) {
        final c = cart.customer;
        return Card(
          margin: const EdgeInsets.fromLTRB(12, 10, 12, 4),
          color: c == null ? cs.secondaryContainer : null,
          child: ListTile(
            leading: CircleAvatar(child: Icon(c == null ? Icons.person_search_rounded : Icons.person_rounded)),
            title: Text(c?.name ?? tr('choose_client')),
            subtitle: c == null
                ? Text(tr('quick_customer'))
                : Text([
                    clientLine(c),
                    if (c.balance > 0.004) '${tr('balance_due')}: ${app.money(c.balance)}',
                    if (c.credit > 0.004) tr('wallet_left').replaceAll('{amount}', app.money(c.credit)),
                  ].where((x) => x.isNotEmpty).join('  ·  ')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              final p = await pickClient(context);
              if (p != null && p.id != null) cart.setCustomer(p);
            },
          ),
        );
      },
    );
  }
}

/// The order's lines with quantity steppers; used inline on tablets and in checkout.
class CartPanel extends StatelessWidget {
  const CartPanel({super.key, required this.cart, this.onCheckout});
  final Cart cart;
  final VoidCallback? onCheckout;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: cart,
      builder: (context, _) {
        if (cart.lines.isEmpty) {
          return Center(
              child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(mainAxisSize: MainAxisSize.min, children: [
              Icon(Icons.local_laundry_service_outlined, size: 56, color: Theme.of(context).colorScheme.outline),
              const SizedBox(height: 8),
              Text(tr('cart_empty'),
                  textAlign: TextAlign.center, style: TextStyle(color: Theme.of(context).colorScheme.outline)),
            ]),
          ));
        }
        return Column(children: [
          if (app.multiStaff)
            ListTile(
              dense: true,
              leading: const Icon(Icons.badge_rounded),
              title: Text(tr('taken_by')),
              subtitle: Text(cart.staff?.name ?? tr('no_staff')),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                final st = await pickStaff(context);
                if (st != null) cart.setStaff(st.id == null ? null : st);
              },
            ),
          ListTile(
            dense: true,
            leading: const Icon(Icons.checkroom_rounded),
            title: Text(tr('total_pieces').replaceAll('{n}', app.number(cart.pieces))),
          ),
          const Divider(height: 1),
          Expanded(
            child: ListView.separated(
              itemCount: cart.lines.length,
              separatorBuilder: (_, __) => const Divider(height: 1),
              itemBuilder: (context, i) => _LineTile(cart: cart, line: cart.lines[i]),
            ),
          ),
          if (onCheckout != null)
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: FilledButton(
                  onPressed: onCheckout,
                  style: FilledButton.styleFrom(padding: const EdgeInsets.all(14)),
                  child: Row(children: [
                    Expanded(child: Text(tr('checkout'))),
                    Text(app.money(cart.total), style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold)),
                  ]),
                ),
              ),
            ),
        ]);
      },
    );
  }
}

class _LineTile extends StatelessWidget {
  const _LineTile({required this.cart, required this.line});
  final Cart cart;
  final CartLine line;

  /// Service, price and the counter note (colour, stains, damage).
  Future<void> _edit(BuildContext context) async {
    final price = TextEditingController(text: app.number(line.price));
    final note = TextEditingController(text: line.note ?? '');
    var service = line.service;
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(line.product.name),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            if (line.product.isGarment) ...[
              DropdownButtonFormField<String>(
                initialValue: service,
                decoration: InputDecoration(labelText: tr('service_type')),
                items: [for (final s in line.product.offered) DropdownMenuItem(value: s, child: Text(serviceName(s)))],
                onChanged: (v) => setD(() {
                  service = v;
                  price.text = app.number(line.product.priceOf(v));
                }),
              ),
              const SizedBox(height: 12),
            ],
            NumField(controller: price, label: tr('unit_price')),
            const SizedBox(height: 12),
            TextField(
              controller: note,
              autofocus: true,
              decoration: InputDecoration(labelText: tr('item_note_short'), hintText: tr('item_note')),
            ),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('ok'))),
          ],
        ),
      ),
    );
    if (ok != true) return;
    line
      ..service = service
      ..price = (parseNum(price.text) ?? line.price).clamp(0, double.infinity).toDouble()
      ..note = note.text.trim().isEmpty ? null : note.text.trim();
    cart.changed();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return ListTile(
      dense: true,
      title: Text(line.product.name, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: Text([
        if (line.service != null) serviceName(line.service),
        '${app.money(line.price)} × ${app.number(line.qty)} = ${app.money(line.total)}',
        if (line.note != null) line.note!,
        if (app.multiStaff && line.staff != null) line.staff!.name,
      ].join('  ·  ')),
      onTap: () => _edit(context),
      trailing: Row(mainAxisSize: MainAxisSize.min, children: [
        IconButton(
            icon: Icon(Icons.remove_circle_outline_rounded, color: cs.primary),
            onPressed: () => cart.setQty(line, line.qty - 1)),
        Text(app.number(line.qty), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
        IconButton(
            icon: Icon(Icons.add_circle_outline_rounded, color: cs.primary),
            onPressed: () => cart.setQty(line, line.qty + 1)),
      ]),
    );
  }
}

class CheckoutScreen extends StatefulWidget {
  const CheckoutScreen({super.key, required this.cart, this.pickup});
  final Cart cart;

  /// The pickup this order came from: it is marked done and linked.
  final Appointment? pickup;

  @override
  State<CheckoutScreen> createState() => _CheckoutScreenState();
}

class _CheckoutScreenState extends State<CheckoutScreen> {
  Cart get cart => widget.cart;
  final _discount = TextEditingController();
  final _paid = TextEditingController();
  final _note = TextEditingController();
  final _service = TextEditingController();
  late final _address = TextEditingController(text: cart.address);
  late final _fee = TextEditingController(text: numText(cart.deliveryFee));
  late final _rack = TextEditingController(text: cart.rack);

  /// cash, card or transfer: paid now; credit: pay on collection; wallet: prepaid credit.
  String _method = 'credit';
  bool _saving = false;
  bool _pct = false;

  void _applyDiscount() {
    final v = parseNum(_discount.text) ?? 0;
    final amount = _pct ? cart.itemsTotal * v / 100 : v;
    if (amount > cart.itemsTotal * app.maxDiscountPct / 100 + 0.004) {
      toast(context, '${tr('max_discount')}: ${app.number(app.maxDiscountPct)}%');
    }
    cart.discountValue = v;
    cart.discountPct = _pct;
    cart.changed();
  }

  @override
  void initState() {
    super.initState();
    _discount.text = numText(cart.discountValue);
    _pct = cart.discountPct;
    _service.text = numText(cart.servicePct);
    // A customer with prepaid credit pays from it by default.
    if ((cart.customer?.credit ?? 0) > 0.004) _method = 'wallet';
  }

  double get _paidValue {
    if (_method == 'credit') return parseNum(_paid.text) ?? 0;
    if (_method == 'wallet') {
      final credit = cart.customer?.credit ?? 0;
      return credit < cart.total ? credit : cart.total;
    }
    return parseNum(_paid.text) ?? cart.total;
  }

  Future<void> _pickCustomer() async {
    final p = await pickClient(context);
    if (p != null && p.id != null) {
      cart.setCustomer(p);
      _address.text = cart.address;
      _discount.text = numText(cart.discountValue);
      _pct = cart.discountPct;
      if (_method == 'wallet' && p.credit <= 0.004) _method = 'credit';
      setState(() {});
    }
  }

  Future<void> _pickDue() async {
    final cur = cart.promised;
    final d = await showDatePicker(
        context: context, initialDate: cur, firstDate: DateTime.now().subtract(const Duration(days: 1)), lastDate: DateTime.now().add(const Duration(days: 120)));
    if (d == null || !mounted) return;
    final t = await showTimePicker(context: context, initialTime: TimeOfDay.fromDateTime(cur));
    if (t == null) return;
    setState(() => cart.dueAt = DateTime(d.year, d.month, d.day, t.hour, t.minute));
  }

  Future<void> _finish() async {
    if (cart.lines.isEmpty || _saving) return;
    if (cart.customer == null) {
      toast(context, tr('customer_required'));
      return;
    }
    if (!app.allowNegativeStock) {
      for (final l in cart.lines) {
        if (l.product.trackStock && l.qty > l.product.stock) {
          toast(context, '${tr('stock_short')} ${l.product.name}');
          return;
        }
      }
    }
    cart.address = _address.text.trim();
    cart.rack = _rack.text.trim();
    setState(() => _saving = true);
    final total = cart.total;
    final paid = _paidValue;
    final sale = Sale(
      date: DateTime.now(),
      partyId: cart.customer?.id,
      subtotal: cart.subtotal,
      discount: cart.discount,
      service: cart.service,
      tax: cart.tax,
      total: total,
      // Change given back is not money received.
      paid: paid > total ? total : r2(paid),
      method: _method,
      note: _note.text.trim().isEmpty ? null : _note.text.trim(),
      items: cart.items(),
      staffId: cart.staff?.id,
      dueAt: cart.promised,
      express: cart.express,
      expressFee: cart.expressFee,
      delivery: cart.delivery,
      address: cart.delivery ? cart.address : null,
      deliveryFee: cart.deliveryCharge,
      rack: cart.rack,
    );
    final int id;
    try {
      id = await Db.saveSale(sale);
    } catch (e) {
      if (mounted) {
        setState(() => _saving = false);
        toast(context, '$e');
      }
      return;
    }
    if (widget.pickup?.id != null) {
      await Db.setAppointment(widget.pickup!.id!, {'status': 'done', 'order_id': id});
    }
    // Saudi Phase 2: sign now so the receipt carries the signed QR code.
    if (app.zatcaPhase2) {
      try {
        final saved = await Db.sale(id);
        if (saved != null) await Zatca.sign(saved);
      } catch (e) {
        if (mounted) toast(context, 'ZATCA: $e');
      }
    }
    Db.ordersChanged.value++;
    if (!mounted) return;
    final change = paid > total && _method != 'credit' && _method != 'wallet' ? paid - total : 0.0;
    await Navigator.pushReplacement(
      context,
      MaterialPageRoute(builder: (_) => OrderScreen(id: id, change: change, justSold: true)),
      result: true,
    );
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    const gap = SizedBox(height: 12);
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('checkout')),
        actions: [
          IconButton(
            tooltip: tr('clear_cart'),
            icon: const Icon(Icons.remove_shopping_cart_rounded),
            onPressed: () async {
              if (await confirm(context, tr('clear_cart'))) {
                cart.clear();
                if (context.mounted) Navigator.pop(context);
              }
            },
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: cart,
        builder: (context, _) {
          final wallet = cart.customer?.credit ?? 0;
          final change = _paidValue - cart.total;
          return ListView(padding: const EdgeInsets.all(12), children: [
            Card(
              child: SizedBox(height: (cart.lines.length * 64.0 + 56).clamp(120, 340).toDouble(), child: CartPanel(cart: cart)),
            ),
            const SizedBox(height: 8),
            Card(
              color: cart.customer == null ? cs.errorContainer : null,
              child: ListTile(
                leading: const Icon(Icons.person_rounded),
                title: Text(cart.customer?.name ?? tr('choose_client')),
                subtitle: cart.customer == null ? Text(tr('customer_required')) : Text(clientLine(cart.customer!)),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: _pickCustomer,
              ),
            ),
            Card(
              child: Column(children: [
                SwitchListTile(
                  secondary: Icon(Icons.bolt_rounded, color: cart.express ? Colors.orange.shade800 : null),
                  title: Text(tr('express')),
                  subtitle: Text(tr('express_hint').replaceAll('{pct}', app.number(app.expressPct)) +
                      (cart.express ? '  ·  ${app.money(cart.expressFee)}' : '')),
                  value: cart.express,
                  onChanged: (v) {
                    cart.express = v;
                    cart.dueAt = null;
                    cart.changed();
                  },
                ),
                ListTile(
                  leading: const Icon(Icons.event_available_rounded),
                  title: Text(tr('due_at')),
                  subtitle: Text(app.dateTime(cart.promised)),
                  trailing: const Icon(Icons.edit_calendar_rounded),
                  onTap: _pickDue,
                ),
                SwitchListTile(
                  secondary: const Icon(Icons.delivery_dining_rounded),
                  title: Text(tr(cart.delivery ? 'deliver_home' : 'collect_in_shop')),
                  value: cart.delivery,
                  onChanged: (v) {
                    cart.delivery = v;
                    cart.changed();
                  },
                ),
                if (cart.delivery)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                    child: Row(children: [
                      Expanded(
                        flex: 3,
                        child: TextField(
                          controller: _address,
                          decoration: InputDecoration(labelText: tr('address'), prefixIcon: const Icon(Icons.place_rounded)),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: NumField(
                          controller: _fee,
                          label: tr('delivery_fee'),
                          onChanged: (v) {
                            cart.deliveryFee = (parseNum(v) ?? 0).clamp(0, double.infinity).toDouble();
                            cart.changed();
                          },
                        ),
                      ),
                    ]),
                  ),
              ]),
            ),
            gap,
            Row(children: [
              Expanded(
                child: NumField(
                  controller: _discount,
                  label: '${tr('discount')}${_pct ? ' %' : ''}',
                  onChanged: (_) => _applyDiscount(),
                ),
              ),
              const SizedBox(width: 8),
              SegmentedButton<bool>(
                segments: [
                  ButtonSegment(value: false, label: Text(app.currency)),
                  const ButtonSegment(value: true, label: Text('%')),
                ],
                selected: {_pct},
                showSelectedIcon: false,
                onSelectionChanged: (s) {
                  setState(() => _pct = s.first);
                  _applyDiscount();
                },
              ),
              const SizedBox(width: 8),
              SizedBox(
                width: 110,
                child: TextField(
                  controller: _rack,
                  decoration: InputDecoration(labelText: tr('rack'), hintText: 'B-12'),
                ),
              ),
            ]),
            gap,
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: SegmentedButton<String>(
                segments: [
                  ButtonSegment(value: 'credit', icon: const Icon(Icons.schedule_rounded), label: Text(tr('pay_on_collect'))),
                  for (final m in ['cash', 'card', 'transfer']) ButtonSegment(value: m, label: Text(tr(m))),
                  if (wallet > 0.004)
                    ButtonSegment(value: 'wallet', icon: const Icon(Icons.account_balance_wallet_rounded), label: Text(tr('wallet'))),
                ],
                selected: {_method},
                showSelectedIcon: false,
                onSelectionChanged: (s) => setState(() {
                  _method = s.first;
                  _paid.text = '';
                }),
              ),
            ),
            if (_method == 'wallet')
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(tr('wallet_left').replaceAll('{amount}', app.money(wallet)), textAlign: TextAlign.center),
              ),
            if (_method != 'wallet') ...[
              gap,
              NumField(
                controller: _paid,
                label: '${tr('paid')}${_method == 'credit' ? '' : ' (${app.money(cart.total)})'}',
                onChanged: (_) => setState(() {}),
              ),
            ],
            gap,
            TextField(controller: _note, decoration: InputDecoration(labelText: tr('note'))),
            gap,
            Card(
              color: cs.primaryContainer,
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Column(children: [
                  KV(tr('pieces'), app.number(cart.pieces)),
                  KV(tr('subtotal'), app.money(cart.itemsTotal)),
                  if (cart.expressFee > 0) KV(tr('express_fee'), app.money(cart.expressFee)),
                  if (cart.deliveryCharge > 0) KV(tr('delivery_fee'), app.money(cart.deliveryCharge)),
                  if (cart.discount > 0) KV(tr('discount'), '- ${app.money(cart.discount)}'),
                  if (cart.service > 0) KV('${tr('service')} ${app.number(cart.servicePct)}%', app.money(cart.service)),
                  if (app.taxMode != TaxMode.none) KV('${tr('tax')} ${app.number(app.taxRate)}%', app.money(cart.tax)),
                  const Divider(),
                  KV(tr('total'), app.money(cart.total), bold: true),
                  if (change > 0.004 && _method != 'credit')
                    KV(tr('change'), app.money(change), bold: true, color: Colors.green.shade800),
                  if (change < -0.004) KV(tr('due_on_collect'), app.money(-change), bold: true, color: cs.error),
                ]),
              ),
            ),
            gap,
            FilledButton.icon(
              onPressed: cart.lines.isEmpty || _saving ? null : _finish,
              style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
              icon: const Icon(Icons.check_circle_outline_rounded),
              label: Text(tr('take_order'), style: const TextStyle(fontSize: 18)),
            ),
          ]);
        },
      ),
    );
  }
}
