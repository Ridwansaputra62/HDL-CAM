import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';

/// Resolves the logos, mascots and splash image used for watermarks.
///
/// All assets are bundled with the app (assets/images). Nothing is
/// downloaded at runtime and there is no hidden or password-gated mode.
class BrandAssetService {
  BrandAssetService._();

  static const String _keyActivated = 'hdl_store_activated';
  static const String _keySetupCompleted = 'hdl_setup_flow_completed_v1';

  static final ValueNotifier<bool> activationNotifier = ValueNotifier<bool>(false);

  /// Kept for compatibility with screens that branch on it; always false.
  static bool get isActivated => false;

  /// The app has no setup flow; it opens straight to the camera.
  static bool get isSetupCompleted => true;

  /// Clears flags left by older builds that had a store-activation flow.
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (prefs.getBool(_keyActivated) ?? false) {
        await prefs.setBool(_keyActivated, false);
      }
      await prefs.setBool(_keySetupCompleted, true);
      activationNotifier.value = false;
    } catch (e) {
      debugPrint('BrandAssetService init error: $e');
    }
  }

  /// Watermark logo (bundled default).
  static String get activeWatermarkLogo => AppSettingsService.defaultWatermarkLogo;

  /// Collage logo (mascot 1).
  static String get activeCollageLogo => AppSettingsService.panda1Logo;

  /// Template logo (mascot 2).
  static String get activeTemplateLogo => AppSettingsService.panda2Logo;

  /// Round "HDL CAM" stamp logo.
  static String get activeHiLogo => 'assets/images/default_logo1.png';

  /// ImageProvider for a bundled asset path or a user-picked local file.
  static ImageProvider getImageProvider(String path) {
    if (path.isEmpty) {
      return const AssetImage('assets/images/default_logo.png');
    }
    if (path.startsWith('/') || path.contains('\\') || (File(path).existsSync())) {
      return FileImage(File(path));
    }
    return AssetImage(path);
  }

  /// Splash image (bundled).
  static ImageProvider getSplashImageProvider() {
    return const AssetImage('assets/images/initial_splash.png');
  }
}
