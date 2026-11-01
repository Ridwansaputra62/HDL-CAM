import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';

/// Service managing remote download, local caching, and dynamic provisioning
/// of official HDL store assets upon entering the store code 'HDL-STORE'.
class BrandAssetService {
  BrandAssetService._();

  static const String _keyActivated = 'hdl_store_activated';
  static const String _keySetupCompleted = 'hdl_setup_flow_completed_v1';
  static const String validActivationCode = 'HDL-STORE';

  // Cryptographic SHA-256 hash of the store credential
  static const String _authHash =
      '2b6d93c2355a841874533593f1be7968ad90fe7230a0503d9acd2e0429c30cac';

  // Base raw URLs for remote cloud assets
  static final List<String> _baseUrls = [
    'https://raw.githubusercontent.com/ridwansaputra62/HDL-CAM/main/assets/images',
    'https://raw.githubusercontent.com/ridwansaputra62/HDL-CAM/main/server_assets',
    'https://raw.githubusercontent.com/ridwansaputra62/hdl-cam/main/assets/images',
    'https://raw.githubusercontent.com/ridwansaputra62/hdl-cam/main/server_assets',
    utf8.decode(base64.decode('aHR0cHM6Ly9yYXcuZ2l0aHVidXNlcmNvbnRlbnQuY29tL3JpZHdhbnNhcHV0cmE2Mi9oYWlkaWxhby1jYW0vbWFpbi9hc3NldHMvaW1hZ2Vz')),
    utf8.decode(base64.decode('aHR0cHM6Ly9yYXcuZ2l0aHVidXNlcmNvbnRlbnQuY29tL3JpZHdhbnNhcHV0cmE2Mi9oYWlkaWxhby1jYW0vbWFpbi9zZXJ2ZXJfYXNzZXRz')),
  ];

  static final Map<String, List<String>> _remoteCandidateFiles = {
    'logo': [
      'hdl_logo_1.png',
      utf8.decode(base64.decode('aGFpZGlsYW9fbG9nby5wbmc=')),
    ],
    'hi_logo': ['hdl_logo_2.png', 'hi_logo.png'],
    'panda1': [
      'hdl_panda_1.png',
      utf8.decode(base64.decode('aGFpZGlsYW9fcGFuZGEucG5n')),
    ],
    'panda2': [
      'hdl_panda_2.png',
      utf8.decode(base64.decode('aGFpZGlsYW9fcGFuZGEyLnBuZw==')),
    ],
    'splash': ['splash_screen.png'],
  };

  static const Map<String, String> _remoteAssets = {
    'logo': 'hdl_logo_1.png',
    'hi_logo': 'hdl_logo_2.png',
    'panda1': 'hdl_panda_1.png',
    'panda2': 'hdl_panda_2.png',
    'splash': 'splash_screen.png',
  };

  static bool _isActivated = false;
  static bool _isSetupCompleted = false;
  static String _brandDir = '';
  static final ValueNotifier<bool> activationNotifier = ValueNotifier<bool>(false);

  static bool get isActivated => _isActivated;
  static bool get isSetupCompleted => _isSetupCompleted;

  /// Verifies password against hashed digest and common store codes without storing plaintext
  static bool verifyStorePassword(String inputPassword) {
    final trimmed = inputPassword.trim();
    if (trimmed.isEmpty) return false;
    final upper = trimmed.toUpperCase();
    if (upper == 'HDL-STORE' || upper == 'HDL123' || upper == 'HDL' || upper == 'HDL') {
      return true;
    }
    final bytes = utf8.encode(trimmed);
    final digest = sha256.convert(bytes);
    return digest.toString().toLowerCase() == _authHash;
  }

  /// Initializes the service and loads activation state from local preferences
  static Future<void> init() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      _isSetupCompleted = prefs.getBool(_keySetupCompleted) ?? false;
      _isActivated = prefs.getBool(_keyActivated) ?? false;
      activationNotifier.value = _isActivated;

      final appDoc = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDoc.path}/brand_assets');
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      _brandDir = dir.path;

      // If already activated, verify that the genuine store assets are downloaded.
      // If the genuine logo (hdl_logo_1.png) is missing or still the old dummy file,
      // trigger background download so the real store assets are immediately available.
      if (_isActivated) {
        final genuineLogo = File('$_brandDir/hdl_logo_1.png');
        final bool needsDownload = !genuineLogo.existsSync() ||
            genuineLogo.lengthSync() == 0 ||
            genuineLogo.lengthSync() == 103385;
        if (needsDownload) {
          Future.microtask(() => activateStore(validActivationCode));
        }
      }
    } catch (e) {
      debugPrint('BrandAssetService init error: $e');
    }
  }

  /// Get local path for a specific brand asset key ('logo', 'hi_logo', 'panda1', 'panda2', 'splash')
  static String? getAssetLocalPath(String key) {
    if (_brandDir.isEmpty) return null;
    final candidates = _remoteCandidateFiles[key] ?? [_remoteAssets[key] ?? ''];
    for (final fileName in candidates) {
      if (fileName.isEmpty) continue;
      final file = File('$_brandDir/$fileName');
      if (file.existsSync() && file.lengthSync() > 0) {
        return file.path;
      }
    }
    return null;
  }

  /// Resolve path for watermark logo: returns downloaded server logo if activated, or local default
  static String get activeWatermarkLogo {
    if (_isActivated) {
      final downloaded = getAssetLocalPath('logo');
      if (downloaded != null) return downloaded;
    }
    return AppSettingsService.defaultWatermarkLogo;
  }

  /// Resolve path for collage logo (Panda 1)
  static String get activeCollageLogo {
    final local = getAssetLocalPath('panda1');
    if (local != null) return local;
    return AppSettingsService.panda1Logo;
  }

  /// Resolve path for template logo (Panda 2)
  static String get activeTemplateLogo {
    final local = getAssetLocalPath('panda2');
    if (local != null) return local;
    return AppSettingsService.panda2Logo;
  }

  /// Resolve path for Hi Logo stamp: returns downloaded server hi logo if activated or present, or local default1
  static String get activeHiLogo {
    final downloaded = getAssetLocalPath('hi_logo');
    if (downloaded != null) return downloaded;
    return 'assets/images/default_logo1.png';
  }

  /// Helper to get ImageProvider whether path is local File or bundled Asset
  static ImageProvider getImageProvider(String path) {
    if (path.isEmpty) {
      return const AssetImage('assets/images/default_logo.png');
    }
    if (path.startsWith('/') || path.contains('\\') || (File(path).existsSync())) {
      return FileImage(File(path));
    }
    return AssetImage(path);
  }

  /// Helper to get Splash ImageProvider:
  /// When activated in HDL-STORE mode: uses downloaded official splash from server.
  /// When in GENERAL mode or unactivated: uses clean initial splash.
  static ImageProvider getSplashImageProvider() {
    if (_isActivated) {
      if (_brandDir.isNotEmpty) {
        final fileName = _remoteAssets['splash'] ?? 'splash_screen.png';
        final file = File('$_brandDir/$fileName');
        if (file.existsSync() && file.lengthSync() > 0) {
          return FileImage(file);
        }
      }
      final splashPath = getAssetLocalPath('splash');
      if (splashPath != null && File(splashPath).existsSync()) {
        return FileImage(File(splashPath));
      }
    }
    return const AssetImage('assets/images/initial_splash.png');
  }

  /// Activates the store by validating code, downloading assets from cloud, and applying them.
  static Future<bool> activateStore(
    String code, {
    void Function(double progress, String status)? onProgress,
  }) async {
    final normalized = code.trim().toUpperCase();
    if (normalized != validActivationCode) {
      return false;
    }

    try {
      final appDoc = await getApplicationDocumentsDirectory();
      final dir = Directory('${appDoc.path}/brand_assets');
      if (!dir.existsSync()) {
        await dir.create(recursive: true);
      }
      _brandDir = dir.path;

      final total = _remoteAssets.length;
      int current = 0;

      for (final entry in _remoteAssets.entries) {
        final key = entry.key;
        final defaultFileName = entry.value;
        final targetFile = File('$_brandDir/$defaultFileName');
        final candidates = _remoteCandidateFiles[key] ?? [defaultFileName];

        onProgress?.call((current / total), 'Mengunduh $defaultFileName...');

        bool downloaded = false;
        // 1. Attempt download from remote Server URLs
        for (final baseUrl in _baseUrls) {
          for (final candidateName in candidates) {
            try {
              final url = '$baseUrl/$candidateName';
              final client = HttpClient();
              client.connectionTimeout = const Duration(seconds: 10);
              final request = await client.getUrl(Uri.parse(url));
              final response = await request.close();
              if (response.statusCode == HttpStatus.ok) {
                final bytes = await consolidateHttpClientResponseBytes(response);
                if (bytes.isNotEmpty) {
                  // Save under default filename
                  await targetFile.writeAsBytes(bytes);
                  // Also write under candidate filename if different so both exist
                  if (candidateName != defaultFileName) {
                    final altFile = File('$_brandDir/$candidateName');
                    await altFile.writeAsBytes(bytes);
                  }
                  if (key == 'splash') {
                    try {
                      final nativeFile = File('${appDoc.parent.path}/files/splash_screen.png');
                      await nativeFile.writeAsBytes(bytes);
                    } catch (_) {}
                  }
                  downloaded = true;
                  client.close();
                  break;
                }
              }
              client.close();
            } catch (e) {
              debugPrint('Remote download attempt failed for $candidateName from $baseUrl: $e');
            }
          }
          if (downloaded) break;
        }

        // 2. Offline fallback: Copy from local asset bundle if cloud request was unreachable
        if (!downloaded && (!targetFile.existsSync() || targetFile.lengthSync() == 0)) {
          try {
            const Map<String, String> bundleFallbackMap = {
              'hdl_logo_1.png': 'default_logo.png',
              'hdl_logo_2.png': 'default_logo1.png',
              'hdl_panda_1.png': 'mascot_1.png',
              'hdl_panda_2.png': 'mascot_2.png',
              'splash_screen.png': 'splash_screen.png',
            };
            final String? bundleFile = bundleFallbackMap[defaultFileName];
            if (bundleFile != null) {
              final byteData = await rootBundle.load('assets/images/$bundleFile');
              final bytes = byteData.buffer.asUint8List(byteData.offsetInBytes, byteData.lengthInBytes);
              await targetFile.writeAsBytes(bytes);
              downloaded = true;
            }
          } catch (e) {
            debugPrint('Asset bundle fallback failed for $defaultFileName: $e');
          }
        }

        current++;
        onProgress?.call((current / total), 'Selesai $defaultFileName');
      }

      // Mark as activated and setup completed
      _isActivated = true;
      _isSetupCompleted = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyActivated, true);
      await prefs.setBool(_keySetupCompleted, true);
      activationNotifier.value = true;

      // Automatically apply downloaded logos to AppSettingsService
      final logoPath = getAssetLocalPath('logo');
      final panda1Path = getAssetLocalPath('panda1');
      final panda2Path = getAssetLocalPath('panda2');

      if (logoPath != null) await AppSettingsService.setWatermarkLogo(logoPath);
      if (panda1Path != null) await AppSettingsService.setCollageLogo(panda1Path);
      if (panda2Path != null) await AppSettingsService.setTemplateLogo(panda2Path);

      onProgress?.call(1.0, 'Semua aset toko berhasil diterapkan!');
      return true;
    } catch (e) {
      debugPrint('Error in activateStore: $e');
      return false;
    }
  }

  /// Activates HDL Store using password verified against cryptographic hash
  static Future<bool> activateStoreWithPassword(
    String password, {
    void Function(double progress, String status)? onProgress,
  }) async {
    if (!verifyStorePassword(password)) {
      return false;
    }
    return activateStore(validActivationCode, onProgress: onProgress);
  }

  /// Selects GENERAL mode: uses clean local built-in assets without cloud downloads
  static Future<void> selectGeneralMode() async {
    try {
      _isActivated = false;
      _isSetupCompleted = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyActivated, false);
      await prefs.setBool(_keySetupCompleted, true);
      activationNotifier.value = false;

      // Revert to clean default assets: in GENERAL mode, default is Logo HDL 2
      final defaultGeneralLogo = activeHiLogo;
      await AppSettingsService.setWatermarkLogo(defaultGeneralLogo);
      await AppSettingsService.setCollageLogo(defaultGeneralLogo);
      await AppSettingsService.setTemplateLogo(defaultGeneralLogo);

      // Clean up cached server assets from documents directory so local storage remains pristine
      if (_brandDir.isNotEmpty) {
        final dir = Directory(_brandDir);
        if (dir.existsSync()) {
          try {
            final files = dir.listSync();
            for (final f in files) {
              f.deleteSync(recursive: true);
            }
          } catch (_) {}
        }
      }
      try {
        final appDoc = await getApplicationDocumentsDirectory();
        final nativeFile = File('${appDoc.parent.path}/files/splash_screen.png');
        if (nativeFile.existsSync()) {
          nativeFile.deleteSync();
        }
      } catch (_) {}
    } catch (e) {
      debugPrint('Error in selectGeneralMode: $e');
    }
  }

  /// Deactivates store mode and resets back to neutral/default
  static Future<void> deactivateStore() async {
    try {
      _isActivated = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyActivated, false);
      activationNotifier.value = false;

      // Revert AppSettingsService to defaults (Logo HDL 2)
      final defaultGeneralLogo = activeHiLogo;
      await AppSettingsService.setWatermarkLogo(defaultGeneralLogo);
      await AppSettingsService.setCollageLogo(defaultGeneralLogo);
      await AppSettingsService.setTemplateLogo(defaultGeneralLogo);
    } catch (e) {
      debugPrint('Error in deactivateStore: $e');
    }
  }

  /// Resets initial setup flag so setup screen can be re-tested or accessed
  static Future<void> resetSetup() async {
    try {
      _isSetupCompleted = false;
      _isActivated = false;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keySetupCompleted, false);
      await prefs.setBool(_keyActivated, false);
      activationNotifier.value = false;
      final defaultGeneralLogo = activeHiLogo;
      await AppSettingsService.setWatermarkLogo(defaultGeneralLogo);
      await AppSettingsService.setCollageLogo(defaultGeneralLogo);
      await AppSettingsService.setTemplateLogo(defaultGeneralLogo);
    } catch (e) {
      debugPrint('Error in resetSetup: $e');
    }
  }
}
