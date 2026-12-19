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
  static const String _keyCachedAddressLocale = 'cached_location_locale';
  static const String _keyCachedCity = 'cached_location_city';
  static const String _keyCachedLat = 'cached_location_lat';
  static const String _keyCachedLng = 'cached_location_lng';

  static const String _keyCameraFilter = 'hdl_camera_filter';
  static const String _keyCameraExposure = 'hdl_camera_exposure';
  static const String _keyCameraFlashMode = 'hdl_camera_flash_mode';
  static const String _keyCameraCaptureMode = 'hdl_camera_capture_mode';
  static const String _keyCameraLensIsFront = 'hdl_camera_lens_is_front';
  static const String _keyCameraZoom = 'hdl_camera_zoom';

  static const String _keyCollageShowFooter = 'hdl_collage_show_footer';
  static const String _keyCollageTitleText = 'hdl_collage_title_text';
  static const String _keyCollageSubtitleText = 'hdl_collage_subtitle_text';
  static const String _keyCollageDescriptionText = 'hdl_collage_description_text';
  static const String _keyCollageTitleFontSize = 'hdl_collage_title_font_size';
  static const String _keyCollageSubtitleFontSize = 'hdl_collage_subtitle_font_size';
  static const String _keyCollageDescriptionFontSize = 'hdl_collage_description_font_size';

  static const String _keyTemplateTitleText = 'hdl_template_title_text';
  static const String _keyTemplateSubtitleText = 'hdl_template_subtitle_text';
  static const String _keyTemplateDescriptionText = 'hdl_template_description_text';
  static const String _keyTemplateTitleFontSize = 'hdl_template_title_font_size';
  static const String _keyTemplateSubtitleFontSize = 'hdl_template_subtitle_font_size';
  static const String _keyTemplateDescriptionFontSize = 'hdl_template_description_font_size';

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
  static bool _watermarkVisible = false;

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
  static String _cachedAddressLocale = 'id';
  static String _cachedCity = defaultCity;
  static double _cachedLat = defaultLat;
  static double _cachedLng = defaultLng;

  static String _cameraFilter = 'original';
  static double _cameraExposure = 0.0;
  static String _cameraFlashMode = 'off';
  static String _cameraCaptureMode = 'FOTO';
  static bool _cameraLensIsFront = false;
  static double _cameraZoom = 1.0;

  static bool _collageShowFooter = true;
  static String _collageTitleText = '';
  static String _collageSubtitleText = '';
  static String _collageDescriptionText = '';
  static double _collageTitleFontSize = 75.0;
  static double _collageSubtitleFontSize = 48.0;
  static double _collageDescriptionFontSize = 34.0;

  static String _templateTitleText = '';
  static String _templateSubtitleText = '';
  static String _templateDescriptionText = '';
  static double _templateTitleFontSize = 75.0;
  static double _templateSubtitleFontSize = 48.0;
  static double _templateDescriptionFontSize = 34.0;

  /// Initializes SharedPreferences and loads saved settings into fast in-memory variables.
  static Future<void> init() async {
    if (_initialized) return;
    try {
      _prefs = await SharedPreferences.getInstance();
      String savedLogo = _prefs?.getString(_keyWatermarkLogo) ?? '';
      final serverLogo = BrandAssetService.activeWatermarkLogo;

      if (BrandAssetService.isActivated && serverLogo.isNotEmpty) {
        // Official server logo is installed/downloaded in HDL-STORE mode
        final bool hasSavedKey = _prefs?.containsKey(_keyWatermarkLogo) ?? false;
        final bool isExplicitNone = hasSavedKey && savedLogo.isEmpty;
        if (!isExplicitNone &&
            (savedLogo.isEmpty ||
                savedLogo.contains('default_logo') ||
                (!savedLogo.startsWith('assets/') && !File(savedLogo).existsSync()))) {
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
      _watermarkVisible = _prefs?.getBool(_keyWatermarkVisible) ?? false;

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
      _cachedAddressLocale = _prefs?.getString(_keyCachedAddressLocale) ?? 'id';
      _cachedCity = _prefs?.getString(_keyCachedCity) ?? defaultCity;
      _cachedLat = _prefs?.getDouble(_keyCachedLat) ?? defaultLat;
      _cachedLng = _prefs?.getDouble(_keyCachedLng) ?? defaultLng;

      _cameraFilter = _prefs?.getString(_keyCameraFilter) ?? 'original';
      _cameraExposure = _prefs?.getDouble(_keyCameraExposure) ?? 0.0;
      _cameraFlashMode = _prefs?.getString(_keyCameraFlashMode) ?? 'off';
      _cameraCaptureMode = _prefs?.getString(_keyCameraCaptureMode) ?? 'FOTO';
      _cameraLensIsFront = _prefs?.getBool(_keyCameraLensIsFront) ?? false;
      _cameraZoom = _prefs?.getDouble(_keyCameraZoom) ?? 1.0;

      _collageShowFooter = _prefs?.getBool(_keyCollageShowFooter) ?? true;
      _collageTitleText = _prefs?.getString(_keyCollageTitleText) ?? '';
      _collageSubtitleText = _prefs?.getString(_keyCollageSubtitleText) ?? '';
      _collageDescriptionText = _prefs?.getString(_keyCollageDescriptionText) ?? '';
      _collageTitleFontSize = _prefs?.getDouble(_keyCollageTitleFontSize) ?? 75.0;
      _collageSubtitleFontSize = _prefs?.getDouble(_keyCollageSubtitleFontSize) ?? 48.0;
      _collageDescriptionFontSize = _prefs?.getDouble(_keyCollageDescriptionFontSize) ?? 34.0;

      _templateTitleText = _prefs?.getString(_keyTemplateTitleText) ?? '';
      _templateSubtitleText = _prefs?.getString(_keyTemplateSubtitleText) ?? '';
      _templateDescriptionText = _prefs?.getString(_keyTemplateDescriptionText) ?? '';
      _templateTitleFontSize = _prefs?.getDouble(_keyTemplateTitleFontSize) ?? 75.0;
      _templateSubtitleFontSize = _prefs?.getDouble(_keyTemplateSubtitleFontSize) ?? 48.0;
      _templateDescriptionFontSize = _prefs?.getDouble(_keyTemplateDescriptionFontSize) ?? 34.0;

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
      if (_prefs?.getBool('hdl_default_aspect_4_3_v2') != true) {
        _prefs?.setString('camera_aspect_ratio_mode', '4:3');
        _prefs?.setBool('hdl_default_aspect_4_3_v2', true);
      }
      _initialized = true;
    } catch (e) {
      debugPrint('AppSettingsService init error: $e');
    }
  }

  // ─── Camera Filter, Exposure, Flash, Capture Mode, Lens & Zoom ──────────────
  static String get cameraFilter => _cameraFilter;
  static double get cameraExposure => _cameraExposure;
  static String get cameraFlashMode => _cameraFlashMode;
  static String get cameraCaptureMode => _cameraCaptureMode;
  static bool get cameraLensIsFront => _cameraLensIsFront;
  static double get cameraZoom => _cameraZoom;

  static Future<void> setCameraFilter(String val) async {
    if (_cameraFilter == val) return;
    _cameraFilter = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCameraFilter, val);
    } catch (_) {}
  }

  static Future<void> setCameraExposure(double val) async {
    if (_cameraExposure == val) return;
    _cameraExposure = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCameraExposure, val);
    } catch (_) {}
  }

  static Future<void> setCameraFlashMode(String val) async {
    if (_cameraFlashMode == val) return;
    _cameraFlashMode = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCameraFlashMode, val);
    } catch (_) {}
  }

  static Future<void> setCameraCaptureMode(String val) async {
    if (_cameraCaptureMode == val) return;
    _cameraCaptureMode = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCameraCaptureMode, val);
    } catch (_) {}
  }

  static Future<void> setCameraLensIsFront(bool val) async {
    if (_cameraLensIsFront == val) return;
    _cameraLensIsFront = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyCameraLensIsFront, val);
    } catch (_) {}
  }

  static Future<void> setCameraZoom(double val) async {
    if ((_cameraZoom - val).abs() < 0.01) return;
    _cameraZoom = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCameraZoom, val);
    } catch (_) {}
  }

  // ─── Collage Extended Persistence ──────────────────────────────────────────
  static bool get collageShowFooter => _collageShowFooter;
  static String get collageTitleText => _collageTitleText;
  static String get collageSubtitleText => _collageSubtitleText;
  static String get collageDescriptionText => _collageDescriptionText;
  static double get collageTitleFontSize => _collageTitleFontSize;
  static double get collageSubtitleFontSize => _collageSubtitleFontSize;
  static double get collageDescriptionFontSize => _collageDescriptionFontSize;

  static Future<void> setCollageShowFooter(bool val) async {
    if (_collageShowFooter == val) return;
    _collageShowFooter = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setBool(_keyCollageShowFooter, val);
    } catch (_) {}
  }

  static Future<void> setCollageTitleText(String val) async {
    if (_collageTitleText == val) return;
    _collageTitleText = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageTitleText, val);
    } catch (_) {}
  }

  static Future<void> setCollageSubtitleText(String val) async {
    if (_collageSubtitleText == val) return;
    _collageSubtitleText = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageSubtitleText, val);
    } catch (_) {}
  }

  static Future<void> setCollageDescriptionText(String val) async {
    if (_collageDescriptionText == val) return;
    _collageDescriptionText = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCollageDescriptionText, val);
    } catch (_) {}
  }

  static Future<void> setCollageTitleFontSize(double val) async {
    if (_collageTitleFontSize == val) return;
    _collageTitleFontSize = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCollageTitleFontSize, val);
    } catch (_) {}
  }

  static Future<void> setCollageSubtitleFontSize(double val) async {
    if (_collageSubtitleFontSize == val) return;
    _collageSubtitleFontSize = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCollageSubtitleFontSize, val);
    } catch (_) {}
  }

  static Future<void> setCollageDescriptionFontSize(double val) async {
    if (_collageDescriptionFontSize == val) return;
    _collageDescriptionFontSize = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyCollageDescriptionFontSize, val);
    } catch (_) {}
  }

  // ─── Template Extended Persistence ─────────────────────────────────────────
  static String get templateTitleText => _templateTitleText;
  static String get templateSubtitleText => _templateSubtitleText;
  static String get templateDescriptionText => _templateDescriptionText;
  static double get templateTitleFontSize => _templateTitleFontSize;
  static double get templateSubtitleFontSize => _templateSubtitleFontSize;
  static double get templateDescriptionFontSize => _templateDescriptionFontSize;

  static Future<void> setTemplateTitleText(String val) async {
    if (_templateTitleText == val) return;
    _templateTitleText = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateTitleText, val);
    } catch (_) {}
  }

  static Future<void> setTemplateSubtitleText(String val) async {
    if (_templateSubtitleText == val) return;
    _templateSubtitleText = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateSubtitleText, val);
    } catch (_) {}
  }

  static Future<void> setTemplateDescriptionText(String val) async {
    if (_templateDescriptionText == val) return;
    _templateDescriptionText = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyTemplateDescriptionText, val);
    } catch (_) {}
  }

  static Future<void> setTemplateTitleFontSize(double val) async {
    if (_templateTitleFontSize == val) return;
    _templateTitleFontSize = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyTemplateTitleFontSize, val);
    } catch (_) {}
  }

  static Future<void> setTemplateSubtitleFontSize(double val) async {
    if (_templateSubtitleFontSize == val) return;
    _templateSubtitleFontSize = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyTemplateSubtitleFontSize, val);
    } catch (_) {}
  }

  static Future<void> setTemplateDescriptionFontSize(double val) async {
    if (_templateDescriptionFontSize == val) return;
    _templateDescriptionFontSize = val;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setDouble(_keyTemplateDescriptionFontSize, val);
    } catch (_) {}
  }

  // ─── Camera Aspect Ratio ──────────────────────────────────────────────────
  static String get cameraAspectRatio => _prefs?.getString('camera_aspect_ratio_mode') ?? '4:3';

  static Future<void> setCameraAspectRatio(String mode) async {
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString('camera_aspect_ratio_mode', mode);
    } catch (_) {}
  }

  static bool get isExplicitNoLogo =>
      _prefs != null && _prefs!.containsKey(_keyWatermarkLogo) && _watermarkLogo.isEmpty;

  // ─── Watermark Logo ────────────────────────────────────────────────────────
  static String get watermarkLogo {
    if (!BrandAssetService.isActivated) {
      return '';
    }
    // Preserve explicit "No Logo" ('') choice if user explicitly saved it in HDL-STORE mode
    if (isExplicitNoLogo) {
      return '';
    }
    if (_watermarkLogo.isNotEmpty &&
        !_watermarkLogo.contains('default_logo') &&
        (_watermarkLogo.startsWith('assets/') || File(_watermarkLogo).existsSync())) {
      return _watermarkLogo;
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
  static String get cachedAddressLocale => _cachedAddressLocale;
  static String get cachedCity => _cachedCity;
  static double get cachedLat => _cachedLat;
  static double get cachedLng => _cachedLng;

  static Future<void> saveCachedLocation({
    required String address,
    required String city,
    required double lat,
    required double lng,
    String localeCode = 'id',
  }) async {
    _cachedAddress = address;
    _cachedAddressLocale = localeCode;
    _cachedCity = city;
    _cachedLat = lat;
    _cachedLng = lng;
    try {
      final prefs = _prefs ?? await SharedPreferences.getInstance();
      await prefs.setString(_keyCachedAddress, address);
      await prefs.setString(_keyCachedAddressLocale, localeCode);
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
