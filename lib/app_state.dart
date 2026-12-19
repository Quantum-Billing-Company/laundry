import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import 'db.dart';
import 'device.dart';
import 'strings.dart';

enum TaxMode { none, inclusive, exclusive }

/// App-wide settings, kept in the database and exposed as a [ChangeNotifier].
class AppState extends ChangeNotifier {
  AppState._();
  static final AppState i = AppState._();

  Map<String, String> _s = {};

  String get lang => _s['lang'] ?? 'ar';
  Locale get locale => Locale(lang);
  bool get rtl => S.rtl.contains(lang);
  String get currency => _s['currency'] ?? (lang == 'ar' ? 'ر.س' : 'SAR');
  int get decimals => int.tryParse(_s['decimals'] ?? '') ?? 2;
  double get taxRate => double.tryParse(_s['tax_rate'] ?? '') ?? 0;
  TaxMode get taxMode => TaxMode.values.firstWhere((m) => m.name == _s['tax_mode'], orElse: () => TaxMode.none);
  String get storeName => _s['store_name'] ?? '';
  String get storePhone => _s['store_phone'] ?? '';
  String get storeAddress => _s['store_address'] ?? '';
  String get taxNumber => _s['tax_number'] ?? '';
  String get receiptFooter => _s['receipt_footer'] ?? '';
  String get paperSize => _s['paper'] ?? '80';
  bool get autoPrint => _s['auto_print'] == '1';
  bool get allowNegativeStock => (_s['neg_stock'] ?? '1') == '1';
  bool get onboarded => _s['onboarded'] == '1';

  /// ISO country code of the store; enables local tax features (SA, EG).
  String get country => _s['country'] ?? '';

  /// Saudi stores with a VAT number print the ZATCA Phase 1 QR code.
  bool get zatcaEnabled => country == 'SA' && taxNumber.isNotEmpty;

  /// Beeps when an item is added or a barcode is found.
  bool get soundOn => (_s['sound'] ?? '1') == '1';

  /// Service charge in percent of the invoice after discount (0 = none).
  double get servicePct => double.tryParse(_s['service_pct'] ?? '') ?? 0;

  /// The store logo printed on receipts, as base64 image bytes ('' = none).
  String get logo => _s['logo'] ?? '';

  /// Saudi e-invoicing Phase 2: set once the device is onboarded with ZATCA.
  bool get zatcaPhase2 => country == 'SA' && (_s['zatca_env'] ?? '').isNotEmpty;
  String get zatcaEnv => _s['zatca_env'] ?? '';
  bool get zatcaAutoSend => _s['zatca_auto'] == '1';

  /// Pickups, deliveries and staff are always on for a laundry.
  bool get bookingsOn => true;

  /// Several staff members (choose who takes each order and who drives),
  /// or one person running the shop (nothing asks for a staff member).
  bool get multiStaff => _s['multi_staff'] == '1';

  /// The main staff member: takes orders when nobody chooses.
  int? get mainStaffId => int.tryParse(_s['main_staff_id'] ?? '');

  /// The shop's name in the other language, printed under the name.
  String get storeNameAlt => _s['store_name_alt'] ?? '';

  /// Language of printouts ('' = the app's).
  String get printLang {
    final v = _s['print_lang'] ?? '';
    return S.langs.contains(v) ? v : lang;
  }

  /// Length of a pickup or delivery trip, in minutes.
  int get defaultDuration => (double.tryParse(_s['booking_minutes'] ?? '') ?? 30).round().clamp(5, 720).toInt();

  /// Hours until a normal order is ready, and an express one.
  int get readyHours => (double.tryParse(_s['ready_hours'] ?? '') ?? 48).round().clamp(1, 720).toInt();
  int get expressHours => (double.tryParse(_s['express_hours'] ?? '') ?? 6).round().clamp(1, 720).toInt();

  /// Express surcharge in percent of the garments' prices.
  double get expressPct => double.tryParse(_s['express_pct'] ?? '') ?? 50;

  /// Delivery charge added to an order delivered to the customer's address.
  double get deliveryFee => double.tryParse(_s['delivery_fee'] ?? '') ?? 0;

  /// Garment tags printed with each new order.
  bool get printTags => _s['print_tags'] == '1';

  /// Tag size: 'roll' (a strip on the receipt printer) or 'label' (50x30 mm labels).
  String get tagPaper => _s['tag_paper'] ?? 'roll';

  /// A network receipt printer (ESC/POS on port 9100) that prints directly,
  /// without the system print dialog; '' = use the system printer.
  String get printerHost => _s['printer_host'] ?? '';
  int get printerPort => int.tryParse(_s['printer_port'] ?? '') ?? 9100;

  /// Receipt copies printed for each new order (the customer's and the shop's).
  int get printCopies => (int.tryParse(_s['print_copies'] ?? '') ?? 1).clamp(1, 3);

  /// Largest discount a cashier may give, in percent of the cart (100 = no limit).
  double get maxDiscountPct => double.tryParse(_s['max_discount'] ?? '') ?? 100;

  Future<void> load() async {
    _s = await Db.settings();
    // This device's own printer, paper and language override the shop's.
    for (final k in Device.keys) {
      if (Device.has(k)) _s[k] = Device.get(k);
    }
    if (!_s.containsKey('lang')) {
      // First run: follow the phone's language when we have it.
      final device = WidgetsBinding.instance.platformDispatcher.locale.languageCode;
      if (S.langs.contains(device)) _s['lang'] = device;
    }
    Intl.defaultLocale = lang;
    notifyListeners();
  }

  Future<void> set(String key, String value) async {
    // On a device connected to the shop's server, its printer, paper and
    // language stay its own; everything else is the shop's.
    if (Device.keys.contains(key) && Db.remote) {
      await Device.set(key, value);
    } else {
      await Db.setSetting(key, value);
      if (Device.keys.contains(key) && Device.has(key)) await Device.remove(key);
    }
    _s[key] = value;
    if (key == 'lang') Intl.defaultLocale = value;
    notifyListeners();
  }

  /// Raw setting value, or [fallback] when unset.
  String get(String key, [String fallback = '']) => _s[key] ?? fallback;

  String t(String key) => S.t(lang, key);

  /// [key] in [language], for printouts in another language than the app's.
  String tIn(String language, String key) => S.t(language, key);

  String money(num v) {
    final f = NumberFormat.decimalPatternDigits(locale: 'en', decimalDigits: decimals);
    final n = f.format(v);
    return rtl ? '$n $currency' : '$currency $n';
  }

  String number(num v) {
    if (v == v.roundToDouble()) return v.toInt().toString();
    return NumberFormat('0.###', 'en').format(v);
  }

  String date(DateTime d) => DateFormat('yyyy/MM/dd', 'en').format(d);
  String dateTime(DateTime d) => DateFormat('yyyy/MM/dd  HH:mm', 'en').format(d);

  /// Splits a cart [gross] (after discount) into (tax, total) for the tax mode.
  (double, double) applyTax(double gross) {
    switch (taxMode) {
      case TaxMode.none:
        return (0, r2(gross));
      case TaxMode.inclusive:
        final tax = r2(gross * taxRate / (100 + taxRate));
        return (tax, r2(gross));
      case TaxMode.exclusive:
        final tax = r2(gross * taxRate / 100);
        return (tax, r2(gross + tax));
    }
  }
}

final app = AppState.i;
String tr(String key) => app.t(key);
