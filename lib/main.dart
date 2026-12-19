import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

import 'app_state.dart';
import 'db.dart';
import 'device.dart';
import 'screens/home.dart';
import 'screens/onboarding.dart';
import 'server/shop_server.dart';
import 'strings.dart';
import 'update_check.dart';
import 'windows_data.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Windows and Linux keep the database through sqflite's FFI build.
  if (!kIsWeb && (Platform.isWindows || Platform.isLinux)) {
    sqfliteFfiInit();
    databaseFactory = databaseFactoryFfi;
    // Lets a desktop install use a chosen database file, e.g. on a shared drive.
    final path = Platform.environment['QUANTUM_LAUNDRY_DB'];
    if (path != null && path.isNotEmpty) {
      Db.overridePath = path;
    } else if (Platform.isWindows) {
      // %APPDATA%\QuantumLaundry, which installs and updates never touch.
      final dir = WindowsData.dir(Platform.environment);
      Db.overridePath = WindowsData.prepare(dir, WindowsData.oldDirs());
      Device.overrideDir = dir;
    }
  }
  await Device.load();
  try {
    await app.load();
  } catch (e) {
    // The shop server can't be reached: start on this device's own data,
    // and say so on the home screen.
    if (!Device.isClient) rethrow;
    serverError = '$e';
    await Device.set('mode', 'local');
    await Db.reopen();
    await app.load();
  }
  // A desktop that serves the shop starts its server with the app.
  if (Device.serving && Device.canServe && !Device.isClient) {
    try {
      await ShopServer.start();
    } catch (e) {
      debugPrint('shop server: $e');
    }
  }
  runApp(const LaundryApp());
  // Windows looks for a newer release on GitHub; phones update from their stores.
  startupUpdateCheck();
}

/// Set when the shop server could not be reached at start-up.
String? serverError;

const brand = Color(0xFF0077B6);
const accent = Color(0xFF00B4D8);

class LaundryApp extends StatelessWidget {
  const LaundryApp({super.key});

  ThemeData _theme(Brightness b) {
    final scheme = ColorScheme.fromSeed(seedColor: brand, brightness: b, secondary: accent, tertiary: const Color(0xFF2EC4B6));
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: 'Cairo',
      inputDecorationTheme: InputDecorationTheme(
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(14)),
        isDense: true,
        filled: true,
        fillColor: b == Brightness.light ? Colors.white : null,
      ),
      appBarTheme: const AppBarTheme(backgroundColor: Colors.transparent, foregroundColor: Colors.white),
      cardTheme: CardThemeData(
        elevation: 0,
        color: b == Brightness.light ? Colors.white : scheme.surfaceContainerHigh,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(22),
          side: BorderSide(color: scheme.primary.withValues(alpha: 0.10)),
        ),
      ),
      chipTheme: ChipThemeData(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20))),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16))),
      ),
      floatingActionButtonTheme: const FloatingActionButtonThemeData(
          backgroundColor: Color(0xFF00B4D8), foregroundColor: Colors.white, shape: StadiumBorder()),
      scaffoldBackgroundColor: b == Brightness.light ? const Color(0xFFF0F7FB) : null,
    );
    if (app.lang != 'ar') return base;
    // Arabic: Lalezar for titles and headings, Cairo for body text.
    TextStyle? display(TextStyle? s) => s?.copyWith(fontFamily: 'Lalezar', fontWeight: FontWeight.normal);
    final t = base.textTheme;
    return base.copyWith(
      textTheme: t.copyWith(
        displayLarge: display(t.displayLarge),
        displayMedium: display(t.displayMedium),
        displaySmall: display(t.displaySmall),
        headlineLarge: display(t.headlineLarge),
        headlineMedium: display(t.headlineMedium),
        headlineSmall: display(t.headlineSmall),
        titleLarge: display(t.titleLarge),
        titleMedium: display(t.titleMedium),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: app,
      builder: (context, _) => MaterialApp(
        title: tr('app'),
        navigatorKey: navKey,
        debugShowCheckedModeBanner: false,
        theme: _theme(Brightness.light),
        darkTheme: _theme(Brightness.dark),
        locale: app.locale,
        supportedLocales: [for (final l in S.langs) Locale(l)],
        localizationsDelegates: const [
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        home: app.onboarded ? const HomeScreen() : const OnboardingScreen(),
      ),
    );
  }
}
