import 'app_state.dart';
import 'db.dart';
import 'models.dart';

/// A Saudi VAT registration number: 15 digits that start and end with 3.
bool validSaudiVat(String? v) => RegExp(r'^3\d{13}3$').hasMatch((v ?? '').trim());

DateTime _at(DateTime day, String hhmm) {
  final parts = hhmm.split(':');
  final h = int.tryParse(parts.first) ?? 0;
  final m = parts.length > 1 ? int.tryParse(parts[1]) ?? 0 : 0;
  return DateTime(day.year, day.month, day.day, h, m);
}

/// Whether [start]..[start]+[minutes] falls on the staff member's working day and hours.
bool withinHours(Staff s, DateTime start, int minutes) {
  if (!s.days.contains(start.weekday)) return false;
  final from = _at(start, s.from);
  var to = _at(start, s.to);
  if (!to.isAfter(from)) to = to.add(const Duration(days: 1)); // hours past midnight
  final end = start.add(Duration(minutes: minutes));
  return !start.isBefore(from) && !end.isAfter(to);
}

/// When an order taken at [from] is promised: the turnaround in Settings
/// (express or normal), rounded up to the next full hour.
DateTime promisedAt(DateTime from, {bool express = false}) {
  final t = from.add(Duration(hours: express ? app.expressHours : app.readyHours));
  final hour = DateTime(t.year, t.month, t.day, t.hour);
  return hour == t ? t : hour.add(const Duration(hours: 1));
}

/// The express surcharge on [amount] at the percent in Settings.
double expressOf(double amount) => amount <= 0 ? 0 : r2(amount * app.expressPct / 100);

/// The staff member who takes an order when nobody chooses: the main one.
Future<Staff?> defaultStaff() async {
  final list = await Db.staff();
  if (list.isEmpty) return null;
  return list.where((d) => d.id == app.mainStaffId).firstOrNull ?? list.first;
}

/// A drop-down label: "Wash & iron" etc. in the app's language.
String serviceName(String? s) => s == null ? '' : tr('svc_$s');

/// Short service code printed on garment tags: W/I, DC, I, W.
String serviceCode(String? s) => switch (s) {
      'wash_iron' => 'W+I',
      'dry_clean' => 'DC',
      'iron' => 'I',
      'wash' => 'W',
      _ => '',
    };

/// The "your order is ready" text for [s], from the shop's own wording in
/// Settings or the built-in one.
/// Fields: {name} {ticket} {store} {total} {due} {pieces} {rack}.
String orderMessage(Sale s, {String key = 'ready_msg'}) {
  final template = app.get(key).isEmpty ? tr(key) : app.get(key);
  return template
      .replaceAll('{name}', s.partyName ?? '')
      .replaceAll('{ticket}', s.ticket)
      .replaceAll('{store}', app.storeName.isEmpty ? tr('app') : app.storeName)
      .replaceAll('{total}', app.money(s.total))
      .replaceAll('{due}', app.money(s.due > 0.004 ? s.due : 0))
      .replaceAll('{pieces}', app.number(s.pieces))
      .replaceAll('{rack}', s.rack ?? '')
      .replaceAll('{date}', s.dueAt == null ? '' : app.dateTime(s.dueAt!))
      .replaceAll(RegExp(r' {2,}'), ' ')
      .trim();
}

/// Expense categories most laundries use.
const commonExpenses = ['Rent', 'Electricity', 'Water', 'Salaries', 'Machine maintenance', 'Gas / boiler fuel', 'Fuel'];
