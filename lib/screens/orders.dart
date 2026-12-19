import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../app_state.dart';
import '../db.dart';
import '../laundry.dart';
import '../models.dart';
import '../receipt.dart';
import '../send.dart';
import '../widgets.dart';
import '../zatca/service.dart';
import 'appointments.dart';
import 'clients.dart';
import 'scanner.dart';

/// Finds an order by scanning its ticket or tag, or typing its number, and opens it.
Future<void> findOrder(BuildContext context) async {
  String? code;
  if (hasCameraScan) {
    code = await scanBarcode(context);
  } else {
    final c = TextEditingController();
    code = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('scan_ticket')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(labelText: tr('ticket'), prefixIcon: const Icon(Icons.qr_code_rounded)),
          // A USB scanner types the code and presses Enter.
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(tr('ok'))),
        ],
      ),
    );
  }
  if (code == null || code.trim().isEmpty || !context.mounted) return;
  final s = await Db.orderByCode(code);
  if (!context.mounted) return;
  if (s == null) {
    toast(context, tr('ticket_not_found'));
    return;
  }
  await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderScreen(id: s.id!)));
}

/// The orders board: in process, ready, out for delivery, and delivered.
class OrdersScreen extends StatefulWidget {
  const OrdersScreen({super.key, this.tab = 0});
  final int tab;

  @override
  State<OrdersScreen> createState() => _OrdersScreenState();
}

class _OrdersScreenState extends State<OrdersScreen> with SingleTickerProviderStateMixin {
  static const _tabs = [
    ['received', 'washing'],
    ['ready'],
    ['out'],
    ['delivered'],
  ];
  late final _tc = TabController(length: _tabs.length, vsync: this, initialIndex: widget.tab);
  final _q = TextEditingController();
  List<Sale>? _items;
  BoardCounts? _b;

  @override
  void initState() {
    super.initState();
    _tc.addListener(() {
      if (!_tc.indexIsChanging) _load();
    });
    Db.ordersChanged.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Db.ordersChanged.removeListener(_load);
    _tc.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final items = await Db.orders(statuses: _tabs[_tc.index], q: _q.text.trim(), limit: _tc.index == 3 ? 100 : 500);
    final b = await Db.board();
    if (mounted) {
      setState(() {
        _items = items;
        _b = b;
      });
    }
  }

  Future<void> _open(Sale s) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => OrderScreen(id: s.id!)));
    _load();
  }

  /// One tap moves an order on: start, ready, out, delivered.
  Future<void> _advance(Sale s) async {
    final next = s.nextStatus;
    if (next == null) return;
    if (next == 'delivered' && s.due > 0.004) {
      await _open(s); // collect the payment there
      return;
    }
    await Db.setOrderStatus(s.id!, next);
    if (mounted) toast(context, tr('status_changed').replaceAll('{status}', tr('os_$next')));
    if (next == 'ready' && mounted && (s.partyPhone ?? '').isNotEmpty) {
      final full = await Db.sale(s.id!);
      if (full != null && mounted && await confirm(context, tr('notify_ready'))) {
        await whatsapp(full.partyPhone!, orderMessage(full));
      }
    }
    _load();
  }

  String _tabLabel(int i) {
    final b = _b;
    final n = b == null ? null : [b.inProcess, b.ready, b.out, null][i];
    final label = tr(['in_process', 'ready_orders', 'os_out', 'os_delivered'][i]);
    return n == null ? label : '$label ($n)';
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final cs = Theme.of(context).colorScheme;
    final now = DateTime.now();
    return Scaffold(
      appBar: BlueBar(
        title: Text(tr('orders')),
        actions: [
          IconButton(
            tooltip: tr('scan_ticket'),
            icon: const Icon(Icons.qr_code_scanner_rounded),
            onPressed: () async {
              await findOrder(context);
              _load();
            },
          ),
        ],
        bottom: TabBar(
          controller: _tc,
          isScrollable: true,
          tabAlignment: TabAlignment.start,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: [for (var i = 0; i < _tabs.length; i++) Tab(text: _tabLabel(i))],
        ),
      ),
      body: Column(children: [
        Padding(
          padding: const EdgeInsets.all(12),
          child: TextField(
            controller: _q,
            decoration: InputDecoration(prefixIcon: const Icon(Icons.search_rounded), hintText: tr('search_order')),
            onChanged: (_) => _load(),
          ),
        ),
        Expanded(
          child: items == null
              ? const Center(child: CircularProgressIndicator())
              : items.isEmpty
                  ? Empty(icon: Icons.local_laundry_service_rounded, message: tr('no_orders'))
                  : RefreshIndicator(
                      onRefresh: _load,
                      child: ListView.builder(
                        padding: const EdgeInsets.fromLTRB(8, 0, 8, 32),
                        itemCount: items.length,
                        itemBuilder: (context, i) {
                          final s = items[i];
                          final late = s.isLate(now);
                          final next = s.nextStatus;
                          final waiting = s.readyAt == null ? 0 : now.difference(s.readyAt!).inDays;
                          return Card(
                            child: InkWell(
                              borderRadius: BorderRadius.circular(22),
                              onTap: () => _open(s),
                              child: Padding(
                                padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
                                child: Row(children: [
                                  Container(
                                    width: 64,
                                    padding: const EdgeInsets.symmetric(vertical: 6),
                                    decoration: BoxDecoration(
                                      color: (late ? cs.error : statusColors[s.status]!).withValues(alpha: 0.12),
                                      borderRadius: BorderRadius.circular(16),
                                    ),
                                    child: Column(children: [
                                      Text('#${s.ticket}',
                                          style: TextStyle(fontWeight: FontWeight.bold, color: late ? cs.error : null)),
                                      Text('${app.number(s.pieces)} ${tr('pieces')}',
                                          style: const TextStyle(fontSize: 10), textAlign: TextAlign.center),
                                    ]),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                      Row(children: [
                                        Flexible(
                                          child: Text(s.partyName ?? tr('walk_in'),
                                              maxLines: 1,
                                              overflow: TextOverflow.ellipsis,
                                              style: const TextStyle(fontWeight: FontWeight.w600)),
                                        ),
                                        if (s.express) ...[
                                          const SizedBox(width: 6),
                                          Icon(Icons.bolt_rounded, size: 18, color: Colors.orange.shade800),
                                        ],
                                        if (s.delivery) ...[
                                          const SizedBox(width: 4),
                                          Icon(Icons.delivery_dining_rounded, size: 18, color: cs.primary),
                                        ],
                                      ]),
                                      Text(
                                        [
                                          if (s.dueAt != null && s.open) '${tr('due_at')}: ${app.dateTime(s.dueAt!)}',
                                          if (s.deliveredAt != null) app.dateTime(s.deliveredAt!),
                                          if ((s.rack ?? '').isNotEmpty) '${tr('rack')} ${s.rack}',
                                          if (s.status == 'ready' && waiting > 0)
                                            tr('waiting_days').replaceAll('{n}', '$waiting'),
                                        ].join('  ·  '),
                                        style: TextStyle(fontSize: 12, color: cs.outline),
                                      ),
                                      const SizedBox(height: 4),
                                      Wrap(
                                        spacing: 8,
                                        runSpacing: 4,
                                        alignment: WrapAlignment.spaceBetween,
                                        crossAxisAlignment: WrapCrossAlignment.center,
                                        children: [
                                          StatusPill(s.status, late: late),
                                          Text.rich(TextSpan(children: [
                                            TextSpan(
                                                text: app.money(s.total),
                                                style: const TextStyle(fontWeight: FontWeight.bold)),
                                            if (s.due > 0.004)
                                              TextSpan(
                                                  text: '  (${tr('due')} ${app.money(s.due)})',
                                                  style: TextStyle(fontSize: 11, color: cs.error)),
                                          ])),
                                        ],
                                      ),
                                    ]),
                                  ),
                                  if (next != null)
                                    IconButton.filledTonal(
                                      tooltip: tr('os_next_$next'),
                                      icon: Icon(statusIcons[next]),
                                      onPressed: () => _advance(s),
                                    ),
                                ]),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
        ),
      ]),
    );
  }
}

/// One order: its progress, items, payment and everything to print or send.
class OrderScreen extends StatefulWidget {
  const OrderScreen({super.key, required this.id, this.change = 0, this.justSold = false});
  final int id;
  final double change;
  final bool justSold;

  @override
  State<OrderScreen> createState() => _OrderScreenState();
}

class _OrderScreenState extends State<OrderScreen> {
  Sale? _s;
  Party? _customer;
  List<Map<String, Object?>> _docs = [];
  List<Appointment> _trips = [];
  bool _sending = false;
  bool _loaded = false;

  @override
  void initState() {
    super.initState();
    Zatca.changes.addListener(_load);
    _load();
  }

  @override
  void dispose() {
    Zatca.changes.removeListener(_load);
    super.dispose();
  }

  Future<void> _load() async {
    // Reloads can overlap (a background ZATCA send), so print only once.
    final first = !_loaded;
    _loaded = true;
    final s = await Db.sale(widget.id);
    final docs = <Map<String, Object?>>[];
    for (final t in ['388', '381']) {
      final d = await Db.zatcaDoc(widget.id, t);
      if (d != null) docs.add(d);
    }
    final c = s?.partyId == null ? null : await Db.party(s!.partyId!);
    final trips = await Db.orderAppointments(widget.id);
    if (mounted) {
      setState(() {
        _s = s;
        _docs = docs;
        _customer = c;
        _trips = trips;
      });
    }
    if (first && s != null && widget.justSold) {
      try {
        if (app.autoPrint) await printReceipt(s, direct: true);
        if (app.printTags) await printTags(s, direct: true);
      } catch (e) {
        if (mounted) toast(context, '${tr('print_failed')}: $e');
      }
    }
  }

  Future<void> _void() async {
    if (!await confirm(context, tr('void_confirm'))) return;
    await Db.voidSale(widget.id);
    // A signed invoice is cancelled with a credit note, never deleted.
    final s = await Db.sale(widget.id);
    if (s != null && _docs.any((d) => d['type'] == '388')) {
      try {
        await Zatca.sign(s, type: '381');
      } catch (e) {
        if (mounted) toast(context, 'ZATCA: $e');
      }
    }
    Db.ordersChanged.value++;
    _load();
  }

  /// Takes what the customer still owes; returns true when it was paid.
  Future<bool> _collect() async {
    final s = _s!;
    final credit = _customer?.credit ?? 0;
    final amount = TextEditingController(text: app.number(s.due));
    var method = credit >= s.due - 0.004 ? 'wallet' : 'cash';
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setD) => AlertDialog(
          title: Text(tr('collect')),
          content: Column(mainAxisSize: MainAxisSize.min, children: [
            KV(tr('due'), app.money(s.due), bold: true),
            const SizedBox(height: 8),
            Wrap(spacing: 6, children: [
              for (final m in ['cash', 'card', 'transfer', if (credit > 0.004) 'wallet'])
                ChoiceChip(label: Text(tr(m)), selected: method == m, onSelected: (_) => setD(() => method = m)),
            ]),
            if (method == 'wallet')
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(tr('wallet_left').replaceAll('{amount}', app.money(credit))),
              ),
            const SizedBox(height: 12),
            NumField(controller: amount, label: tr('amount'), autofocus: true),
          ]),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(tr('cancel'))),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: Text(tr('collect'))),
          ],
        ),
      ),
    );
    if (ok != true) return false;
    var v = parseNum(amount.text) ?? 0;
    if (method == 'wallet' && v > credit) v = credit;
    if (v <= 0) return false;
    await Db.payOrder(widget.id, v, method);
    if (mounted) toast(context, tr('payment_taken'));
    await _load();
    return true;
  }

  Future<void> _advance() async {
    final s = _s!;
    final next = s.nextStatus;
    if (next == null) return;
    if (next == 'delivered' && s.due > 0.004) {
      if (!await _collect()) return;
    }
    if (next == 'ready' && (s.rack ?? '').isEmpty) await _setRack();
    await Db.setOrderStatus(widget.id, next);
    await _load();
    if (!mounted) return;
    toast(context, tr('status_changed').replaceAll('{status}', tr('os_$next')));
    if (next == 'ready' && (_s?.partyPhone ?? '').isNotEmpty && await confirm(context, tr('notify_ready'))) {
      await whatsapp(_s!.partyPhone!, orderMessage(_s!));
    }
    if (next == 'out' && _trips.every((t) => t.kind != 'delivery') && mounted) await _bookDelivery();
  }

  Future<void> _setRack() async {
    final c = TextEditingController(text: _s?.rack ?? '');
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('rack')),
        content: TextField(
          controller: c,
          autofocus: true,
          decoration: InputDecoration(hintText: tr('rack_hint')),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text), child: Text(tr('save'))),
        ],
      ),
    );
    if (v == null) return;
    await Db.setRack(widget.id, v);
    await _load();
  }

  Future<void> _bookDelivery() async {
    final s = _s!;
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => AppointmentForm(
          day: DateTime.now(),
          client: _customer,
          kind: 'delivery',
          orderId: s.id,
          address: s.address,
        ),
      ),
    );
    _load();
  }

  Future<void> _send(Map<String, Object?> d) async {
    setState(() => _sending = true);
    final st = await Zatca.send(d['id'] as int);
    if (!mounted) return;
    setState(() => _sending = false);
    toast(context, tr('zatca_$st'));
    _load();
  }

  Widget _zatcaCard(Map<String, Object?> d) {
    final st = d['status'] as String;
    final color = switch (st) {
      'reported' => Colors.green.shade700,
      'rejected' => Theme.of(context).colorScheme.error,
      _ => Colors.orange.shade800,
    };
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Icon(st == 'reported' ? Icons.verified_rounded : Icons.cloud_upload_rounded, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text('${tr(d['type'] == '381' ? 'credit_note' : 'zatca_invoice')} • ${tr('zatca_$st')}',
                  style: TextStyle(fontWeight: FontWeight.bold, color: color)),
            ),
          ]),
          if ((d['message'] as String? ?? '').isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: Text(d['message'] as String, style: const TextStyle(fontSize: 12)),
            ),
          if (st != 'reported') ...[
            const SizedBox(height: 8),
            FilledButton.tonalIcon(
              onPressed: _sending ? null : () => _send(d),
              icon: _sending
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                  : const Icon(Icons.send_rounded),
              label: Text(tr('zatca_send')),
            ),
          ],
        ]),
      ),
    );
  }

  /// The steps of the order, the current one highlighted.
  Widget _progress(Sale s) {
    final steps = [for (final st in Sale.statuses) if (st != 'out' || s.delivery) st];
    final at = steps.indexOf(s.status);
    final cs = Theme.of(context).colorScheme;
    return Row(children: [
      for (var i = 0; i < steps.length; i++) ...[
        Expanded(
          child: Column(children: [
            CircleAvatar(
              radius: 18,
              backgroundColor: i <= at ? statusColors[steps[i]] : cs.surfaceContainerHighest,
              child: Icon(statusIcons[steps[i]], size: 18, color: i <= at ? Colors.white : cs.outline),
            ),
            const SizedBox(height: 4),
            Text(tr('os_${steps[i]}'),
                textAlign: TextAlign.center,
                maxLines: 2,
                style: TextStyle(fontSize: 11, fontWeight: i == at ? FontWeight.bold : null)),
          ]),
        ),
      ],
    ]);
  }

  @override
  Widget build(BuildContext context) {
    final s = _s;
    final cs = Theme.of(context).colorScheme;
    final next = s?.nextStatus;
    return Scaffold(
      appBar: BlueBar(
        title: Text('${tr('order')} #${s?.ticket ?? ticketOf(widget.id)}'),
        actions: [
          if (s != null && !s.voided)
            PopupMenuButton<String>(
              onSelected: (v) async {
                switch (v) {
                  case 'void':
                    await _void();
                  case 'reopen':
                    await Db.setOrderStatus(widget.id, 'washing');
                    _load();
                  case 'rack':
                    await _setRack();
                  case 'delivery':
                    await _bookDelivery();
                  case 'customer':
                    if (s.partyId != null) {
                      await Navigator.push(context, MaterialPageRoute(builder: (_) => ClientScreen(id: s.partyId!)));
                      _load();
                    }
                }
              },
              itemBuilder: (_) => [
                PopupMenuItem(value: 'rack', child: Text(tr('rack_set'))),
                if (s.open) PopupMenuItem(value: 'delivery', child: Text(tr('book_delivery'))),
                if (s.status == 'ready' || s.status == 'out' || s.status == 'delivered')
                  PopupMenuItem(value: 'reopen', child: Text(tr('reopen'))),
                if (s.partyId != null) PopupMenuItem(value: 'customer', child: Text(tr('client_file'))),
                PopupMenuItem(value: 'void', child: Text(tr('void'))),
              ],
            ),
        ],
      ),
      body: s == null
          ? const Center(child: CircularProgressIndicator())
          : ListView(padding: const EdgeInsets.all(16), children: [
              if (widget.justSold) ...[
                Icon(Icons.check_circle_rounded, size: 64, color: Colors.green.shade700),
                Text(tr('order_saved'), textAlign: TextAlign.center, style: Theme.of(context).textTheme.titleLarge),
                if (widget.change > 0.004)
                  Text('${tr('change')}: ${app.money(widget.change)}',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: Colors.green.shade800)),
                const SizedBox(height: 12),
              ],
              if (s.voided)
                Card(
                  color: cs.errorContainer,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Text(tr('voided'), textAlign: TextAlign.center, style: TextStyle(color: cs.onErrorContainer)),
                  ),
                ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text('#${s.ticket}', style: Theme.of(context).textTheme.headlineSmall),
                        if (s.express)
                          Chip(
                            avatar: Icon(Icons.bolt_rounded, color: Colors.orange.shade800, size: 18),
                            label: Text(tr('express')),
                            visualDensity: VisualDensity.compact,
                          ),
                        StatusPill(s.status, late: s.isLate()),
                      ],
                    ),
                    const SizedBox(height: 12),
                    if (!s.voided) _progress(s),
                    if (next != null) ...[
                      const SizedBox(height: 12),
                      FilledButton.icon(
                        onPressed: _advance,
                        style: FilledButton.styleFrom(
                            padding: const EdgeInsets.all(14), backgroundColor: statusColors[next]),
                        icon: Icon(statusIcons[next]),
                        label: Text(next == 'delivered' && s.due > 0.004
                            ? tr('collect_and_deliver')
                            : tr('os_next_$next')),
                      ),
                    ],
                  ]),
                ),
              ),
              Card(
                child: Column(children: [
                  ListTile(
                    leading: const Icon(Icons.person_rounded),
                    title: Text(s.partyName ?? tr('walk_in')),
                    subtitle: Text([
                      if ((s.partyPhone ?? '').isNotEmpty) s.partyPhone!,
                      if ((_customer?.note ?? '').isNotEmpty) _customer!.note!,
                    ].join('\n')),
                    trailing: (s.partyPhone ?? '').isEmpty
                        ? null
                        : Row(mainAxisSize: MainAxisSize.min, children: [
                            IconButton(
                              tooltip: tr('call_customer'),
                              icon: const Icon(Icons.call_rounded),
                              onPressed: () => launchUrl(Uri(scheme: 'tel', path: s.partyPhone)),
                            ),
                            IconButton(
                              tooltip: tr(s.status == 'ready' ? 'notify_ready' : 'notify_received'),
                              icon: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
                              onPressed: () => whatsapp(
                                  s.partyPhone!, orderMessage(s, key: s.status == 'ready' ? 'ready_msg' : 'received_msg')),
                            ),
                          ]),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.event_available_rounded),
                    title: Text(tr('due_at')),
                    trailing: Text(s.dueAt == null ? '-' : app.dateTime(s.dueAt!)),
                  ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.shelves),
                    title: Text(tr('rack')),
                    trailing: Text((s.rack ?? '').isEmpty ? '-' : s.rack!),
                    onTap: _setRack,
                  ),
                  if (s.delivery)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.delivery_dining_rounded),
                      title: Text(tr('deliver_home')),
                      subtitle: Text(s.address ?? ''),
                    ),
                  for (final t in _trips)
                    ListTile(
                      dense: true,
                      leading: Icon(t.kind == 'pickup' ? Icons.move_to_inbox_rounded : Icons.outbox_rounded),
                      title: Text('${tr('kind_${t.kind}')}  ·  ${app.dateTime(t.start)}'),
                      subtitle: Text([tr('st_${t.status}'), if (t.staffName != null) t.staffName!].join('  ·  ')),
                    ),
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.schedule_rounded),
                    title: Text(tr('date')),
                    trailing: Text(app.dateTime(s.date)),
                  ),
                  if (s.readyAt != null)
                    ListTile(
                      dense: true,
                      leading: Icon(statusIcons['ready']),
                      title: Text(tr('os_ready')),
                      trailing: Text(app.dateTime(s.readyAt!)),
                    ),
                  if (s.deliveredAt != null)
                    ListTile(
                      dense: true,
                      leading: Icon(statusIcons['delivered']),
                      title: Text(tr('os_delivered')),
                      trailing: Text(app.dateTime(s.deliveredAt!)),
                    ),
                  if (s.staffName != null && app.multiStaff)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.badge_rounded),
                      title: Text(tr('taken_by')),
                      trailing: Text(s.staffName!),
                    ),
                ]),
              ),
              Card(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  child: Column(children: [
                    for (final it in s.items)
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        leading: Icon(it.service == null ? Icons.add_box_outlined : Icons.checkroom_rounded, color: cs.primary),
                        title: Text(it.name),
                        subtitle: Text([
                          if (it.service != null) serviceName(it.service),
                          '${app.number(it.qty)} × ${app.money(it.price)}',
                          if ((it.note ?? '').isNotEmpty) it.note!,
                          if (it.staffName != null && app.multiStaff) it.staffName!,
                        ].join('  ·  ')),
                        trailing: Text(app.money(it.total)),
                      ),
                    const Divider(),
                    KV(tr('pieces'), app.number(s.pieces)),
                    KV(tr('subtotal'), app.money(s.subtotal)),
                    if (s.discount > 0) KV(tr('discount'), '- ${app.money(s.discount)}'),
                    if (s.service > 0) KV(tr('service'), app.money(s.service)),
                    if (s.tax > 0) KV(tr('tax'), app.money(s.tax)),
                    KV(tr('total'), app.money(s.total), bold: true),
                    KV('${tr('paid')} (${tr(s.method == 'credit' ? 'pay_on_collect' : s.method)})', app.money(s.paid)),
                    if (s.due > 0.004) KV(tr('due_on_collect'), app.money(s.due), bold: true, color: cs.error),
                    if ((s.note ?? '').isNotEmpty) KV(tr('note'), s.note!),
                  ]),
                ),
              ),
              if (!s.voided && s.due > 0.004)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: OutlinedButton.icon(
                    onPressed: _collect,
                    icon: const Icon(Icons.payments_rounded),
                    label: Text('${tr('collect')}  ${app.money(s.due)}'),
                  ),
                ),
              for (final d in _docs) ...[const SizedBox(height: 12), _zatcaCard(d)],
              const SizedBox(height: 16),
              Wrap(spacing: 8, runSpacing: 8, alignment: WrapAlignment.center, children: [
                OutlinedButton.icon(
                    onPressed: () => _guard(() => printReceipt(s)),
                    icon: const Icon(Icons.receipt_long_rounded),
                    label: Text(tr('print_ticket'))),
                OutlinedButton.icon(
                    onPressed: () => _guard(() => printTags(s)),
                    icon: const Icon(Icons.sell_rounded),
                    label: Text(tr('print_tags'))),
                OutlinedButton.icon(
                    onPressed: () => _guard(() => printInvoiceA4(s)),
                    icon: const Icon(Icons.description_rounded),
                    label: Text(tr('print_a4'))),
                OutlinedButton.icon(
                    onPressed: () => showSendSheet(context, s),
                    icon: const Icon(Icons.send_rounded),
                    label: Text(tr('send'))),
              ]),
              if (widget.justSold) ...[
                const SizedBox(height: 12),
                if ((s.partyPhone ?? '').isNotEmpty)
                  OutlinedButton.icon(
                    onPressed: () => whatsapp(s.partyPhone!, orderMessage(s, key: 'received_msg')),
                    icon: const Icon(Icons.chat_rounded, color: Color(0xFF25D366)),
                    label: Text(tr('notify_received')),
                  ),
                const SizedBox(height: 8),
                FilledButton.icon(
                  onPressed: () => Navigator.pop(context),
                  style: FilledButton.styleFrom(padding: const EdgeInsets.all(16)),
                  icon: const Icon(Icons.done_all_rounded),
                  label: Text(tr('done')),
                ),
              ],
            ]),
    );
  }

  Future<void> _guard(Future<void> Function() f) async {
    try {
      await f();
    } catch (e) {
      if (mounted) toast(context, '${tr('print_failed')}: $e');
    }
  }
}
