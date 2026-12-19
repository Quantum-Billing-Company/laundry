import 'dart:convert';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../app_state.dart';
import '../billing_link.dart';
import '../db.dart';
import '../device.dart';
import '../escpos.dart';
import '../models.dart';
import '../save_file.dart';
import '../strings.dart';
import '../update_check.dart';
import '../updater.dart';
import '../widgets.dart';
import 'home.dart';
import 'server.dart';
import 'smtp.dart';
import 'staff.dart';
import 'zatca.dart';

const countries = <String, String>{
  // Flags shown next to country names.
  'SA': '🇸🇦', 'EG': '🇪🇬', 'AE': '🇦🇪', 'KW': '🇰🇼', 'QA': '🇶🇦', 'BH': '🇧🇭', 'OM': '🇴🇲',
  'JO': '🇯🇴', 'YE': '🇾🇪', 'IQ': '🇮🇶', 'MA': '🇲🇦', 'DZ': '🇩🇿', 'TN': '🇹🇳', 'US': '🇺🇸',
  'GB': '🇬🇧', 'ES': '🇪🇸', 'FR': '🇫🇷', 'IT': '🇮🇹', 'CN': '🇨🇳', '': '🌐',
};


class SettingsScreen extends StatefulWidget {
  const SettingsScreen({super.key});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  Future<void> _text(String key, String label, String value, {bool number = false, int lines = 1}) async {
    final c = TextEditingController(text: value);
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(label),
        content: number
            ? NumField(controller: c, label: label, autofocus: true)
            : TextField(controller: c, autofocus: true, maxLines: lines),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('save'))),
        ],
      ),
    );
    if (v == null) return;
    if (number && v.isNotEmpty && parseNum(v) == null) return;
    await app.set(key, number && v.isNotEmpty ? '${parseNum(v)}' : v);
    setState(() {});
  }

  Future<void> _choose(String key, String label, Map<String, String> options, String current) async {
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: Text(label),
        children: [
          for (final e in options.entries)
            ListTile(
              leading: Icon(e.key == current ? Icons.radio_button_checked : Icons.radio_button_off),
              title: Text(e.value),
              onTap: () => Navigator.pop(ctx, e.key),
            ),
        ],
      ),
    );
    if (v != null) {
      await app.set(key, v);
      setState(() {});
    }
  }

  Future<void> _backup() async {
    final d = await Db.db;
    await d.rawQuery('PRAGMA wal_checkpoint(FULL)');
    final stamp = DateTime.now().toIso8601String().substring(0, 16).replaceAll(RegExp(r'[:T]'), '-');
    final out = File(p.join((await getTemporaryDirectory()).path, 'quantum-laundry-$stamp.db'));
    await File(await Db.path()).copy(out.path);
    if (Platform.isAndroid || Platform.isIOS) {
      await SharePlus.instance.share(ShareParams(files: [XFile(out.path)], subject: out.uri.pathSegments.last));
      return;
    }
    // Desktop: let the user choose where to keep the backup.
    final target = await saveBytesAs(p.basename(out.path), await out.readAsBytes());
    if (target != null && mounted) toast(context, tr('backup_saved'));
  }

  Future<void> _restore() async {
    final r = await FilePicker.pickFiles();
    final path = r.firstOrNull?.path;
    if (path == null || !mounted) return;
    if (!await confirm(context, tr('restore_confirm'))) return;
    final ok = await Db.restore(path);
    if (!mounted) return;
    if (!ok) {
      toast(context, tr('bad_backup'));
      return;
    }
    await app.load();
    if (!mounted) return;
    toast(context, tr('restored'));
    Navigator.pushAndRemoveUntil(context, MaterialPageRoute(builder: (_) => const HomeScreen()), (_) => false);
  }

  /// The receipt logo is kept in the settings table, so backups include it.
  Future<void> _pickLogo() async {
    final r = await FilePicker.pickFiles(type: FileType.image);
    final path = r.firstOrNull?.path;
    if (path == null) return;
    final bytes = await File(path).readAsBytes();
    if (!mounted) return;
    if (bytes.length > 512 * 1024) {
      toast(context, tr('logo_too_big'));
      return;
    }
    await app.set('logo', base64.encode(bytes));
    setState(() {});
  }

  Future<void> _categories() async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => const _CategoriesScreen()));
  }

  Widget _head(String t) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 20, 16, 4),
        child: Text(t, style: TextStyle(color: Theme.of(context).colorScheme.primary, fontWeight: FontWeight.bold)),
      );

  @override
  Widget build(BuildContext context) {
    final taxModes = {
      'none': tr('tax_none'),
      'inclusive': tr('tax_inclusive'),
      'exclusive': tr('tax_exclusive'),
    };
    return Scaffold(
      appBar: BlueBar(title: Text(tr('settings'))),
      body: ListView(children: [
        _head(tr('store')),
        ListTile(
          leading: const Icon(Icons.business_rounded),
          title: Text(tr('store_name')),
          subtitle: Text(app.storeName.isEmpty ? '-' : app.storeName),
          onTap: () => _text('store_name', tr('store_name'), app.storeName),
        ),
        ListTile(
          leading: const Icon(Icons.translate_rounded),
          title: Text(tr('store_name_alt')),
          subtitle: Text(app.storeNameAlt.isEmpty ? tr('store_name_alt_hint') : app.storeNameAlt),
          onTap: () => _text('store_name_alt', tr('store_name_alt'), app.storeNameAlt),
        ),
        ListTile(
          leading: const Icon(Icons.phone_rounded),
          title: Text(tr('store_phone')),
          subtitle: Text(app.storePhone.isEmpty ? '-' : app.storePhone),
          onTap: () => _text('store_phone', tr('store_phone'), app.storePhone),
        ),
        ListTile(
          leading: const Icon(Icons.place_rounded),
          title: Text(tr('store_address')),
          subtitle: Text(app.storeAddress.isEmpty ? '-' : app.storeAddress),
          onTap: () => _text('store_address', tr('store_address'), app.storeAddress, lines: 2),
        ),
        ListTile(
          leading: const Icon(Icons.flag_rounded),
          title: Text(tr('country')),
          subtitle: Text('${countries[app.country] ?? '🌐'}  ${tr('country_${app.country}')}'),
          onTap: () => _choose('country', tr('country'),
              {for (final c in countries.keys) c: '${countries[c]}  ${tr('country_$c')}'}, app.country),
        ),
        _head(tr('server')),
        ListTile(
          leading: Icon(Device.isClient ? Icons.cloud_done_rounded : Icons.router_rounded,
              color: Device.isClient || Device.serving ? Colors.green.shade700 : null),
          title: Text(tr('server')),
          subtitle: Text(Device.isClient
              ? tr('connected_to').replaceAll('{url}', Device.serverUrl)
              : (Device.serving ? tr('server_running') : tr('server_hint'))),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const ServerScreen()));
            if (mounted) setState(() {});
          },
        ),
        _head(tr('orders_section')),
        ListTile(
          leading: const Icon(Icons.schedule_rounded),
          title: Text(tr('ready_hours')),
          subtitle: Text('${app.readyHours} ${tr('hours_long')}'),
          onTap: () => _text('ready_hours', tr('ready_hours'), '${app.readyHours}', number: true),
        ),
        ListTile(
          leading: const Icon(Icons.bolt_rounded),
          title: Text(tr('express_hours')),
          subtitle: Text('${app.expressHours} ${tr('hours_long')}'),
          onTap: () => _text('express_hours', tr('express_hours'), '${app.expressHours}', number: true),
        ),
        ListTile(
          leading: const Icon(Icons.trending_up_rounded),
          title: Text(tr('express_pct')),
          subtitle: Text('${app.number(app.expressPct)}%'),
          onTap: () => _text('express_pct', tr('express_pct'), app.number(app.expressPct), number: true),
        ),
        ListTile(
          leading: const Icon(Icons.delivery_dining_rounded),
          title: Text(tr('default_delivery_fee')),
          subtitle: Text(app.money(app.deliveryFee)),
          onTap: () => _text('delivery_fee', tr('default_delivery_fee'), app.number(app.deliveryFee), number: true),
        ),
        for (final k in ['received_msg', 'ready_msg'])
          ListTile(
            leading: Icon(k == 'ready_msg' ? Icons.checkroom_rounded : Icons.inventory_rounded),
            title: Text(tr(k == 'ready_msg' ? 'ready_message' : 'received_message')),
            subtitle: Text([app.get(k).isEmpty ? tr(k) : app.get(k), tr('order_msg_fields')].join('\n')),
            isThreeLine: true,
            onTap: () => _text(k, tr(k == 'ready_msg' ? 'ready_message' : 'received_message'),
                app.get(k).isEmpty ? tr(k) : app.get(k), lines: 4),
          ),
        _head(tr('staff_section')),
        SwitchListTile(
          secondary: const Icon(Icons.groups_2_rounded),
          title: Text(tr('multi_staff')),
          subtitle: Text(tr(app.multiStaff ? 'multi_staff_on' : 'multi_staff_off')),
          value: app.multiStaff,
          onChanged: (v) async {
            await app.set('multi_staff', v ? '1' : '0');
            setState(() {});
          },
        ),
        FutureBuilder(
          future: Db.staff(),
          builder: (context, snap) {
            final list = snap.data ?? const [];
            final main = list.where((d) => d.id == app.mainStaffId).firstOrNull ?? list.firstOrNull;
            return ListTile(
              leading: const Icon(Icons.badge_rounded),
              title: Text(tr('main_staff')),
              subtitle: Text(main == null ? tr('no_staff_yet') : main.name),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () async {
                if (list.isEmpty) {
                  await editStaff(context, Staff(name: ''));
                } else if (list.length == 1) {
                  await editStaff(context, list.first);
                } else {
                  await _choose('main_staff_id', tr('main_staff'), {for (final d in list) '${d.id}': d.name},
                      '${main?.id}');
                }
                setState(() {});
              },
            );
          },
        ),
        ListTile(
          leading: const Icon(Icons.timelapse_rounded),
          title: Text(tr('default_duration')),
          subtitle: Text('${app.defaultDuration} ${tr('minutes')}'),
          onTap: () => _text('booking_minutes', tr('default_duration'), '${app.defaultDuration}', number: true),
        ),
        for (final k in ['booking_msg', 'remind_msg'])
          ListTile(
            leading: Icon(k == 'booking_msg' ? Icons.mark_email_read_rounded : Icons.notifications_active_rounded),
            title: Text(tr(k == 'booking_msg' ? 'confirmation_msg' : 'reminder_msg')),
            subtitle: Text([app.get(k).isEmpty ? tr(k) : app.get(k), tr('msg_fields')].join('\n')),
            isThreeLine: true,
            onTap: () => _text(k, tr(k == 'booking_msg' ? 'confirmation_msg' : 'reminder_msg'),
                app.get(k).isEmpty ? tr(k) : app.get(k), lines: 4),
          ),
        _head(tr('language')),
        ListTile(
          leading: const Icon(Icons.language_rounded),
          title: Text(tr('language')),
          subtitle: Text(S.names[app.lang] ?? app.lang),
          onTap: () => _choose('lang', tr('language'), S.names, app.lang),
        ),
        ListTile(
          leading: const Icon(Icons.payments_rounded),
          title: Text(tr('currency')),
          subtitle: Text(app.currency),
          onTap: () => _text('currency', tr('currency'), app.currency),
        ),
        ListTile(
          leading: const Icon(Icons.pin_rounded),
          title: Text(tr('decimals')),
          subtitle: Text('${app.decimals}'),
          onTap: () => _choose('decimals', tr('decimals'), {'0': '0', '1': '1', '2': '2', '3': '3'}, '${app.decimals}'),
        ),
        _head(tr('tax_mode')),
        ListTile(
          leading: const Icon(Icons.percent_rounded),
          title: Text(tr('tax_mode')),
          subtitle: Text(taxModes[app.taxMode.name]!),
          onTap: () => _choose('tax_mode', tr('tax_mode'), taxModes, app.taxMode.name),
        ),
        if (app.taxMode != TaxMode.none)
          ListTile(
            leading: const SizedBox(),
            title: Text(tr('tax_rate')),
            subtitle: Text('${app.number(app.taxRate)}%'),
            onTap: () => _text('tax_rate', tr('tax_rate'), app.number(app.taxRate), number: true),
          ),
        ListTile(
          leading: const Icon(Icons.badge_rounded),
          title: Text(tr(app.country == 'SA' ? 'vat_number' : 'tax_number')),
          subtitle: Text(app.taxNumber.isEmpty ? '-' : app.taxNumber),
          onTap: () => _text('tax_number', tr('tax_number'), app.taxNumber),
        ),
        if (app.country == 'SA') ...[
          ListTile(
            leading: Icon(Icons.qr_code_2_rounded, color: app.zatcaEnabled ? Colors.green.shade700 : null),
            title: Text(tr('zatca')),
            subtitle: Text(tr(app.zatcaPhase2 ? 'zatca_on2' : app.zatcaEnabled ? 'zatca_on' : 'zatca_off')),
          ),
          ListTile(
            leading: Icon(Icons.cloud_sync_rounded, color: app.zatcaPhase2 ? Colors.green.shade700 : null),
            title: Text(tr('zatca_phase2')),
            subtitle: Text(app.zatcaPhase2
                ? '${tr('zatca_connected')} • ${tr('zatca_env_${app.zatcaEnv}')}'
                : tr('zatca_not_connected')),
            trailing: const Icon(Icons.chevron_right_rounded),
            onTap: () async {
              await Navigator.push(context, MaterialPageRoute(builder: (_) => const ZatcaScreen()));
              setState(() {});
            },
          ),
        ],
        ListTile(
          leading: const Icon(Icons.discount_rounded),
          title: Text(tr('max_discount')),
          subtitle: Text('${app.number(app.maxDiscountPct)}%'),
          onTap: () => _text('max_discount', tr('max_discount'), app.number(app.maxDiscountPct), number: true),
        ),
        ListTile(
          leading: const Icon(Icons.room_service_rounded),
          title: Text(tr('service_default')),
          subtitle: Text('${app.number(app.servicePct)}%'),
          onTap: () => _text('service_pct', tr('service_default'), app.number(app.servicePct), number: true),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.volume_up_rounded),
          title: Text(tr('sounds')),
          subtitle: Text(tr('sounds_hint')),
          value: app.soundOn,
          onChanged: (v) async {
            await app.set('sound', v ? '1' : '0');
            setState(() {});
          },
        ),
        _head(tr('printing')),
        ListTile(
          leading: app.logo.isEmpty
              ? const Icon(Icons.image_rounded)
              : Image.memory(base64.decode(app.logo), width: 40, height: 40, fit: BoxFit.contain),
          title: Text(tr('logo')),
          subtitle: Text(tr(app.logo.isEmpty ? 'logo_hint' : 'logo_change')),
          onTap: _pickLogo,
          trailing: app.logo.isEmpty
              ? null
              : IconButton(
                  tooltip: tr('logo_remove'),
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () async {
                    await app.set('logo', '');
                    setState(() {});
                  },
                ),
        ),
        ListTile(
          leading: const Icon(Icons.translate_rounded),
          title: Text(tr('print_lang')),
          subtitle: Text('${tr('print_lang_hint')}: ${S.names[app.printLang]}'),
          onTap: () => _choose('print_lang', tr('print_lang'), {'': tr('same_as_app'), ...S.names},
              app.get('print_lang')),
        ),
        ListTile(
          leading: const Icon(Icons.receipt_rounded),
          title: Text(tr('paper')),
          subtitle: Text({'80': '80 mm', '58': '58 mm', 'a4': 'A4'}[app.paperSize]!),
          onTap: () => _choose('paper', tr('paper'), {'80': '80 mm', '58': '58 mm', 'a4': 'A4'}, app.paperSize),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.print_rounded),
          title: Text(tr('auto_print')),
          value: app.autoPrint,
          onChanged: (v) async {
            await app.set('auto_print', v ? '1' : '0');
            setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.copy_all_rounded),
          title: Text(tr('copies')),
          subtitle: Text('${app.printCopies}'),
          onTap: () => _choose('print_copies', tr('copies'), {'1': '1', '2': '2', '3': '3'}, '${app.printCopies}'),
        ),
        SwitchListTile(
          secondary: const Icon(Icons.sell_rounded),
          title: Text(tr('auto_tags')),
          value: app.printTags,
          onChanged: (v) async {
            await app.set('print_tags', v ? '1' : '0');
            setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.label_rounded),
          title: Text(tr('tag_paper')),
          subtitle: Text(tr(app.tagPaper == 'label' ? 'tag_label' : 'tag_roll')),
          onTap: () => _choose('tag_paper', tr('tag_paper'), {'roll': tr('tag_roll'), 'label': tr('tag_label')}, app.tagPaper),
        ),
        ListTile(
          leading: const Icon(Icons.lan_rounded),
          title: Text(tr('network_printer')),
          subtitle: Text(app.printerHost.isEmpty
              ? '${tr('system_printer')}  ·  ${tr('network_printer_hint')}'
              : '${app.printerHost}:${app.printerPort}'),
          isThreeLine: app.printerHost.isEmpty,
          onTap: () => _text('printer_host', tr('printer_ip'), app.printerHost),
          trailing: app.printerHost.isEmpty
              ? null
              : TextButton(
                  onPressed: () async {
                    try {
                      await EscPos.test(app.printerHost, app.printerPort);
                      if (context.mounted) toast(context, tr('printed'));
                    } catch (e) {
                      if (context.mounted) toast(context, '${tr('print_failed')}: $e');
                    }
                  },
                  child: Text(tr('test_print')),
                ),
        ),
        if (app.printerHost.isNotEmpty)
          SwitchListTile(
            secondary: const Icon(Icons.point_of_sale_rounded),
            title: Text(tr('open_cash_drawer')),
            value: app.get('cash_drawer') == '1',
            onChanged: (v) async {
              await app.set('cash_drawer', v ? '1' : '0');
              setState(() {});
            },
          ),
        ListTile(
          leading: const Icon(Icons.short_text_rounded),
          title: Text(tr('receipt_footer')),
          subtitle: Text(app.receiptFooter.isEmpty ? '-' : app.receiptFooter),
          onTap: () => _text('receipt_footer', tr('receipt_footer'), app.receiptFooter, lines: 3),
        ),
        ListTile(
          leading: const Icon(Icons.alternate_email_rounded),
          title: Text(tr('email_smtp')),
          subtitle: Text(app.get('smtp_user').isEmpty ? tr('smtp_not_set') : app.get('smtp_user')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: () async {
            await Navigator.push(context, MaterialPageRoute(builder: (_) => const SmtpScreen()));
            setState(() {});
          },
        ),
        _head(tr('inventory')),
        SwitchListTile(
          secondary: const Icon(Icons.inventory_rounded),
          title: Text(tr('neg_stock')),
          value: app.allowNegativeStock,
          onChanged: (v) async {
            await app.set('neg_stock', v ? '1' : '0');
            setState(() {});
          },
        ),
        ListTile(
          leading: const Icon(Icons.category_rounded),
          title: Text(tr('categories')),
          trailing: const Icon(Icons.chevron_right_rounded),
          onTap: _categories,
        ),
        _head(tr('data')),
        if (Device.isClient)
          ListTile(leading: const Icon(Icons.backup_rounded), title: Text(tr('backup')), subtitle: Text(tr('server_backup_hint')))
        else ...[
          ListTile(leading: const Icon(Icons.backup_rounded), title: Text(tr('backup')), onTap: _backup),
          ListTile(leading: const Icon(Icons.settings_backup_restore_rounded), title: Text(tr('restore')), onTap: _restore),
        ],
        _head(tr('about')),
        ListTile(
          leading: const Icon(Icons.info_outline_rounded),
          title: FutureBuilder<PackageInfo>(
            future: PackageInfo.fromPlatform(),
            builder: (_, v) => Text('${tr('app')} ${v.data?.version ?? ''}'),
          ),
          subtitle: Text(tr('license')),
        ),
        ListTile(
          leading: const Icon(Icons.business_rounded),
          title: Text(tr('made_by')),
          subtitle: const Text('quantum-billing.com'),
          onTap: openBilling,
        ),
        const ListTile(
          leading: Icon(Icons.code_rounded),
          title: Text('github.com/Quantum-Billing-Company/laundry'),
        ),
        ListTile(
          leading: const Icon(Icons.open_in_new_rounded),
          title: Text(tr('more_need')),
          subtitle: Text(tr('more_from_us')),
          onTap: openBilling,
        ),
        if (Updater.supported)
          ListTile(
            leading: const Icon(Icons.system_update_rounded),
            title: Text(tr('check_updates')),
            onTap: () => checkForUpdates(context),
          ),
        const SizedBox(height: 24),
      ]),
    );
  }
}

class _CategoriesScreen extends StatefulWidget {
  const _CategoriesScreen();

  @override
  State<_CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<_CategoriesScreen> {
  List<String> _items = [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final c = await Db.categories();
    if (mounted) setState(() => _items = c);
  }

  Future<void> _add() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('add_category')),
        content: TextField(controller: c, autofocus: true),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(tr('cancel'))),
          FilledButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: Text(tr('save'))),
        ],
      ),
    );
    if (v != null && v.isNotEmpty) {
      await Db.addCategory(v);
      _load();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: BlueBar(title: Text(tr('categories'))),
      floatingActionButton: FloatingActionButton(onPressed: _add, child: const Icon(Icons.add_rounded)),
      body: _items.isEmpty
          ? const Empty(icon: Icons.category_rounded)
          : ListView(children: [
              for (final c in _items)
                ListTile(
                  title: Text(c),
                  trailing: IconButton(
                    icon: const Icon(Icons.delete_outline_rounded),
                    onPressed: () async {
                      await Db.deleteCategory(c);
                      _load();
                    },
                  ),
                ),
            ]),
    );
  }
}
