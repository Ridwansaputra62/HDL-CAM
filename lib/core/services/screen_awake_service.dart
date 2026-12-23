import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Controls native screen keep-awake state (Android FLAG_KEEP_SCREEN_ON /
/// iOS UIApplication.isIdleTimerDisabled) without extra plugin dependencies.
class ScreenAwakeService {
  static const MethodChannel _channel = MethodChannel('com.hdl.hdl_cam/device');

  static bool _isEnabled = false;

  static Future<void> setKeepAwake(bool enabled) async {
    if (_isEnabled == enabled) return;
    _isEnabled = enabled;
    try {
      await _channel.invokeMethod('setKeepScreenOn', {'enabled': enabled});
    } on MissingPluginException {
      // Unsupported platform (desktop/web/test) — ignore safely.
    } catch (e) {
      debugPrint('ScreenAwakeService error: $e');
    }
  }
}
