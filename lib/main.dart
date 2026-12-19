import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:hdl_cam/core/services/app_route_observer.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';
import 'package:hdl_cam/core/services/theme_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';
import 'package:hdl_cam/screens/splash_screen.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  // Initialize date formatting, localization, theme, and brand assets in parallel
  // so the single Flutter SplashScreen renders with minimal cold-start delay.
  await Future.wait([
    initializeDateFormatting('id_ID', null),
    initializeDateFormatting('en_US', null),
    initializeDateFormatting('zh_CN', null),
    initializeDateFormatting('id', null),
    initializeDateFormatting('en', null),
    initializeDateFormatting('zh', null),
    EasyLocalization.ensureInitialized(),
    ThemeService.init(),
    BrandAssetService.init(),
  ]);
  await AppSettingsService.init();

  // Lock interface to portraitUp so camera page and layout never rotate
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);

  runApp(
    EasyLocalization(
      supportedLocales: const [Locale('id'), Locale('en'), Locale('zh')],
      path: 'assets/translations',
      fallbackLocale: const Locale('id'),
      startLocale: const Locale('id'),
      child: const HdlCameraApp(),
    ),
  );
}

class HdlCameraApp extends StatelessWidget {
  const HdlCameraApp({super.key});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<ThemeMode>(
      valueListenable: ThemeService.themeNotifier,
      builder: (context, currentThemeMode, child) {
        final easyLoc = EasyLocalization.of(context);
        return MaterialApp(
          title: 'HDL-CAM',
          debugShowCheckedModeBanner: false,
          navigatorObservers: [appRouteObserver],
          theme: AppTheme.lightTheme,
          darkTheme: AppTheme.darkTheme,
          themeMode: currentThemeMode,
          localizationsDelegates: easyLoc?.delegates,
          supportedLocales: easyLoc?.supportedLocales ?? const [Locale('id'), Locale('en'), Locale('zh')],
          locale: easyLoc?.locale,
          home: const SplashScreen(),
        );
      },
    );
  }
}
