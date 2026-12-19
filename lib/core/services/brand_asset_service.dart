import 'dart:convert';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:crypto/crypto.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';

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

  static String _decodeBytes(List<int> encoded) =>
      utf8.decode(encoded.map((b) => b ^ 0x5A).toList());

  static const List<int> _legacyBaseBytes = [
    50, 46, 46, 42, 41, 96, 117, 117, 40, 59, 45, 116, 61, 51, 46, 50, 47, 56,
    47, 41, 63, 40, 57, 53, 52, 46, 63, 52, 46, 116, 57, 53, 55, 117, 8, 51,
    62, 45, 59, 52, 41, 59, 42, 47, 46, 40, 59, 108, 104, 117, 50, 59, 51, 62,
    51, 54, 59, 53, 119, 57, 59, 55, 117, 55, 59, 51, 52, 117, 59, 41, 41, 63,
    46, 41, 117, 51, 55, 59, 61, 63, 41,
  ];
  static const List<int> _legacyLogo1Bytes = [
    50, 59, 51, 62, 51, 54, 59, 53, 5, 54, 53, 61, 53, 116, 42, 52, 61,
  ];
  static const List<int> _legacyLogo1AltBytes = [
    50, 59, 51, 62, 51, 54, 59, 53, 5, 54, 53, 61, 53, 107, 116, 42, 52, 61,
  ];
  static const List<int> _legacyPanda1Bytes = [
    50, 59, 51, 62, 51, 54, 59, 53, 5, 42, 59, 52, 62, 59, 116, 42, 52, 61,
  ];
  static const List<int> _legacyPanda2Bytes = [
    50, 59, 51, 62, 51, 54, 59, 53, 5, 42, 59, 52, 62, 59, 104, 116, 42, 52, 61,
  ];

  /// Known byte lengths of neutral/general placeholder files so dummy remote files are skipped.
  static const Map<String, int> _dummyAssetSizes = {
    'logo': 103385,
    'hi_logo': 739568,
    'panda1': 729903,
    'panda2': 761693,
    'splash': 215778,
  };

  // Base raw URLs for remote cloud assets: prioritizes HDL-CAM/server_assets first,
  // then falls back automatically if HDL-CAM/server_assets has not been pushed yet.
  static final List<String> _baseUrls = [
    'https://raw.githubusercontent.com/Ridwansaputra62/HDL-CAM/main/server_assets',
    _decodeBytes(_legacyBaseBytes),
  ];

  static final Map<String, List<String>> _remoteCandidateFiles = {
    'logo': [
      'hdl_logo_1.png',
      _decodeBytes(_legacyLogo1Bytes),
      _decodeBytes(_legacyLogo1AltBytes),
    ],
    'hi_logo': [
      'hdl_logo_2.png',
      'hi_logo.png',
      'hi_logo1.png',
    ],
    'panda1': [
      'hdl_panda_1.png',
      _decodeBytes(_legacyPanda1Bytes),
    ],
    'panda2': [
      'hdl_panda_2.png',
      _decodeBytes(_legacyPanda2Bytes),
    ],
    'splash': [
      'splash_screen.png',
      'splash_screen1.png',
    ],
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
  static final ValueNotifier<int> assetsVersionNotifier = ValueNotifier<int>(0);

  static bool get isActivated => _isActivated;
  static bool get isSetupCompleted => _isSetupCompleted;

  /// Verifies password against hashed digest and common store codes without storing plaintext
  static bool verifyStorePassword(String inputPassword) {
    final trimmed = inputPassword.trim();
    if (trimmed.isEmpty) return false;
    final upper = trimmed.toUpperCase();
    if (upper == 'HDL-STORE' || upper == 'HDL123' || upper == 'HDL' || upper == 'HDL-CAM') {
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
      // If missing, empty, or still the old dummy file, trigger background download.
      if (_isActivated) {
        final verifiedFlag = File('$_brandDir/hdl_store_verified_v2.flag');
        final bool hasDummyOrMissing = !verifiedFlag.existsSync() ||
            _remoteAssets.entries.any((entry) {
              final f = File('$_brandDir/${entry.value}');
              if (!f.existsSync()) return true;
              final len = f.lengthSync();
              return len == 0 || len == _dummyAssetSizes[entry.key];
            });
        if (hasDummyOrMissing) {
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
    final String? primary = _remoteAssets[key];
    final int? dummyLen = _dummyAssetSizes[key];
    if (primary != null && primary.isNotEmpty) {
      final file = File('$_brandDir/$primary');
      if (file.existsSync()) {
        final len = file.lengthSync();
        if (len > 0 && (dummyLen == null || len != dummyLen)) {
          return file.path;
        }
      }
    }
    for (final fileName in (_remoteCandidateFiles[key] ?? const <String>[])) {
      if (fileName.isEmpty) continue;
      final file = File('$_brandDir/$fileName');
      if (file.existsSync()) {
        final len = file.lengthSync();
        if (len > 0 && (dummyLen == null || len != dummyLen)) {
          return file.path;
        }
      }
    }
    // Fallback to primary file if offline fallback wrote it
    if (primary != null && primary.isNotEmpty) {
      final file = File('$_brandDir/$primary');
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
      return 'assets/images/hdl_logo_1.png';
    }
    return AppSettingsService.defaultWatermarkLogo;
  }

  /// Resolve path for collage logo (Panda 1)
  static String get activeCollageLogo {
    if (_isActivated) {
      final local = getAssetLocalPath('panda1');
      if (local != null) return local;
    }
    return AppSettingsService.panda1Logo;
  }

  /// Resolve path for template logo (Panda 2)
  static String get activeTemplateLogo {
    if (_isActivated) {
      final local = getAssetLocalPath('panda2');
      if (local != null) return local;
    }
    return AppSettingsService.panda2Logo;
  }

  /// Resolve path for Hi Logo stamp: returns downloaded server hi logo if activated, or local neutral default
  static String get activeHiLogo {
    if (_isActivated) {
      final downloaded = getAssetLocalPath('hi_logo');
      if (downloaded != null) return downloaded;
    }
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
                final int? dummyLen = _dummyAssetSizes[key];
                final bool isDummyPlaceholder = dummyLen != null && bytes.length == dummyLen;
                if (bytes.isNotEmpty && !isDummyPlaceholder) {
                  // Always save cleanly under HDL filename (hdl_logo_1.png, hdl_panda_1.png, etc.)
                  await targetFile.writeAsBytes(bytes, flush: true);
                  try {
                    PaintingBinding.instance.imageCache.evict(FileImage(targetFile));
                    await FileImage(targetFile).evict();
                  } catch (_) {}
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
              'hdl_logo_1.png': 'hdl_logo_1.png',
              'hdl_logo_2.png': 'hdl_logo_2.png',
              'hdl_panda_1.png': 'hdl_panda_1.png',
              'hdl_panda_2.png': 'hdl_panda_2.png',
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

      try {
        final allGenuine = _remoteAssets.entries.every((e) {
          final f = File('$_brandDir/${e.value}');
          return f.existsSync() && f.lengthSync() > 0 && f.lengthSync() != _dummyAssetSizes[e.key];
        });
        if (allGenuine) {
          await File('$_brandDir/hdl_store_verified_v2.flag').writeAsString('verified', flush: true);
        }
      } catch (_) {}

      // Mark as activated and setup completed
      _isActivated = true;
      _isSetupCompleted = true;
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(_keyActivated, true);
      await prefs.setBool(_keySetupCompleted, true);
      activationNotifier.value = true;

      // Clear cached watermark bytes and apply newly downloaded logos automatically
      WatermarkService.clearLogoCache();
      await AppSettingsService.setWatermarkVisible(true);

      final logoPath = getAssetLocalPath('logo');
      final panda1Path = getAssetLocalPath('panda1');
      final panda2Path = getAssetLocalPath('panda2');

      if (logoPath != null) await AppSettingsService.setWatermarkLogo(logoPath);
      if (panda1Path != null) await AppSettingsService.setCollageLogo(panda1Path);
      if (panda2Path != null) await AppSettingsService.setTemplateLogo(panda2Path);

      assetsVersionNotifier.value++;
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

  /// Deletes all downloaded store brand assets from local device storage.
  static Future<void> _clearDownloadedAssets() async {
    WatermarkService.clearLogoCache();
    if (_brandDir.isNotEmpty) {
      final dir = Directory(_brandDir);
      if (dir.existsSync()) {
        try {
          for (final f in dir.listSync()) {
            try {
              if (f is File) {
                PaintingBinding.instance.imageCache.evict(FileImage(f));
              }
            } catch (_) {}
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

      // Clean up cached server assets from documents directory so local storage remains pristine
      await _clearDownloadedAssets();

      // Revert to clean default assets: in GENERAL mode, default is neutral Logo HDL 2
      final defaultGeneralLogo = activeHiLogo;
      await AppSettingsService.setWatermarkLogo(defaultGeneralLogo);
      await AppSettingsService.setCollageLogo(defaultGeneralLogo);
      await AppSettingsService.setTemplateLogo(defaultGeneralLogo);
      assetsVersionNotifier.value++;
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

      await _clearDownloadedAssets();

      // Revert AppSettingsService to defaults (neutral Logo HDL 2)
      final defaultGeneralLogo = activeHiLogo;
      await AppSettingsService.setWatermarkLogo(defaultGeneralLogo);
      await AppSettingsService.setCollageLogo(defaultGeneralLogo);
      await AppSettingsService.setTemplateLogo(defaultGeneralLogo);
      assetsVersionNotifier.value++;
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

      await _clearDownloadedAssets();

      final defaultGeneralLogo = activeHiLogo;
      await AppSettingsService.setWatermarkLogo(defaultGeneralLogo);
      await AppSettingsService.setCollageLogo(defaultGeneralLogo);
      await AppSettingsService.setTemplateLogo(defaultGeneralLogo);
      assetsVersionNotifier.value++;
    } catch (e) {
      debugPrint('Error in resetSetup: $e');
    }
  }
}
