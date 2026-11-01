import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';

/// Centralized, high-performance settings persistence service.
/// All reads are synchronous from in-memory cache (0ms latency, zero UI stutter),
/// and all writes update in-memory state instantly while persisting asynchronously in the background.
class AppSettingsService {
  AppSettingsService._();

  static const String _keyWatermarkLogo = 'hdl_watermark_logo';
  static const String _keyWatermarkVisible = 'hdl_watermark_visible';
  static const String _keyCollageTemplate = 'hdl_collage_template';
  static const String _keyCollageSizeMode = 'hdl_collage_size_mode';
  static const String _keyCollageLogo = 'hdl_collage_logo';
  static const String _keyCollageNoteMode = 'hdl_collage_note_mode';
  static const String _keyCollageShowHeader = 'hdl_collage_show_header';
  static const String _keyCollageShowTitle = 'hdl_collage_show_title';
  static const String _keyCollageShowSubtitle = 'hdl_collage_show_subtitle';
  static const String _keyCollageShowDescription = 'hdl_collage_show_description';

  static const String _keyTemplateType = 'hdl_template_type';
  static const String _keyTemplateSizeMode = 'hdl_template_size_mode';
  static const String _keyTemplateLogo = 'hdl_template_logo';
  static const String _keyTemplateNoteMode = 'hdl_template_note_mode';
  static const String _keyTemplateShowHeader = 'hdl_template_show_header';
  static const String _keyTemplateShowTitle = 'hdl_template_show_title';
  static const String _keyTemplateShowSubtitle = 'hdl_template_show_subtitle';
  static const String _keyTemplateShowDescription = 'hdl_template_show_description';
  static const String _keyTemplateIsRightWrong = 'hdl_template_is_right_wrong';

  static const String _keyCustomLogoPath = 'hdl_custom_logo_path';
  static const String _keyCustomLogoScale = 'hdl_custom_logo_scale';
  static const String _keyCustomLogoOffsetX = 'hdl_custom_logo_offset_x';
  static const String _keyCustomLogoOffsetY = 'hdl_custom_logo_offset_y';
  static const String _keyCachedAddress = 'cached_location_address';
  static const String _keyCachedCity = 'cached_location_city';
  static const String _keyCachedLat = 'cached_location_lat';
  static const String _keyCachedLng = 'cached_location_lng';

  // Default application settings:
  // In General mode: only Logo HDL 2 and Panda 2 exist. Default is Logo HDL 2.
  static const String defaultGeneralLogo = 'assets/images/default_logo1.png';
  static const String defaultWatermarkLogo = defaultGeneralLogo;
  static const String defaultCollageTemplate = 'col2Vertical';
  static const String defaultCollageSizeMode = 'fullSize';
  static const String defaultCollageLogo = defaultGeneralLogo;
  static const String defaultCollageNoteMode = 'perPhoto';
  static const bool defaultCollageShowHeader = true;
  static const bool defaultCollageShowTitle = true;
  static const bool defaultCollageShowSubtitle = false;
  static const bool defaultCollageShowDescription = false;

  static const String defaultTemplateType = 'col2Vertical';
  static const String defaultTemplateSizeMode = 'fullSize';
  static const String defaultTemplateLogo = defaultGeneralLogo;
  static const String defaultTemplateNoteMode = 'perPhoto';
  static const bool defaultTemplateShowHeader = true;
  static const bool defaultTemplateShowTitle = true;
  static const bool defaultTemplateShowSubtitle = false;
  static const bool defaultTemplateShowDescription = false;
  static const bool defaultTemplateIsRightWrong = false; // Before After

  static const String panda1Logo = 'assets/images/mascot_1.png';
  static const String panda2Logo = 'assets/images/mascot_2.png';
  static const String defaultAddress = 'Jl. Kb. Kacang III No.10, RT.10, Kb. Kacang, Kecamatan Tanah Abang, Kota Jakarta Pusat, Daerah Khusus Ibukota Jakarta 10240';
  static const String defaultCity = 'Jakarta Pusat';
  static const double defaultLat = -6.1938;
  static const double defaultLng = 106.8226;

  static SharedPreferences? _prefs;
  static bool _initialized = false;

  static String _watermarkLogo = defaultWatermarkLogo;
  static bool _watermarkVisible = true;

  static String _collageTemplate = defaultCollageTemplate;
  static String _collageSizeMode = defaultCollageSizeMode;
  static String _collageLogo = defaultCollageLogo;
  static String _collageNoteMode = defaultCollageNoteMode;
  static bool _collageShowHeader = defaultCollageShowHeader;
  static bool _collageShowTitle = defaultCollageShowTitle;
  static bool _collageShowSubtitle = defaultCollageShowSubtitle;
  static bool _collageShowDescription = defaultCollageShowDescription;

  static String _templateType = defaultTemplateType;
  static String _templateSizeMode = defaultTemplateSizeMode;
  static String _templateLogo = defaultTemplateLogo;
  static String _templateNoteMode = defaultTemplateNoteMode;
  static bool _templateShowHeader = defaultTemplateShowHeader;
  static bool _templateShowTitle = defaultTemplateShowTitle;
  static bool _templateShowSubtitle = defaultTemplateShowSubtitle;
  static bool _templateShowDescription = defaultTemplateShowDescription;
  static bool _templateIsRightWrong = defaultTemplateIsRightWrong;

  static String _customLogoPath = '';
  static double _customLogoScale = 1.0;
  static double _customLogoOffsetX = 0.0;
  static double _customLogoOffsetY = 0.0;
  static String _cachedAddress = defaultAddress;
  static String _cachedCity = defaultCity;
  static double _cachedLat = defaultLat;
  static double _cachedLng = defaultLng;

  /// Initializes SharedPreferences and loads saved settings into fast in-memory variables.
  static Future<void> init() async {
    if (_initialized) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      String savedLogo = _prefs?.getString(_keyWatermarkLogo) ?? '';
      final serverLogo = BrandAssetService.activeWatermarkLogo;

      if (BrandAssetService.isActivated && serverLogo.isNotEmpty) {
        // Official server logo is installed/downloaded in HDL-STORE mode
        if (savedLogo.isEmpty ||
            savedLogo.contains('default_logo') ||
            savedLogo.contains('hdl_logo_1') ||
            (!savedLogo.startsWith('assets/') && !File(savedLogo).existsSync())) {
          savedLogo = serverLogo;
          _prefs?.setString(_keyWatermarkLogo, serverLogo);
        }
      } else {
        // GENERAL mode: only 2 options allowed: Logo HDL 2 & Panda 2. Default is Logo HDL 2.
        final bool isAllowedGeneral = savedLogo == BrandAssetService.activeHiLogo ||
            savedLogo == 'assets/images/default_logo1.png' ||
            savedLogo == 'assets/images/hdl_logo_2.png' ||
            savedLogo.contains('hi_logo') ||
            savedLogo == BrandAssetService.activeTemplateLogo ||
            savedLogo == 'assets/images/mascot_2.png' ||
            savedLogo == 'assets/images/hdl_panda_2.png' ||
            savedLogo.contains('panda2') ||
            savedLogo.contains('mascot_2');
        if (!isAllowedGeneral) {
          savedLogo = BrandAssetService.activeHiLogo;
          _prefs?.setString(_keyWatermarkLogo, savedLogo);
        }
      }
      _watermarkLogo = savedLogo;
      _watermarkVisible = _prefs?.getBool(_keyWatermarkVisible) ?? true;

      _collageTemplate = _prefs?.getString(_keyCollageTemplate) ?? defaultCollageTemplate;
      _collageSizeMode = _prefs?.getString(_keyCollageSizeMode) ?? defaultCollageSizeMode;
      final savedCollage = _prefs?.getString(_keyCollageLogo);
      if (!BrandAssetService.isActivated) {
        final bool isAllowedCollage = savedCollage != null &&
            (savedCollage == BrandAssetService.activeHiLogo ||
                savedCollage == 'assets/images/default_logo1.png' ||
                savedCollage.contains('hi_logo') ||
                savedCollage == BrandAssetService.activeTemplateLogo ||
                savedCollage == 'assets/images/mascot_2.png' ||
                savedCollage.contains('panda2') ||
                savedCollage.contains('mascot_2'));
        _collageLogo = isAllowedCollage ? savedCollage : BrandAssetService.activeHiLogo;
        _prefs?.setString(_keyCollageLogo, _collageLogo);
      } else {
        _collageLogo = savedCollage ?? defaultCollageLogo;
      }
      _collageNoteMode = _prefs?.getString(_keyCollageNoteMode) ?? defaultCollageNoteMode;
      _collageShowHeader = _prefs?.getBool(_keyCollageShowHeader) ?? defaultCollageShowHeader;
      _collageShowTitle = _prefs?.getBool(_keyCollageShowTitle) ?? defaultCollageShowTitle;
      _collageShowSubtitle = _prefs?.getBool(_keyCollageShowSubtitle) ?? defaultCollageShowSubtitle;
      _collageShowDescription = _prefs?.getBool(_keyCollageShowDescription) ?? defaultCollageShowDescription;

      _templateType = _prefs?.getString(_keyTemplateType) ?? defaultTemplateType;
      _templateSizeMode = _prefs?.getString(_keyTemplateSizeMode) ?? defaultTemplateSizeMode;
      final savedTemplate = _prefs?.getString(_keyTemplateLogo);
      if (!BrandAssetService.isActivated) {
        final bool isAllowedTemplate = savedTemplate != null &&
            (savedTemplate == BrandAssetService.activeHiLogo ||
                savedTemplate == 'assets/images/default_logo1.png' ||
                savedTemplate.contains('hi_logo') ||
                savedTemplate == BrandAssetService.activeTemplateLogo ||
                savedTemplate == 'assets/images/mascot_2.png' ||
                savedTemplate.contains('panda2') ||
                savedTemplate.contains('mascot_2'));
        _templateLogo = isAllowedTemplate ? savedTemplate : BrandAssetService.activeHiLogo;
        _prefs?.setString(_keyTemplateLogo, _templateLogo);
      } else {
        _templateLogo = savedTemplate ?? defaultTemplateLogo;
      }
      _templateNoteMode = _prefs?.getString(_keyTemplateNoteMode) ?? defaultTemplateNoteMode;
      _templateShowHeader = _prefs?.getBool(_keyTemplateShowHeader) ?? defaultTemplateShowHeader;
      _templateShowTitle = _prefs?.getBool(_keyTemplateShowTitle) ?? defaultTemplateShowTitle;
      _templateShowSubtitle = _prefs?.getBool(_keyTemplateShowSubtitle) ?? defaultTemplateShowSubtitle;
      _templateShowDescription = _prefs?.getBool(_keyTemplateShowDescription) ?? defaultTemplateShowDescription;
      _templateIsRightWrong = _prefs?.getBool(_keyTemplateIsRightWrong) ?? defaultTemplateIsRightWrong;

      _customLogoPath = _prefs?.getString(_keyCustomLogoPath) ?? '';
      _customLogoScale = _prefs?.getDouble(_keyCustomLogoScale) ?? 1.0;
      _customLogoOffsetX = _prefs?.getDouble(_keyCustomLogoOffsetX) ?? 0.0;
      _customLogoOffsetY = _prefs?.getDouble(_keyCustomLogoOffsetY) ?? 0.0;
      _cachedAddress = _prefs?.getString(_keyCachedAddress) ?? defaultAddress;
      _cachedCity = _prefs?.getString(_keyCachedCity) ?? defaultCity;
      _cachedLat = _prefs?.getDouble(_keyCachedLat) ?? defaultLat;
      _cachedLng = _prefs?.getDouble(_keyCachedLng) ?? defaultLng;

      if (_prefs?.getBool('hdl_logo_defaults_v11') != true) {
        _prefs?.setDouble('watermark_time_scale', 0.95);
        _prefs?.setDouble('watermark_time_offset_x', -2.0);
        _prefs?.setDouble('watermark_time_offset_y', 10.0);
        _prefs?.setDouble('watermark_location_scale', 0.95);
        _prefs?.setDouble('watermark_location_offset_x', -2.0);
        _prefs?.setDouble('watermark_location_offset_y', 10.0);

        _prefs?.setDouble('logo_scale_standard', 1.04);
        _prefs?.setDouble('logo_offset_x_standard', -10.0);
        _prefs?.setDouble('logo_offset_y_standard', 34.0);

        _prefs?.setDouble('logo_scale_hi', 0.79);
        _prefs?.setDouble('logo_offset_x_hi', -4.0);
        _prefs?.setDouble('logo_offset_y_hi', 12.0);

        _prefs?.setDouble('logo_scale_panda1', 1.00);
        _prefs?.setDouble('logo_offset_x_panda1', -16.0);
        _prefs?.setDouble('logo_offset_y_panda1', 20.0);

        _prefs?.setDouble('logo_scale_panda2', 1.10);
        _prefs?.setDouble('logo_offset_x_panda2', -4.0);
        _prefs?.setDouble('logo_offset_y_panda2', 16.0);

        _prefs?.setString('camera_aspect_ratio_mode', '4:3');
        _prefs?.setBool('hdl_logo_defaults_v11', true);
      }
      _initialized = true;
    } catch (e) {
      debugPrint('AppSettingsService init error: $e');
    }
  }

  // ─── Camera Aspect Ratio ──────────────────────────────────────────────────
  static String get cameraAspectRatio => _prefs?.getString('camera_aspect_ratio_mode') ?? '4:3';

  static Future<void> setCameraAspectRatio(String mode) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString('camera_aspect_ratio_mode', mode);
    } catch (_) {}
  }

  // ─── Watermark Logo ────────────────────────────────────────────────────────
  static String get watermarkLogo {
    if (!BrandAssetService.isActivated) {
      return '';
    }
    final serverLogo = BrandAssetService.activeWatermarkLogo;
    if (serverLogo.isNotEmpty) {
      return serverLogo;
    }
    return _watermarkLogo;
  }

  static Future<void> setWatermarkLogo(String path) async {
    if (_watermarkLogo == path) return;
    _watermarkLogo = path;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyWatermarkLogo, path);
    } catch (e) {
      debugPrint('Error saving watermark logo: $e');
    }
  }

  // ─── Watermark Visibility ──────────────────────────────────────────────────
  static bool get watermarkVisible => _watermarkVisible;

  static Future<void> setWatermarkVisible(bool visible) async {
    if (_watermarkVisible == visible) return;
    _watermarkVisible = visible;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyWatermarkVisible, visible);
    } catch (e) {
      debugPrint('Error saving watermark visibility: $e');
    }
  }

  // ─── Collage Settings ──────────────────────────────────────────────────────
  static String get collageTemplate => _collageTemplate;
  static String get collageSizeMode => _collageSizeMode;
  static String get collageLogo => _collageLogo;
  static String get collageNoteMode => _collageNoteMode;
  static bool get collageShowHeader => _collageShowHeader;
  static bool get collageShowTitle => _collageShowTitle;
  static bool get collageShowSubtitle => _collageShowSubtitle;
  static bool get collageShowDescription => _collageShowDescription;

  static Future<void> setCollageTemplate(String val) async {
    if (_collageTemplate == val) return;
    _collageTemplate = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageTemplate, val);
    } catch (e) {
      debugPrint('Error saving collage template: $e');
    }
  }

  static Future<void> setCollageSizeMode(String val) async {
    if (_collageSizeMode == val) return;
    _collageSizeMode = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageSizeMode, val);
    } catch (e) {
      debugPrint('Error saving collage size mode: $e');
    }
  }

  static Future<void> setCollageLogo(String path) async {
    if (_collageLogo == path) return;
    _collageLogo = path;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageLogo, path);
    } catch (e) {
      debugPrint('Error saving collage logo: $e');
    }
  }

  static Future<void> setCollageNoteMode(String val) async {
    if (_collageNoteMode == val) return;
    _collageNoteMode = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageNoteMode, val);
    } catch (e) {
      debugPrint('Error saving collage note mode: $e');
    }
  }

  static Future<void> setCollageShowHeader(bool val) async {
    if (_collageShowHeader == val) return;
    _collageShowHeader = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyCollageShowHeader, val);
    } catch (e) {
      debugPrint('Error saving collage show header: $e');
    }
  }

  static Future<void> setCollageShowTitle(bool val) async {
    if (_collageShowTitle == val) return;
    _collageShowTitle = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyCollageShowTitle, val);
    } catch (e) {
      debugPrint('Error saving collage show title: $e');
    }
  }

  static Future<void> setCollageShowSubtitle(bool val) async {
    if (_collageShowSubtitle == val) return;
    _collageShowSubtitle = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyCollageShowSubtitle, val);
    } catch (e) {
      debugPrint('Error saving collage show subtitle: $e');
    }
  }

  static Future<void> setCollageShowDescription(bool val) async {
    if (_collageShowDescription == val) return;
    _collageShowDescription = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyCollageShowDescription, val);
    } catch (e) {
      debugPrint('Error saving collage show description: $e');
    }
  }

  // ─── Template Settings ─────────────────────────────────────────────────────
  static String get templateType => _templateType;
  static String get templateSizeMode => _templateSizeMode;
  static String get templateLogo => _templateLogo;
  static String get templateNoteMode => _templateNoteMode;
  static bool get templateShowHeader => _templateShowHeader;
  static bool get templateShowTitle => _templateShowTitle;
  static bool get templateShowSubtitle => _templateShowSubtitle;
  static bool get templateShowDescription => _templateShowDescription;
  static bool get templateIsRightWrong => _templateIsRightWrong;

  static Future<void> setTemplateType(String val) async {
    if (_templateType == val) return;
    _templateType = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateType, val);
    } catch (e) {
      debugPrint('Error saving template type: $e');
    }
  }

  static Future<void> setTemplateSizeMode(String val) async {
    if (_templateSizeMode == val) return;
    _templateSizeMode = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateSizeMode, val);
    } catch (e) {
      debugPrint('Error saving template size mode: $e');
    }
  }

  static Future<void> setTemplateLogo(String path) async {
    if (_templateLogo == path) return;
    _templateLogo = path;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateLogo, path);
    } catch (e) {
      debugPrint('Error saving template logo: $e');
    }
  }

  static Future<void> setTemplateNoteMode(String val) async {
    if (_templateNoteMode == val) return;
    _templateNoteMode = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateNoteMode, val);
    } catch (e) {
      debugPrint('Error saving template note mode: $e');
    }
  }

  static Future<void> setTemplateShowHeader(bool val) async {
    if (_templateShowHeader == val) return;
    _templateShowHeader = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyTemplateShowHeader, val);
    } catch (e) {
      debugPrint('Error saving template show header: $e');
    }
  }

  static Future<void> setTemplateShowTitle(bool val) async {
    if (_templateShowTitle == val) return;
    _templateShowTitle = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyTemplateShowTitle, val);
    } catch (e) {
      debugPrint('Error saving template show title: $e');
    }
  }

  static Future<void> setTemplateShowSubtitle(bool val) async {
    if (_templateShowSubtitle == val) return;
    _templateShowSubtitle = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyTemplateShowSubtitle, val);
    } catch (e) {
      debugPrint('Error saving template show subtitle: $e');
    }
  }

  static Future<void> setTemplateShowDescription(bool val) async {
    if (_templateShowDescription == val) return;
    _templateShowDescription = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyTemplateShowDescription, val);
    } catch (e) {
      debugPrint('Error saving template show description: $e');
    }
  }

  static Future<void> setTemplateIsRightWrong(bool val) async {
    if (_templateIsRightWrong == val) return;
    _templateIsRightWrong = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyTemplateIsRightWrong, val);
    } catch (e) {
      debugPrint('Error saving template is right wrong: $e');
    }
  }

  // ─── Custom Logo Settings & Per-Logo Adjustments ─────────────────────────────
  static String get customLogoPath => _customLogoPath;
  static double get customLogoScale => _customLogoScale;
  static double get customLogoOffsetX => _customLogoOffsetX;
  static double get customLogoOffsetY => _customLogoOffsetY;

  static String getLogoKey(String path) {
    if (path.contains('hdl_logo_2') || path.contains('hi_logo') || path.contains('default_logo1')) {
      return 'hi';
    } else if (path.contains('mascot_2') ||
        path.contains('panda2') ||
        path.contains('hdl_panda_2') ||
        path.contains('hdl_panda2')) {
      return 'panda2';
    } else if (path.contains('mascot_1') ||
        path.contains('panda1') ||
        path.contains('hdl_panda_1') ||
        path.contains('hdl_panda')) {
      return 'panda1';
    } else {
      return 'standard';
    }
  }

  static double getDefaultScaleFor(String path) {
    final key = getLogoKey(path);
    if (key == 'standard') return 1.04;
    if (key == 'hi') return 0.79;
    if (key == 'panda1') return 1.00;
    if (key == 'panda2') return 1.10;
    return 1.0;
  }

  static double getDefaultOffsetXFor(String path) {
    final key = getLogoKey(path);
    if (key == 'standard') return -10.0;
    if (key == 'hi') return -4.0;
    if (key == 'panda1') return -16.0;
    if (key == 'panda2') return -4.0;
    return 0.0;
  }

  static double getDefaultOffsetYFor(String path) {
    final key = getLogoKey(path);
    if (key == 'standard') return 34.0;
    if (key == 'hi') return 12.0;
    if (key == 'panda1') return 20.0;
    if (key == 'panda2') return 16.0;
    return 0.0;
  }

  static double getLogoScaleFor(String path) {
    final key = getLogoKey(path);
    return _prefs?.getDouble('logo_scale_$key') ?? getDefaultScaleFor(path);
  }

  static double getLogoOffsetXFor(String path) {
    final key = getLogoKey(path);
    return _prefs?.getDouble('logo_offset_x_$key') ?? getDefaultOffsetXFor(path);
  }

  static double getLogoOffsetYFor(String path) {
    final key = getLogoKey(path);
    return _prefs?.getDouble('logo_offset_y_$key') ?? getDefaultOffsetYFor(path);
  }

  static Future<void> saveLogoSettingsFor(
    String path, {
    required double scale,
    required double offsetX,
    required double offsetY,
  }) async {
    final key = getLogoKey(path);
    _customLogoScale = scale;
    _customLogoOffsetX = offsetX;
    _customLogoOffsetY = offsetY;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble('logo_scale_$key', scale);
      await prefs.setDouble('logo_offset_x_$key', offsetX);
      await prefs.setDouble('logo_offset_y_$key', offsetY);
    } catch (e) {
      debugPrint('Error saving per-logo adjustments: $e');
    }
  }

  static Future<void> setLogoAdjustments({
    required double scale,
    required double offsetX,
    required double offsetY,
  }) async {
    _customLogoScale = scale;
    _customLogoOffsetX = offsetX;
    _customLogoOffsetY = offsetY;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCustomLogoScale, scale);
      await prefs.setDouble(_keyCustomLogoOffsetX, offsetX);
      await prefs.setDouble(_keyCustomLogoOffsetY, offsetY);
    } catch (e) {
      debugPrint('Error saving logo adjustments: ');
    }
  }

  static Future<void> setCustomLogoSettings({
    required String path,
    required double scale,
    required double offsetX,
    required double offsetY,
  }) async {
    _customLogoPath = path;
    _customLogoScale = scale;
    _customLogoOffsetX = offsetX;
    _customLogoOffsetY = offsetY;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCustomLogoPath, path);
      await prefs.setDouble(_keyCustomLogoScale, scale);
      await prefs.setDouble(_keyCustomLogoOffsetX, offsetX);
      await prefs.setDouble(_keyCustomLogoOffsetY, offsetY);
    } catch (e) {
      debugPrint('Error saving custom logo settings: $e');
    }
  }

  // ─── Cached Location ────────────────────────────────────────────────────────
  static String get cachedAddress => _cachedAddress;
  static String get cachedCity => _cachedCity;
  static double get cachedLat => _cachedLat;
  static double get cachedLng => _cachedLng;

  static Future<void> saveCachedLocation({
    required String address,
    required String city,
    required double lat,
    required double lng,
  }) async {
    _cachedAddress = address;
    _cachedCity = city;
    _cachedLat = lat;
    _cachedLng = lng;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCachedAddress, address);
      await prefs.setString(_keyCachedCity, city);
      await prefs.setDouble(_keyCachedLat, lat);
      await prefs.setDouble(_keyCachedLng, lng);
    } catch (e) {
      debugPrint('Error saving cached location: $e');
    }
  }

  // ─── Unified Time, Date & Location Watermark Settings ──────────────────────
  static double get defaultTimeScale => 0.95;
  static double get defaultTimeOffsetX => -2.0;
  static double get defaultTimeOffsetY => 10.0;

  static double get defaultLocationScale => 0.95;
  static double get defaultLocationOffsetX => -2.0;
  static double get defaultLocationOffsetY => 10.0;

  static double get timeScale => _prefs?.getDouble('watermark_time_scale') ?? defaultTimeScale;
  static double get timeOffsetX => _prefs?.getDouble('watermark_time_offset_x') ?? defaultTimeOffsetX;
  static double get timeOffsetY => _prefs?.getDouble('watermark_time_offset_y') ?? defaultTimeOffsetY;

  static double get locationScale => _prefs?.getDouble('watermark_location_scale') ?? timeScale;
  static double get locationOffsetX => _prefs?.getDouble('watermark_location_offset_x') ?? timeOffsetX;
  static double get locationOffsetY => _prefs?.getDouble('watermark_location_offset_y') ?? timeOffsetY;

  static Future<void> saveTimeAndLocationSettings({
    required double scale,
    required double offsetX,
    required double offsetY,
  }) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble('watermark_time_scale', scale);
      await prefs.setDouble('watermark_time_offset_x', offsetX);
      await prefs.setDouble('watermark_time_offset_y', offsetY);
      await prefs.setDouble('watermark_location_scale', scale);
      await prefs.setDouble('watermark_location_offset_x', offsetX);
      await prefs.setDouble('watermark_location_offset_y', offsetY);
    } catch (e) {
      debugPrint('Error saving time and location settings: $e');
    }
  }

  static Future<void> saveTimeSettings({
    required double scale,
    required double offsetX,
    required double offsetY,
  }) async {
    await saveTimeAndLocationSettings(scale: scale, offsetX: offsetX, offsetY: offsetY);
  }

  static Future<void> saveLocationSettings({
    required double scale,
    required double offsetX,
    required double offsetY,
  }) async {
    await saveTimeAndLocationSettings(scale: scale, offsetX: offsetX, offsetY: offsetY);
  }
}
