import 'package:flutter/material.dart';

import '../app_state.dart';
import '../db.dart';
import '../laundry.dart';
import '../models.dart';
import '../widgets.dart';
import 'scanner.dart';

/// An icon for an item on the price list, from its name and kind.
IconData productIcon(Product p) {
  if (p.trackStock) return Icons.inventory_2_rounded;
  final n = '${p.name} ${p.category ?? ''}'.toLowerCase();
  bool has(List<String> w) => w.any(n.contains);
  if ((p.unit ?? '').contains('k') || has(['kg', 'كيلو', 'كجم'])) return Icons.scale_rounded;
  if (has(['blanket', 'duvet', 'quilt', 'بطانية', 'لحاف', 'مفرش', 'sheet', 'curtain', 'ستارة', 'carpet', 'سجاد', 'pillow', 'مخدة', 'towel', 'منشفة', 'فوطة'])) {
    return Icons.bed_rounded;
  }
  if (has(['suit', 'jacket', 'blazer', 'coat', 'بدلة', 'جاكيت', 'معطف', 'بشت', 'abaya', 'عباية', 'dress', 'فستان'])) {
    return Icons.dry_cleaning_rounded;
  }
  if (has(['shoe', 'حذاء', 'bag', 'حقيبة'])) return Icons.shopping_bag_rounded;
  if (!p.isGarment) return Icons.auto_awesome_rounded;
  return Icons.checkroom_rounded;
}

class ProductsScreen extends StatefulWidget {
  const ProductsScreen({super.key, this.lowOnly = false});
  final bool lowOnly;

  @override
  State<ProductsScreen> createState() => _ProductsScreenState();
}

class _ProductsScreenState extends State<ProductsScreen> {
  final _q = TextEditingController();
  List<Product> _items = [];
  List<String> _cats = [];
  String? _cat;
  late bool _low = widget.lowOnly;

  @override
  void initState() {
    super.initState();
    Db.productsChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Db.productsChanged.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    final items = await Db.products(q: _q.text.trim(), category: _cat, lowOnly: _low);
    final cats = await Db.categories();
    if (mounted) {
      setState(() {
        _items = items;
        _cats = cats;
      });
    }
  }

  Future<void> _edit([Product? p]) async {
    final saved = await Navigator.push<bool>(context, MaterialPageRoute(builder: (_) => ProductForm(product: p)));
    if (saved == true) _load();
  }

  Future<void> _scan() async {
    final code = await scanBarcode(context);
    if (code == null || !mounted) return;
    final p = await Db.productByBarcode(code);
    if (!mounted) return;
    if (p != null) {
      _edit(p);
    } else {
      final saved = await Navigator.push<bool>(
          context, MaterialPageRoute(builder: (_) => ProductForm(product: Product(name: '', barcode: code))));
      if (saved == true) _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr(_low ? 'low_stock' : 'products')),
        actions: [
          IconButton(
            tooltip: tr('low_stock'),
            icon: Icon(_low ? Icons.warning_amber_rounded : Icons.warning_amber_rounded),
            onPressed: () {
              setState(() => _low = !_low);
              _load();
            },
          ),
          if (hasCameraScan)
            IconButton(tooltip: tr('scan'), icon: const Icon(Icons.qr_code_scanner_rounded), onPressed: _scan),
        ],
      ),
      floatingActionButton: FloatingActionButton(onPressed: () => _edit(), child: const Icon(Icons.add_rounded)),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 12, 12, 0),
          child: TextField(
            controller: _q,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('search_or_scan')),
            onChanged: (_) => _load(),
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
              ? const Empty(icon: Icons.inventory_2_rounded)
              : ListView.separated(
                  padding: const EdgeInsets.only(bottom: 80),
                  itemCount: _items.length,
                  separatorBuilder: (_, __) => const Divider(height: 1),
                  itemBuilder: (_, i) {
                    final p = _items[i];
                    // A garment's first offered service is the price on the right; a suit
                    // that is never washed shows its dry cleaning price, not 0.
                    final first = p.isGarment && p.offered.isNotEmpty ? p.offered.first : null;
                    return ListTile(
                      onTap: () => _edit(p),
                      leading: CircleAvatar(child: Icon(productIcon(p), size: 20)),
                      title: Text(p.name),
                      subtitle: Text([
                        if ((p.category ?? '').isNotEmpty) p.category!,
                        if (p.isGarment)
                          for (final sv in p.offered.skip(1)) '${serviceName(sv)} ${app.money(p.priceOf(sv))}',
                        if ((p.barcode ?? '').isNotEmpty) p.barcode!,
                      ].join(' • ')),
                      trailing: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(app.money(first == null ? p.price : p.priceOf(first)),
                              style: const TextStyle(fontWeight: FontWeight.bold)),
                          if (first != null && first != services.first)
                            Text(serviceName(first), style: TextStyle(color: cs.outline, fontSize: 12)),
                          if (p.trackStock)
                            Text('${tr('stock')}: ${app.number(p.stock)} ${p.unit ?? ''}',
                                style: TextStyle(color: p.isLow ? Colors.orange.shade800 : cs.outline, fontSize: 12)),
                        ],
                      ),
                    );
                  },
                ),
        ),
      ]),
    );
  }
}

class ProductForm extends StatefulWidget {
  const ProductForm({super.key, this.product});
  final Product? product;

  @override
  State<ProductForm> createState() => _ProductFormState();
}

class _ProductFormState extends State<ProductForm> {
  final _form = GlobalKey<FormState>();
  late final Product p = widget.product ?? Product(name: '');
  late final _name = TextEditingController(text: p.name);
  late final _barcode = TextEditingController(text: p.barcode ?? '');
  late final _cat = TextEditingController(text: p.category ?? '');
  late final _price = TextEditingController(text: numText(p.price));
  late final _dry = TextEditingController(text: numText(p.priceDry));
  late final _iron = TextEditingController(text: numText(p.priceIron));
  late final _wash = TextEditingController(text: numText(p.priceWash));
  late final _cost = TextEditingController(text: numText(p.cost));
  late final _stock = TextEditingController(text: numText(p.stock));
  late final _unit = TextEditingController(text: p.unit ?? '');
  late final _low = TextEditingController(text: numText(p.lowStock));
  late bool _track = p.trackStock;
  List<String> _cats = [];

  @override
  void initState() {
    super.initState();
    Db.categories().then((c) => mounted ? setState(() => _cats = c) : null);
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    p
      ..name = _name.text.trim()
      ..barcode = _barcode.text.trim()
      ..category = _cat.text.trim()
      ..price = parseNum(_price.text) ?? 0
      ..priceDry = _track ? 0 : parseNum(_dry.text) ?? 0
      ..priceIron = _track ? 0 : parseNum(_iron.text) ?? 0
      ..priceWash = _track ? 0 : parseNum(_wash.text) ?? 0
      ..cost = parseNum(_cost.text) ?? 0
      ..stock = parseNum(_stock.text) ?? 0
      ..unit = _unit.text.trim()
      ..lowStock = parseNum(_low.text) ?? 0
      ..trackStock = _track;
    if (p.barcode!.isNotEmpty) {
      final other = await Db.productByBarcode(p.barcode!);
      if (other != null && other.id != p.id) {
        if (mounted) toast(context, '${tr('barcode')}: ${other.name}');
        return;
      }
    }
    await Db.saveProduct(p);
    if (mounted) Navigator.pop(context, true);
  }

  Future<void> _delete() async {
    if (!await confirm(context, tr('confirm_delete'))) return;
    await Db.deleteProduct(p.id!);
    if (mounted) Navigator.pop(context, true);
  }

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(height: 12, width: 12);
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr(p.id == null ? 'add_product' : 'edit_product')),
        actions: [if (p.id != null) IconButton(icon: const Icon(Icons.delete_outline_rounded), onPressed: _delete)],
      ),
      body: Form(
        key: _form,
        child: ListView(padding: const EdgeInsets.all(16), children: [
          TextFormField(
            controller: _name,
            autofocus: p.id == null,
            decoration: InputDecoration(labelText: tr('name')),
            validator: (v) => (v ?? '').trim().isEmpty ? tr('required') : null,
          ),
          gap,
          TextFormField(
            controller: _barcode,
            decoration: InputDecoration(
              labelText: tr('barcode'),
              suffixIcon: !hasCameraScan
                  ? null
                  : IconButton(
                icon: const Icon(Icons.qr_code_scanner_rounded),
                onPressed: () async {
                  final c = await scanBarcode(context);
                  if (c != null) _barcode.text = c;
                },
              ),
            ),
          ),
          gap,
          Autocomplete<String>(
            initialValue: TextEditingValue(text: _cat.text),
            optionsBuilder: (v) => _cats.where((c) => c.contains(v.text)),
            onSelected: (v) => _cat.text = v,
            fieldViewBuilder: (context, ctl, focus, onSubmit) => TextFormField(
              controller: ctl,
              focusNode: focus,
              decoration: InputDecoration(labelText: tr('category')),
              onChanged: (v) => _cat.text = v,
            ),
          ),
          gap,
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            secondary: const Icon(Icons.inventory_2_rounded),
            title: Text(tr('is_supply')),
            subtitle: Text(tr('supply_hint')),
            value: _track,
            onChanged: (v) => setState(() => _track = v),
          ),
          if (!_track) ...[
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(tr('prices_per_service'),
                  style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
            ),
            Row(children: [
              Expanded(child: NumField(controller: _price, label: tr('svc_wash_iron'))),
              gap,
              Expanded(child: NumField(controller: _dry, label: tr('svc_dry_clean'))),
            ]),
            gap,
            Row(children: [
              Expanded(child: NumField(controller: _iron, label: tr('svc_iron'))),
              gap,
              Expanded(child: NumField(controller: _wash, label: tr('svc_wash'))),
            ]),
            gap,
            NumField(controller: _cost, label: tr('cost')),
          ] else
            Row(children: [
              Expanded(child: NumField(controller: _price, label: tr('unit_price'), required: true)),
              gap,
              Expanded(child: NumField(controller: _cost, label: tr('cost'))),
            ]),
          gap,
          if (_track) ...[
            Row(children: [
              Expanded(child: NumField(controller: _stock, label: tr('stock'))),
              gap,
              Expanded(child: TextFormField(controller: _unit, decoration: InputDecoration(labelText: tr('unit')))),
            ]),
            gap,
            NumField(controller: _low, label: tr('low_stock_alert')),
          ] else
            TextFormField(controller: _unit, decoration: InputDecoration(labelText: tr('unit'), hintText: tr('per_kg'))),
          const SizedBox(height: 24),
          FilledButton.icon(onPressed: _save, icon: const Icon(Icons.check_rounded), label: Text(tr('save'))),
        ]),
      ),
    );
  }
}
