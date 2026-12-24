import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';

import 'app_state.dart';
import 'background.dart';
import 'data.dart';
import 'product_photos.dart';
import 'home_widget.dart';
import 'screens/deals_screen.dart';
import 'settings.dart';
import 'updater.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final settings = Settings();
  final api = Api();
  final names = api.savedTidy();
  await loadAll(settings);
  // the names are read at the same time; a slow phone shows the price file's names for a moment instead of waiting
  await names.timeout(const Duration(milliseconds: 300), onTimeout: () {});
  unawaited(api.refreshTidy());
  unawaited(ProductPhotos.load());
  if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
    try {
      await initNotifications(foreground: true);
      await initBackground();
      await openDealsFromWidget();
    } catch (_) {
      // notifications/background are best-effort; the app works without them
    }
  }
  runApp(RamiSalesApp(settings: settings, api: api, updater: Updater()));
}

class RamiSalesApp extends StatelessWidget {
  final Settings settings;
  final Api api;
  final Updater updater;
  const RamiSalesApp({super.key, required this.settings, required this.api, required this.updater});

  @override
  Widget build(BuildContext context) {
    ThemeData theme(Brightness b) {
      // Brand red stays the accent; surfaces are warm neutrals instead of the pink wash a seeded scheme gives.
      final dark = b == Brightness.dark;
      final cs = ColorScheme.fromSeed(
        seedColor: const Color(0xFFD21F2C),
        brightness: b,
        dynamicSchemeVariant: DynamicSchemeVariant.fidelity,
      ).copyWith(
        surface: dark ? const Color(0xFF141312) : const Color(0xFFFAF9F7),
        surfaceContainerLowest: dark ? const Color(0xFF0F0E0D) : const Color(0xFFFFFFFF),
        surfaceContainerLow: dark ? const Color(0xFF1A1918) : const Color(0xFFF6F5F3),
        surfaceContainer: dark ? const Color(0xFF1E1D1B) : const Color(0xFFF2F1EE),
        surfaceContainerHigh: dark ? const Color(0xFF282725) : const Color(0xFFEAE8E5),
        surfaceContainerHighest: dark ? const Color(0xFF33312F) : const Color(0xFFE2E0DC),
        onSurface: dark ? const Color(0xFFEDEBE8) : const Color(0xFF1C1B1A),
        onSurfaceVariant: dark ? const Color(0xFFB3AFAA) : const Color(0xFF5F5B56),
        outline: dark ? const Color(0xFF8A8580) : const Color(0xFF8A857F),
        outlineVariant: dark ? const Color(0xFF3A3835) : const Color(0xFFD9D6D1),
        // selected chips and segments: a light brand-red tint, so selection reads at a glance
        secondaryContainer: dark ? const Color(0xFF4A2426) : const Color(0xFFFADCD9),
        onSecondaryContainer: dark ? const Color(0xFFF7DAD7) : const Color(0xFF5A1216),
        surfaceTint: Colors.transparent,
        // warm neutrals, not the pink slab a seeded scheme gives
        inverseSurface: dark ? const Color(0xFFE6E3DF) : const Color(0xFF2B2927),
        onInverseSurface: dark ? const Color(0xFF1C1B1A) : const Color(0xFFEDEBE8),
        // the accent for snackbar actions, which sit on a dark surface in both modes
        inversePrimary: const Color(0xFFFFB3AE),
      );
      final data = ThemeData(
        colorScheme: cs,
        useMaterial3: true,
        scaffoldBackgroundColor: b == Brightness.dark ? cs.surface : cs.surfaceContainer,
        splashFactory: NoSplash.splashFactory, // press feedback comes from scale, not ink ripples
        snackBarTheme: SnackBarThemeData(
          behavior: SnackBarBehavior.floating,
          insetPadding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        bottomSheetTheme: const BottomSheetThemeData(
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(28))),
        ),
        segmentedButtonTheme: SegmentedButtonThemeData(
          // compact sideways only: compact height would leave a 40px tap target
          style: ButtonStyle(visualDensity: VisualDensity(horizontal: -2, vertical: 0)),
        ),
      );
      if (!dark) return data;
      // Dark mode: a lifted surface instead of the inverse slab, which was the brightest thing on the screen.
      return data.copyWith(
        snackBarTheme: data.snackBarTheme.copyWith(
          backgroundColor: cs.surfaceContainerHighest,
          contentTextStyle: data.typography.englishLike.bodyMedium!.merge(data.textTheme.bodyMedium).copyWith(color: cs.onSurface),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
            side: BorderSide(color: cs.outline.withValues(alpha: 0.4)),
          ),
        ),
      );
    }
    return MaterialApp(
      title: 'מבצעי רמי',
      debugShowCheckedModeBanner: false,
      theme: theme(Brightness.light),
      darkTheme: theme(Brightness.dark),
      locale: const Locale('he', 'IL'),
      supportedLocales: const [Locale('he', 'IL')],
      localizationsDelegates: const [
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      builder: (context, child) => _PhoneColumn(child: child!),
      home: DealsScreen(settings: settings, api: api, updater: updater),
    );
  }
}

/// On a wide window (web, tablet, desktop) the app is a phone layout, so keep it a centered
/// column instead of stretching it. The navigator sits inside, so the bottom nav, sheets,
/// dialogs and snackbars stay in the column too. At phone widths the child is returned as is.
class _PhoneColumn extends StatelessWidget {
  static const maxWidth = 640.0;
  final Widget child;
  const _PhoneColumn({required this.child});

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(builder: (context, box) {
      if (box.maxWidth <= maxWidth) return child;
      final mq = MediaQuery.of(context);
      return ColoredBox(
        color: Theme.of(context).scaffoldBackgroundColor,
        child: Center(
          child: SizedBox(
            width: maxWidth,
            child: MediaQuery(
              data: mq.copyWith(size: Size(maxWidth, mq.size.height)),
              child: child,
            ),
          ),
        ),
      );
    });
  }
}
