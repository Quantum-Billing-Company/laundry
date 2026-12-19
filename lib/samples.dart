import 'app_state.dart';
import 'db.dart';
import 'models.dart';

/// A laundry's usual price list, in the app's language: garments with a
/// price per service (wash & iron, dry clean, iron only, wash only),
/// household items, washing by the kilo, extras and supplies. Prices are a
/// starting point for a shop in Saudi riyals.
Future<void> addSamplePriceList() async {
  final ar = app.rtl;
  String s(String en, String a) => ar ? a : en;
  final men = s('Men', 'رجالي');
  final women = s('Women', 'نسائي');
  final home = s('Household', 'مفروشات');
  final kids = s('Kids', 'أطفال');
  final kg = s('By weight', 'بالوزن');
  final extras = s('Extras', 'إضافات');
  final supplies = s('Supplies', 'مستلزمات');
  // (name, category, wash & iron, dry clean, iron only, wash only)
  final garments = [
    (s('Thobe', 'ثوب'), men, 6.0, 12.0, 3.0, 4.0),
    (s('Shirt', 'قميص'), men, 5.0, 10.0, 3.0, 3.0),
    (s('Trousers', 'بنطلون'), men, 5.0, 10.0, 3.0, 3.0),
    (s('Shemagh / ghutra', 'شماغ / غترة'), men, 5.0, 8.0, 3.0, 3.0),
    (s('Suit (2 pieces)', 'بدلة (قطعتان)'), men, 0.0, 30.0, 12.0, 0.0),
    (s('Jacket', 'جاكيت'), men, 0.0, 18.0, 8.0, 0.0),
    (s('Bisht', 'بشت'), men, 0.0, 45.0, 20.0, 0.0),
    (s('Abaya', 'عباية'), women, 10.0, 15.0, 5.0, 6.0),
    (s('Dress', 'فستان'), women, 12.0, 25.0, 6.0, 8.0),
    (s('Evening dress', 'فستان سهرة'), women, 0.0, 60.0, 20.0, 0.0),
    (s('Blouse', 'بلوزة'), women, 5.0, 10.0, 3.0, 3.0),
    (s('Skirt', 'تنورة'), women, 6.0, 12.0, 3.0, 4.0),
    (s('Blanket (single)', 'بطانية مفرد'), home, 25.0, 35.0, 0.0, 20.0),
    (s('Blanket (double)', 'بطانية مزدوج'), home, 35.0, 45.0, 0.0, 30.0),
    (s('Duvet', 'لحاف'), home, 40.0, 50.0, 0.0, 35.0),
    (s('Bed sheet', 'شرشف'), home, 8.0, 0.0, 4.0, 5.0),
    (s('Pillow case', 'كيس مخدة'), home, 3.0, 0.0, 2.0, 2.0),
    (s('Towel', 'منشفة'), home, 4.0, 0.0, 0.0, 3.0),
    (s('Curtain (per metre)', 'ستارة (للمتر)'), home, 12.0, 18.0, 6.0, 10.0),
    (s('Kids clothes', 'ملابس أطفال'), kids, 3.0, 6.0, 2.0, 2.0),
    (s('School uniform', 'زي مدرسي'), kids, 5.0, 0.0, 3.0, 3.0),
  ];
  for (final g in garments) {
    await Db.saveProduct(Product(
        name: g.$1, category: g.$2, price: g.$3, priceDry: g.$4, priceIron: g.$5, priceWash: g.$6));
  }
  await Db.saveProduct(Product(
      name: s('Wash & fold (per kg)', 'غسيل وطي (للكيلو)'), category: kg, unit: s('kg', 'كجم'), price: 8, priceWash: 6));
  for (final e in [
    (s('Stain removal', 'إزالة بقع'), 10.0),
    (s('Starch', 'نشا'), 2.0),
    (s('Hem / small repair', 'تقصير / خياطة بسيطة'), 15.0),
    (s('Cover bag', 'كيس تغليف'), 1.0),
  ]) {
    await Db.saveProduct(Product(name: e.$1, category: extras, price: e.$2));
  }
  for (final e in [
    (s('Detergent 20 L', 'منظف 20 لتر'), 95.0, 70.0, s('can', 'جالون')),
    (s('Hangers (100)', 'شماعات (100)'), 45.0, 30.0, s('box', 'كرتون')),
    (s('Garment bags (roll)', 'أكياس تغليف (لفة)'), 60.0, 40.0, s('roll', 'لفة')),
  ]) {
    await Db.saveProduct(Product(
        name: e.$1, category: supplies, price: e.$2, cost: e.$3, unit: e.$4, trackStock: true, stock: 10, lowStock: 2));
  }
  await Db.saveParty(Party(kind: 'S', name: s('Cleaning supplies co. (sample)', 'شركة مواد التنظيف (مثال)')));
}
