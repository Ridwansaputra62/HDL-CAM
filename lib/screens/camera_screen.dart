import 'package:native_device_orientation/native_device_orientation.dart';
import 'dart:async';
import 'dart:ui' as ui;
import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:google_fonts/google_fonts.dart';

import 'package:hdl_cam/core/services/location_service.dart';
import 'package:hdl_cam/core/services/photo_storage_service.dart';
import 'package:hdl_cam/core/services/theme_service.dart';
import 'package:hdl_cam/core/services/video_watermark_service.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';
import 'package:hdl_cam/screens/collage_screen.dart';
import 'package:hdl_cam/screens/gallery_screen.dart';
import 'package:hdl_cam/screens/comparison_template_screen.dart';
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/services/locale_service.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';
import 'package:hdl_cam/core/services/watermark_queue_service.dart';
import 'package:hdl_cam/screens/store_activation_screen.dart';
import 'package:hdl_cam/core/services/app_route_observer.dart';
import 'package:hdl_cam/core/services/screen_awake_service.dart';
import 'package:hdl_cam/core/widgets/camera_annotation_overlay.dart';

class CameraScreen extends StatefulWidget {
  final bool isPickerMode;
  
  const CameraScreen({super.key, this.isPickerMode = false});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> with WidgetsBindingObserver, RouteAware {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];
  int _selectedCameraIndex = 0;
  CameraDescription? _primaryBackCamera;
  CameraDescription? _ultraWideBackCamera;
  CameraDescription? _frontCamera;
  static const MethodChannel _deviceChannel = MethodChannel('com.hdl.hdl_cam/device');
  bool _hasSeparateUltraWideLens = false;
  bool _hasLogicalZoomOut = false;
  bool _ultraWideInfoProbed = false;
  double _ultraWideZoomFactor = 0.6;
  double _backMinZoom = 1.0;
  double _backMaxZoom = 4.0;
  bool _isSwitchingLens = false;
  bool _isSwitchCoolingDown = false;
  bool _isCameraInitialized = false;
  bool _isCapturing = false;
  bool _isCoveredByRoute = false;
  bool _isInitializingCamera = false;
  bool _isResumingFromNav = false;
  bool _pendingReinit = false;
  bool _isRecovering = false;
  bool _zoomProbed = false;
  Timer? _backgroundCameraDisposeTimer;
  Future<void>? _lifecycleDisposingFuture;
  Future<void>? _navigationDisposingFuture;
  Timer? _autoRecoveryTimer;
  int _autoRecoveryAttempts = 0;
  // Fly-to-Gallery capture animation state
  File? _flyingPhotoFile;
  bool _showShutterFlash = false;
  int _flyAnimKey = 0;


  // Watermark toggle state (Default: ON, Logo Standar per user request)
  bool _isWatermarkVisible = AppSettingsService.watermarkVisible;
  String _selectedLogoPath = AppSettingsService.watermarkLogo;

  // Hardware sensor orientation using native_device_orientation package
  StreamSubscription<NativeDeviceOrientation>? _orientationSubscription;
  NativeDeviceOrientation _nativeOrientation = NativeDeviceOrientation.portraitUp;
  int _deviceDegrees = 0;

  double get _logoTurns {
    switch (_nativeOrientation) {
      case NativeDeviceOrientation.landscapeLeft:
        return 0.25; // 90° clockwise when phone is tilted to the left
      case NativeDeviceOrientation.landscapeRight:
        return -0.25; // -90° counter-clockwise when phone is tilted to the right
      case NativeDeviceOrientation.portraitDown:
        return 0.5;
      case NativeDeviceOrientation.portraitUp:
      case NativeDeviceOrientation.unknown:
      default:
        return 0.0;
    }
  }

  void _updateOrientation(NativeDeviceOrientation orient) {
    if (orient == NativeDeviceOrientation.unknown) return;
    if (_nativeOrientation != orient) {
      setState(() {
        _nativeOrientation = orient;
        switch (orient) {
          case NativeDeviceOrientation.landscapeLeft:
            _deviceDegrees = 270;
            break;
          case NativeDeviceOrientation.landscapeRight:
            _deviceDegrees = 90;
            break;
          case NativeDeviceOrientation.portraitDown:
            _deviceDegrees = 180;
            break;
          case NativeDeviceOrientation.portraitUp:
          default:
            _deviceDegrees = 0;
            break;
        }
      });
      debugPrint('NativeDeviceOrientation changed to $orient (deg: $_deviceDegrees, turns: $_logoTurns)');
    }
  }


  // Active per-logo adjustments
  double get _currentLogoScale => AppSettingsService.getLogoScaleFor(_selectedLogoPath);
  double get _currentLogoOffsetX => AppSettingsService.getLogoOffsetXFor(_selectedLogoPath);
  double get _currentLogoOffsetY => AppSettingsService.getLogoOffsetYFor(_selectedLogoPath);

  // Active Time & Location adjustments
  double get _currentTimeScale => AppSettingsService.timeScale;
  double get _currentTimeOffsetX => AppSettingsService.timeOffsetX;
  double get _currentTimeOffsetY => AppSettingsService.timeOffsetY;

  double get _currentLocationScale => AppSettingsService.locationScale;
  double get _currentLocationOffsetX => AppSettingsService.locationOffsetX;
  double get _currentLocationOffsetY => AppSettingsService.locationOffsetY;

  // Video Recording & Torch Senter state
  bool _isRecordingVideo = false;
  Timer? _videoTimer;
  int _videoRecordSeconds = 0;

  String _formatDuration(int seconds) {
    final int mins = seconds ~/ 60;
    final int secs = seconds % 60;
    final String minsStr = mins.toString().padLeft(2, '0');
    final String secsStr = secs.toString().padLeft(2, '0');
    return '$minsStr:$secsStr';
  }

  // Flash mode, Mode selection & Aspect ratio state
  FlashMode _flashMode = FlashMode.off;
  String _selectedMode = 'FOTO';
  String _aspectRatioMode = '4:3';
  double _aspectRatioValue = 3 / 4;

  // Tap-to-Focus & Zoom level state
  Offset? _focusPoint;
  bool _showFocusCircle = false;
  Timer? _focusTimer;
  double _currentZoom = 1.0;
  double _minZoom = 1.0;
  double _maxZoom = 4.0;
  double _baseZoom = 1.0;
  bool _showPinchZoomBadge = false;
  Timer? _pinchZoomBadgeTimer;
  bool _isSettingZoom = false;
  double? _pendingZoom;
  FixedExtentScrollController _verticalZoomController = FixedExtentScrollController(initialItem: 0);
  List<double> _wheelZooms = [];

  // Exposure / Brightness state
  double _minExposure = -2.0;
  double _maxExposure = 2.0;
  double _currentExposure = 0.0;
  bool _showBrightnessSlider = false;

  // Camera Visual Effect & Beauty Filters (Default: 'original')
  String _activeFilter = 'original'; // original, beauty, warm, vivid, cinematic, clear
  bool _showFilterSelector = false;

  // Auto-hide timer for brightness & filter popup (5 seconds)
  Timer? _popupAutoCloseTimer;

  // Live pre-capture annotation editor state
  final GlobalKey<CameraAnnotationOverlayState> _annotationKey = GlobalKey<CameraAnnotationOverlayState>();
  bool _isAnnotationEditMode = false;
  CameraAnnotationTool _annotationTool = CameraAnnotationTool.symbol;
  Color _annotationColor = const Color(0xFFC8102E);
  Color? _annotationBgColor; // null = transparent background by default
  double _annotationStrokeWidth = 6.0;
  bool _annotationIsEraser = false;
  static const List<Color> _annotationPalette = [
    Color(0xFFC8102E),
    Color(0xFFE2C474),
    Color(0xFFFFD700),
    Color(0xFF4CAF50),
    Color(0xFF2196F3),
    Colors.white,
    Color(0xFF1E2022),
  ];

  void _startPopupAutoCloseTimer() {
    _popupAutoCloseTimer?.cancel();
    _popupAutoCloseTimer = Timer(const Duration(seconds: 5), () {
      if (mounted) {
        setState(() {
          _showBrightnessSlider = false;
          _showFilterSelector = false;
        });
      }
    });
  }

  final List<Map<String, dynamic>> _filterPresets = const [
    {'id': 'original', 'key': 'camera.filter_original', 'icon': Icons.auto_awesome_motion_rounded},
    {'id': 'beauty', 'key': 'camera.filter_beauty', 'icon': Icons.face_retouching_natural_rounded},
    {'id': 'warm', 'key': 'camera.filter_warm', 'icon': Icons.wb_sunny_rounded},
    {'id': 'vivid', 'key': 'camera.filter_vivid', 'icon': Icons.auto_fix_high_rounded},
    {'id': 'cinematic', 'key': 'camera.filter_cinematic', 'icon': Icons.movie_filter_rounded},
    {'id': 'clear', 'key': 'camera.filter_clear', 'icon': Icons.diamond_rounded},
  ];

  List<double>? _getColorMatrixList(String filterId) {
    switch (filterId) {
      case 'beauty':
        // Soft glowing brightness & gentle warm skin-tone boost
        return <double>[
          1.06, 0.02, 0.00, 0.0, 10.0,
          0.00, 1.04, 0.02, 0.0, 8.0,
          0.00, 0.00, 1.02, 0.0, 6.0,
          0.00, 0.00, 0.00, 1.0, 0.0,
        ];
      case 'warm':
        // Cozy dining warm tones for food & restaurant atmosphere
        return <double>[
          1.12, 0.00, 0.00, 0.0, 8.0,
          0.00, 1.04, 0.00, 0.0, 4.0,
          0.00, 0.00, 0.94, 0.0, -4.0,
          0.00, 0.00, 0.00, 1.0, 0.0,
        ];
      case 'vivid':
        // Ultra crisp high dynamic range color & deep contrast
        return <double>[
          1.20, -0.05, -0.05, 0.0, 0.0,
          -0.05, 1.20, -0.05, 0.0, 0.0,
          -0.05, -0.05, 1.20, 0.0, 0.0,
          0.00, 0.00, 0.00, 1.0, 0.0,
        ];
      case 'cinematic':
        // Rich film contrast with subtle cool shadows
        return <double>[
          1.10, -0.02, -0.02, 0.0, -5.0,
          -0.02, 1.06, -0.02, 0.0, -2.0,
          -0.02, -0.02, 1.15, 0.0, 8.0,
          0.00, 0.00, 0.00, 1.0, 0.0,
        ];
      case 'clear':
        // Crystal clean daylight brightness booster
        return <double>[
          1.08, 0.00, 0.00, 0.0, 14.0,
          0.00, 1.08, 0.00, 0.0, 14.0,
          0.00, 0.00, 1.08, 0.0, 14.0,
          0.00, 0.00, 0.00, 1.0, 0.0,
        ];
      default:
        return null;
    }
  }

  ColorFilter? _getColorFilter(String filterId) {
    final matrix = _getColorMatrixList(filterId);
    return matrix != null ? ColorFilter.matrix(matrix) : null;
  }

  Future<void> _setBrightness(double value) async {
    _startPopupAutoCloseTimer();
    if (_controller == null || !_controller!.value.isInitialized) return;
    try {
      final clamped = value.clamp(_minExposure, _maxExposure);
      await _controller!.setExposureOffset(clamped);
      setState(() {
        _currentExposure = clamped;
      });
      AppSettingsService.setCameraExposure(clamped);
    } catch (e) {
      debugPrint('Error setting exposure offset: $e');
    }
  }

  void _toggleAspectRatio() {
    setState(() {
      if (_aspectRatioMode == '5:3' || _aspectRatioMode == '3:5') {
        _aspectRatioMode = '4:3';
        _aspectRatioValue = 3 / 4;
      } else if (_aspectRatioMode == '4:3') {
        _aspectRatioMode = '4:5';
        _aspectRatioValue = 4 / 5;
      } else if (_aspectRatioMode == '4:5') {
        _aspectRatioMode = '1:1';
        _aspectRatioValue = 1.0;
      } else {
        _aspectRatioMode = '5:3';
        _aspectRatioValue = 3 / 5;
      }
    });
    AppSettingsService.setCameraAspectRatio(_aspectRatioMode);
  }

  Future<void> _setZoom(double zoom) async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    final bool isBackLens = _controller!.description.lensDirection == CameraLensDirection.back;
    final double effectiveMin = isBackLens ? _minZoom : 1.0;
    final double targetZoom = zoom.clamp(effectiveMin, _maxZoom);

    setState(() {
      _currentZoom = targetZoom;
    });

    // Handle physical ultra-wide camera switching when hardware exposes it as a separate camera ID
    if (isBackLens && _hasSeparateUltraWideLens && _ultraWideBackCamera != null && _primaryBackCamera != null && !_isRecordingVideo) {
      final double switchToUltraThreshold = (_ultraWideZoomFactor + 0.15).clamp(0.55, 0.85);
      if (targetZoom <= switchToUltraThreshold && _controller!.description != _ultraWideBackCamera) {
        if (!_isSwitchingLens) {
          _isSwitchingLens = true;
          try {
            await _onNewCameraSelected(_ultraWideBackCamera!, initialZoom: _ultraWideZoomFactor);
            AppSettingsService.setCameraZoom(_ultraWideZoomFactor);
          } finally {
            _isSwitchingLens = false;
          }
        }
        return;
      } else if (targetZoom >= 0.95 && _controller!.description == _ultraWideBackCamera) {
        if (!_isSwitchingLens) {
          _isSwitchingLens = true;
          try {
            await _onNewCameraSelected(_primaryBackCamera!, initialZoom: targetZoom);
            AppSettingsService.setCameraZoom(targetZoom);
          } finally {
            _isSwitchingLens = false;
          }
        }
        return;
      }
    }

    if (_isSettingZoom) {
      _pendingZoom = targetZoom;
      return;
    }

    _isSettingZoom = true;
    try {
      final bool onUltraWide = isBackLens &&
          _hasSeparateUltraWideLens &&
          _ultraWideBackCamera != null &&
          _controller!.description == _ultraWideBackCamera;
      final double hardwareZoom = onUltraWide
          ? (targetZoom / _ultraWideZoomFactor).clamp(1.0, 2.0)
          : targetZoom;
      await _controller!.setZoomLevel(hardwareZoom);
      AppSettingsService.setCameraZoom(targetZoom);
      if (mounted) {
        setState(() {
          _currentZoom = targetZoom;
        });
      }
    } catch (e) {
      debugPrint('Error setting zoom: $e');
      if (targetZoom < 1.0 && mounted && !_hasSeparateUltraWideLens && !_hasLogicalZoomOut) {
        setState(() {
          _currentZoom = 1.0;
        });
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              'camera.zoom_limit_notice'.trSafe(),
              style: GoogleFonts.outfit(fontSize: 12, color: Colors.white),
            ),
            backgroundColor: Colors.black87,
            behavior: SnackBarBehavior.floating,
            duration: const Duration(seconds: 3),
          ),
        );
      }
    } finally {
      _isSettingZoom = false;
      if (_pendingZoom != null) {
        final double next = _pendingZoom!;
        _pendingZoom = null;
        _setZoom(next);
      }
    }
  }

  void _handleScaleStart(ScaleStartDetails details) {
    _baseZoom = _currentZoom;
    if (details.pointerCount >= 2 && _showFocusCircle) {
      setState(() => _showFocusCircle = false);
    }
  }

  void _handleScaleUpdate(ScaleUpdateDetails details) {
    if (details.pointerCount >= 2) {
      final double targetZoom = (_baseZoom * details.scale).clamp(_minZoom, _maxZoom);
      if ((targetZoom - _currentZoom).abs() > 0.01) {
        _setZoom(targetZoom);
        setState(() {
          _showPinchZoomBadge = true;
        });
        _pinchZoomBadgeTimer?.cancel();
        _pinchZoomBadgeTimer = Timer(const Duration(milliseconds: 1400), () {
          if (mounted) setState(() => _showPinchZoomBadge = false);
        });
      }
    }
  }

  void _syncVerticalWheel() {
    if (!_verticalZoomController.hasClients || _wheelZooms.isEmpty) return;
    final int targetIndex = _wheelZooms.indexWhere((val) => (val - _currentZoom).abs() < 0.06);
    if (targetIndex >= 0 && targetIndex < _wheelZooms.length) {
      if (_verticalZoomController.selectedItem != targetIndex) {
        _verticalZoomController.animateToItem(
          targetIndex,
          duration: const Duration(milliseconds: 200),
          curve: Curves.easeOutCubic,
        );
      }
    }
  }

  void _updateWheelZooms() {
    final List<double> levels = [];
    final double start = _minZoom;
    final double end = _maxZoom > 5.0 ? 5.0 : _maxZoom;

    double val = start;
    while (val <= end + 0.05) {
      final double rounded = double.parse(val.toStringAsFixed(1));
      if (!levels.contains(rounded)) {
        levels.add(rounded);
      }
      val += 0.1;
    }

    if (!levels.contains(1.0)) {
      levels.add(1.0);
      levels.sort();
    }

    _wheelZooms = levels;

    final int idx1x = _wheelZooms.indexWhere((val) => (val - _currentZoom).abs() < 0.06);
    if (idx1x >= 0) {
      if (_verticalZoomController.hasClients) {
        _verticalZoomController.jumpToItem(idx1x);
      } else {
        _verticalZoomController = FixedExtentScrollController(initialItem: idx1x);
      }
    }
  }

  void _handleScaleEnd(ScaleEndDetails details) {
    _syncVerticalWheel();
  }

  Future<void> _onTapToFocus(TapUpDetails details, BoxConstraints constraints) async {
    if (_controller == null || !_controller!.value.isInitialized) return;
    if (_showPinchZoomBadge) return;

    final Offset localPosition = details.localPosition;
    final double dx = (localPosition.dx / constraints.maxWidth).clamp(0.0, 1.0);
    final double dy = (localPosition.dy / constraints.maxHeight).clamp(0.0, 1.0);

    setState(() {
      _focusPoint = localPosition;
      _showFocusCircle = true;
    });

    _focusTimer?.cancel();
    _focusTimer = Timer(const Duration(milliseconds: 1200), () {
      if (mounted) {
        setState(() {
          _showFocusCircle = false;
        });
      }
    });

    try {
      await _controller!.setFocusPoint(Offset(dx, dy));
      await _controller!.setFocusMode(FocusMode.auto);
      await _controller!.setExposurePoint(Offset(dx, dy));
      await _controller!.setExposureMode(ExposureMode.auto);
      if (_controller != null && _controller!.value.isInitialized) {
        await _applyFlashMode(_controller!);
      }
    } catch (e) {
      debugPrint('Focus error: $e');
    }
  }

  // Location state: immediately initialized from instant in-memory cache so it never spins or waits!
  LocationInfo _currentLocation = LocationService.getCachedLocation();

  // Live Clock state
  late Timer _clockTimer;
  DateTime _now = DateTime.now();

  // Storage & Gallery thumbnail state
  int _photoCount = 0;
  File? _lastPhotoFile;
  StreamSubscription? _taskCompletedSub;

  static FlashMode _flashModeFromString(String mode) {
    switch (mode) {
      case 'auto':
        return FlashMode.auto;
      case 'always':
        return FlashMode.always;
      case 'torch':
        return FlashMode.torch;
      case 'off':
      default:
        return FlashMode.off;
    }
  }

  static String _flashModeToString(FlashMode mode) {
    switch (mode) {
      case FlashMode.auto:
        return 'auto';
      case FlashMode.always:
        return 'always';
      case FlashMode.torch:
        return 'torch';
      case FlashMode.off:
        return 'off';
    }
  }

  @override
  void initState() {
    super.initState();
    _activeFilter = AppSettingsService.cameraFilter;
    _flashMode = _flashModeFromString(AppSettingsService.cameraFlashMode);
    _selectedMode = AppSettingsService.cameraCaptureMode;
    _currentExposure = AppSettingsService.cameraExposure;
    _currentZoom = AppSettingsService.cameraZoom;

    final savedAspect = AppSettingsService.cameraAspectRatio;
    if (savedAspect == '5:3' || savedAspect == '3:5') {
      _aspectRatioMode = '5:3';
      _aspectRatioValue = 3 / 5;
    } else if (savedAspect == '1:1') {
      _aspectRatioMode = '1:1';
      _aspectRatioValue = 1.0;
    } else if (savedAspect == '4:5') {
      _aspectRatioMode = '4:5';
      _aspectRatioValue = 4 / 5;
    } else {
      _aspectRatioMode = '4:3';
      _aspectRatioValue = 3 / 4;
    }
    WidgetsBinding.instance.addObserver(this);
    ScreenAwakeService.setKeepAwake(true);

    // Ensure appropriate logo is applied based on active mode
    if (BrandAssetService.isActivated) {
      final activeServerLogo = BrandAssetService.activeWatermarkLogo;
      if (activeServerLogo.isNotEmpty && !AppSettingsService.isExplicitNoLogo) {
        if (_selectedLogoPath.isEmpty ||
            _selectedLogoPath.contains('default_logo') ||
            _selectedLogoPath.contains('mascot_')) {
          _selectedLogoPath = activeServerLogo;
          AppSettingsService.setWatermarkLogo(activeServerLogo);
        }
      }
    } else if (!AppSettingsService.isExplicitNoLogo) {
      // In GENERAL mode: only 2 logos permitted (Logo HDL 2 & Panda 2). Default is Logo HDL 2.
      final bool isAllowedGeneral = _selectedLogoPath == BrandAssetService.activeHiLogo ||
          _selectedLogoPath == 'assets/images/default_logo1.png' ||
          _selectedLogoPath == 'assets/images/hdl_logo_2.png' ||
          _selectedLogoPath.contains('hi_logo') ||
          _selectedLogoPath == BrandAssetService.activeTemplateLogo ||
          _selectedLogoPath == 'assets/images/mascot_2.png' ||
          _selectedLogoPath == 'assets/images/hdl_panda_2.png' ||
          _selectedLogoPath.contains('panda2') ||
          _selectedLogoPath.contains('mascot_2');
      if (!isAllowedGeneral) {
        _selectedLogoPath = BrandAssetService.activeHiLogo;
        AppSettingsService.setWatermarkLogo(_selectedLogoPath);
      }
    }
    // Initialize hardware sensor orientation listener via native_device_orientation
    try {
      NativeDeviceOrientationCommunicator()
          .orientation(useSensor: true)
          .then((orient) {
        if (mounted) {
          _updateOrientation(orient);
        }
      }).catchError((e) {
        debugPrint('Initial native orientation error: $e');
      });

      _orientationSubscription = NativeDeviceOrientationCommunicator()
          .onOrientationChanged(useSensor: true)
          .listen((orient) {
        if (mounted) {
          _updateOrientation(orient);
        }
      });
    } catch (e) {
      debugPrint('Orientation stream init error: $e');
    }

    _initializeCamera();
    _loadLatestPhotoInfo();

    // Listen to background watermark completions to update photo counts & thumbnail
    _taskCompletedSub = WatermarkQueueService.onTaskCompleted.stream.listen((_) {
      if (mounted) {
        _loadLatestPhotoInfo();
      }
    });

    BrandAssetService.assetsVersionNotifier.addListener(_onBrandAssetsUpdated);

    // Auto-fetch fresh GPS in background seamlessly without blocking address display
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _fetchLocation(silent: true);
    });

    // Start live clock update every 1 second
    _clockTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
      if (mounted) {
        setState(() {
          _now = DateTime.now();
        });
      }
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final modalRoute = ModalRoute.of(context);
    if (modalRoute is PageRoute) {
      appRouteObserver.subscribe(this, modalRoute);
    }
    final String prevLang = LocaleService.languageCode;
    LocaleService.update(context.locale);
    if (prevLang != LocaleService.languageCode ||
        AppSettingsService.cachedAddressLocale != LocaleService.languageCode) {
      _currentLocation = LocationService.localizeLocationInfo(
        _currentLocation,
        LocaleService.languageCode,
      );
      _fetchLocation(silent: true, forceRegeocode: true);
    }
  }

  @override
  void reassemble() {
    super.reassemble();
    if (!_isCoveredByRoute && (_controller == null || !_controller!.value.isInitialized)) {
      _initializeCamera();
    }
  }

  void _onBrandAssetsUpdated() {
    if (!mounted) return;
    setState(() {
      _selectedLogoPath = BrandAssetService.isActivated
          ? AppSettingsService.watermarkLogo
          : BrandAssetService.activeHiLogo;
      _isWatermarkVisible = AppSettingsService.watermarkVisible;
    });
  }

  @override
  void dispose() {
    BrandAssetService.assetsVersionNotifier.removeListener(_onBrandAssetsUpdated);
    appRouteObserver.unsubscribe(this);
    WidgetsBinding.instance.removeObserver(this);
    ScreenAwakeService.setKeepAwake(false);

    _backgroundCameraDisposeTimer?.cancel();
    _autoRecoveryTimer?.cancel();
    _orientationSubscription?.cancel();
    _clockTimer.cancel();
    _videoTimer?.cancel();
    _popupAutoCloseTimer?.cancel();
    _taskCompletedSub?.cancel();
    _pinchZoomBadgeTimer?.cancel();
    _verticalZoomController.dispose();
    _isCameraInitialized = false;
    final oldController = _controller;
    _controller = null;
    if (oldController != null) {
      try {
        oldController.removeListener(_onCameraControllerChanged);
        oldController.dispose();
      } catch (_) {}
    }
    super.dispose();
  }

  @override
  void didPushNext() {
    super.didPushNext();
    _autoRecoveryTimer?.cancel();
    _isCoveredByRoute = true;
    ScreenAwakeService.setKeepAwake(false);
    _stopCameraForNavigation();
  }

  @override
  void didPopNext() {
    super.didPopNext();
    ScreenAwakeService.setKeepAwake(true);
    _resumeCameraAfterNavigation();
  }

  Future<void> _resumeCameraAfterNavigation() async {
    _isCoveredByRoute = false;
    _autoRecoveryAttempts = 0;
    _autoRecoveryTimer?.cancel();
    _backgroundCameraDisposeTimer?.cancel();
    _resumeOrientationSensor();
    _loadLatestPhotoInfo();
    if (BrandAssetService.isActivated) {
      final activeServerLogo = BrandAssetService.activeWatermarkLogo;
      if (activeServerLogo.isNotEmpty && !AppSettingsService.isExplicitNoLogo) {
        if (_selectedLogoPath.isEmpty ||
            _selectedLogoPath.contains('default_logo') ||
            _selectedLogoPath.startsWith('assets/')) {
          setState(() {
            _selectedLogoPath = activeServerLogo;
            _isWatermarkVisible = AppSettingsService.watermarkVisible;
          });
          AppSettingsService.setWatermarkLogo(activeServerLogo);
        }
      } else {
        setState(() {
          _isWatermarkVisible = AppSettingsService.watermarkVisible;
        });
      }
    } else {
      final bool isAllowedGeneral = _selectedLogoPath == BrandAssetService.activeHiLogo ||
          _selectedLogoPath == 'assets/images/default_logo1.png' ||
          _selectedLogoPath == 'assets/images/hdl_logo_2.png' ||
          _selectedLogoPath.contains('hi_logo') ||
          _selectedLogoPath == BrandAssetService.activeTemplateLogo ||
          _selectedLogoPath == 'assets/images/mascot_2.png' ||
          _selectedLogoPath == 'assets/images/hdl_panda_2.png' ||
          _selectedLogoPath.contains('panda2') ||
          _selectedLogoPath.contains('mascot_2');
      if (!isAllowedGeneral) {
        setState(() {
          _selectedLogoPath = BrandAssetService.activeHiLogo;
        });
        AppSettingsService.setWatermarkLogo(_selectedLogoPath);
      }
    }

    if (_isResumingFromNav) {
      _pendingReinit = true;
      return;
    }
    _isResumingFromNav = true;
    try {
      if (_navigationDisposingFuture != null) {
        try {
          await _navigationDisposingFuture;
        } catch (_) {}
      }
      if (_lifecycleDisposingFuture != null) {
        try {
          await _lifecycleDisposingFuture;
        } catch (_) {}
      }
      if (!mounted || _isCoveredByRoute) return;
      if (_isInitializingCamera) {
        _pendingReinit = true;
        return;
      }

      final c = _controller;
      if (c == null || !c.value.isInitialized || c.value.hasError || !_isCameraInitialized) {
        await _initializeCamera();
      }
    } finally {
      _isResumingFromNav = false;
    }
  }

  bool _orientationPaused = false;

  // native_device_orientation 2.0.2 on iOS replies to the "pause" method call
  // with a Swift Void value, which the Flutter codec cannot encode, and the
  // app aborts (SIGABRT). On iOS, pause the Dart subscription instead.
  void _pauseOrientationSensor() {
    if (_orientationPaused) return;
    _orientationPaused = true;
    if (Platform.isIOS) {
      _orientationSubscription?.pause();
    } else {
      NativeDeviceOrientationCommunicator().pause();
    }
  }

  void _resumeOrientationSensor() {
    if (!_orientationPaused) return;
    _orientationPaused = false;
    if (Platform.isIOS) {
      _orientationSubscription?.resume();
    } else {
      NativeDeviceOrientationCommunicator().resume();
    }
  }

  Future<void> _stopCameraForNavigation() async {
    _pauseOrientationSensor();
    final oldController = _controller;
    _controller = null;
    if (mounted) {
      setState(() => _isCameraInitialized = false);
    } else {
      _isCameraInitialized = false;
    }
    if (oldController != null) {
      final Future<void> disposeTask = () async {
        try {
          oldController.removeListener(_onCameraControllerChanged);
          await oldController.dispose();
        } catch (e) {
          debugPrint('Error disposing camera for route push: $e');
        }
        await Future.delayed(const Duration(milliseconds: 120));
      }();
      _navigationDisposingFuture = disposeTask;
      try {
        await disposeTask;
      } finally {
        if (_navigationDisposingFuture == disposeTask) {
          _navigationDisposingFuture = null;
        }
      }
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused) {
      _autoRecoveryTimer?.cancel();
      _backgroundCameraDisposeTimer?.cancel();
      ScreenAwakeService.setKeepAwake(false);
      _pauseOrientationSensor();
      if (_isRecordingVideo) {
        _toggleVideoRecording();
      }
      // Immediately release hardware camera when backgrounded so Android OS never leaves a dead black surface
      final Future<void> disposeTask = _stopCameraForLifecycle();
      _lifecycleDisposingFuture = disposeTask;
      disposeTask.whenComplete(() {
        if (_lifecycleDisposingFuture == disposeTask) {
          _lifecycleDisposingFuture = null;
        }
      });
    } else if (state == AppLifecycleState.resumed) {
      _backgroundCameraDisposeTimer?.cancel();
      _autoRecoveryTimer?.cancel();
      _autoRecoveryAttempts = 0;
      final bool isCurrentRoute = mounted && (ModalRoute.of(context)?.isCurrent ?? true);
      if (isCurrentRoute) {
        _isCoveredByRoute = false;
      }
      _resumeOrientationSensor();
      if (!_isCoveredByRoute) {
        ScreenAwakeService.setKeepAwake(true);
        _handleAppResumed();
      }
    }
  }

  Future<void> _handleAppResumed() async {
    _autoRecoveryAttempts = 0;
    // Await any pending disposal before attempting to re-initialize
    if (_navigationDisposingFuture != null) {
      try {
        await _navigationDisposingFuture;
      } catch (_) {}
    }
    if (_lifecycleDisposingFuture != null) {
      try {
        await _lifecycleDisposingFuture;
      } catch (_) {}
      _lifecycleDisposingFuture = null;
    }
    if (!mounted || _isCoveredByRoute) return;

    // Always cleanly re-initialize camera when coming back from background
    // to guarantee preview surface and pictureImageReader are 100% active on Android Camera2
    await _initializeCamera();
  }

  Future<void> _stopCameraForLifecycle() async {
    final oldController = _controller;
    _controller = null;
    if (mounted) {
      setState(() => _isCameraInitialized = false);
    } else {
      _isCameraInitialized = false;
    }
    if (oldController != null) {
      try {
        oldController.removeListener(_onCameraControllerChanged);
        await oldController.dispose();
      } catch (e) {
        debugPrint('Error disposing camera for lifecycle pause: $e');
      }
      await Future.delayed(const Duration(milliseconds: 100));
    }
  }

  void _onCameraControllerChanged() {
    if (!mounted) return;
    if (_controller?.value.hasError == true) {
      final err = _controller?.value.errorDescription;
      debugPrint('CameraController native error detected: $err');
      try {
        _controller?.removeListener(_onCameraControllerChanged);
      } catch (_) {}
      _safeRecoverCamera();
    }
  }

  void _scheduleAutoRecovery() {
    if (!mounted || _isCoveredByRoute || _isCameraInitialized || _autoRecoveryAttempts >= 3) {
      return;
    }
    _autoRecoveryTimer?.cancel();
    _autoRecoveryAttempts++;
    final int delayMs = 350 * _autoRecoveryAttempts;
    _autoRecoveryTimer = Timer(Duration(milliseconds: delayMs), () {
      if (!mounted || _isCoveredByRoute || _isCameraInitialized) return;
      _initializeCamera();
    });
  }

  Future<void> _initializeCamera() async {
    if (_isCoveredByRoute) return;
    if (_isInitializingCamera) {
      _pendingReinit = true;
      return;
    }
    _isInitializingCamera = true;
    try {
      if (_navigationDisposingFuture != null) {
        try {
          await _navigationDisposingFuture;
        } catch (_) {}
        _navigationDisposingFuture = null;
      }
      if (_lifecycleDisposingFuture != null) {
        try {
          await _lifecycleDisposingFuture;
        } catch (_) {}
        _lifecycleDisposingFuture = null;
      }
      if (!mounted || _isCoveredByRoute) return;
      if (_cameras.isEmpty) {
        _cameras = await availableCameras();
      }
      if (_cameras.isNotEmpty) {
        final backCameras = _cameras.where((c) => c.lensDirection == CameraLensDirection.back).toList();
        final frontCameras = _cameras.where((c) => c.lensDirection == CameraLensDirection.front).toList();

        _primaryBackCamera = backCameras.isNotEmpty ? backCameras[0] : null;
        _ultraWideBackCamera = null;
        _frontCamera = frontCameras.isNotEmpty ? frontCameras[0] : null;

        if (!_ultraWideInfoProbed && backCameras.isNotEmpty) {
          await _detectUltraWideLens(backCameras);
        }

        final bool preferFront = AppSettingsService.cameraLensIsFront;
        final CameraDescription preferredCamera = preferFront
            ? (_frontCamera ?? _primaryBackCamera ?? _cameras.first)
            : (_primaryBackCamera ?? _frontCamera ?? _cameras.first);
        _selectedCameraIndex = _cameras.indexOf(preferredCamera);
        if (_selectedCameraIndex < 0 || _selectedCameraIndex >= _cameras.length) {
          _selectedCameraIndex = 0;
        }
        await _onNewCameraSelected(
          _cameras[_selectedCameraIndex],
          initialZoom: !preferFront ? AppSettingsService.cameraZoom : null,
        );
      } else {
        if (mounted) setState(() => _isCameraInitialized = false);
      }
    } catch (e) {
      debugPrint('Error initializing camera: $e');
      if (mounted) {
        setState(() => _isCameraInitialized = false);
        _scheduleAutoRecovery();
      }
    } finally {
      _isInitializingCamera = false;
      if (_pendingReinit && mounted && !_isCoveredByRoute) {
        _pendingReinit = false;
        _initializeCamera();
      } else if (mounted && !_isCoveredByRoute && !_isCameraInitialized && !_isRecovering) {
        _scheduleAutoRecovery();
      }
    }
  }

  Future<void> _detectUltraWideLens(List<CameraDescription> backCameras) async {
    _ultraWideInfoProbed = true;
    try {
      final info = await _deviceChannel.invokeMapMethod<String, dynamic>('getUltraWideInfo');
      if (info == null) return;

      final bool hasLogical = info['hasLogicalZoomOut'] == true;
      final double minRatio = (info['minZoomRatio'] as num?)?.toDouble() ?? 1.0;
      final String primaryId = (info['primaryCameraId'] as String?) ?? '';
      final String ultraWideId = (info['ultraWideCameraId'] as String?) ?? '';
      final double factor = (info['ultraWideZoomFactor'] as num?)?.toDouble() ?? 1.0;

      if (primaryId.isNotEmpty) {
        final primaryMatch = backCameras.where((c) => c.name == primaryId);
        if (primaryMatch.isNotEmpty) {
          _primaryBackCamera = primaryMatch.first;
        }
      }

      CameraDescription? matchedUltra;
      if (ultraWideId.isNotEmpty) {
        final ultraMatch = backCameras.where((c) => c.name == ultraWideId);
        if (ultraMatch.isNotEmpty && ultraMatch.first != _primaryBackCamera) {
          matchedUltra = ultraMatch.first;
        }
      }

      if (hasLogical && minRatio < 0.95) {
        _hasLogicalZoomOut = true;
        _hasSeparateUltraWideLens = false;
        _ultraWideBackCamera = null;
        _ultraWideZoomFactor = double.parse(minRatio.clamp(0.5, 0.7).toStringAsFixed(1));
        _backMinZoom = _ultraWideZoomFactor;
      } else if (matchedUltra != null) {
        _hasLogicalZoomOut = false;
        _hasSeparateUltraWideLens = true;
        _ultraWideBackCamera = matchedUltra;
        _ultraWideZoomFactor = double.parse(factor.clamp(0.5, 0.7).toStringAsFixed(1));
        _backMinZoom = _ultraWideZoomFactor;
      } else {
        _hasLogicalZoomOut = false;
        _hasSeparateUltraWideLens = false;
        _ultraWideBackCamera = null;
        _backMinZoom = 1.0;
      }
      debugPrint(
        'UltraWide probe: logical=$_hasLogicalZoomOut separate=$_hasSeparateUltraWideLens factor=$_ultraWideZoomFactor backMin=$_backMinZoom ultraId=$ultraWideId',
      );
    } on MissingPluginException {
      // Non-mobile platform — ignore.
    } catch (e) {
      debugPrint('Error probing ultra-wide lens: $e');
    }
  }

  Future<void> _safeRecoverCamera() async {
    if (_isRecovering || !mounted || _isCoveredByRoute) return;
    _isRecovering = true;
    try {
      debugPrint('Triggering safe camera recovery after HAL congestion...');
      try {
        _controller?.removeListener(_onCameraControllerChanged);
        await _controller?.dispose();
      } catch (_) {}
      _controller = null;
      if (mounted) setState(() => _isCameraInitialized = false);

      // Give Android cameraserver daemon 400ms to completely release hardware pipeline
      await Future.delayed(const Duration(milliseconds: 400));
      if (!mounted || _isCoveredByRoute) return;

      _cameras = await availableCameras();
      if (_cameras.isEmpty) return;

      if (_selectedCameraIndex >= _cameras.length) {
        _selectedCameraIndex = 0;
      }
      final target = _cameras[_selectedCameraIndex];

      CameraController? recovered;
      for (final preset in [ResolutionPreset.medium, ResolutionPreset.high]) {
        try {
          final candidate = CameraController(
            target,
            preset,
            enableAudio: false,
          );
          await candidate.initialize();
          recovered = candidate;
          break;
        } catch (e) {
          debugPrint('Recovery preset $preset failed: $e');
        }
      }

      if (recovered != null && mounted) {
        await _applyFlashMode(recovered);
        _autoRecoveryAttempts = 0;
        _controller = recovered;
        _controller!.addListener(_onCameraControllerChanged);
        setState(() => _isCameraInitialized = true);
      } else {
        _selectedCameraIndex = 0;
        final fallback = CameraController(_cameras[0], ResolutionPreset.medium, enableAudio: false);
        await fallback.initialize();
        if (mounted) {
          await _applyFlashMode(fallback);
          _autoRecoveryAttempts = 0;
          _controller = fallback;
          _controller!.addListener(_onCameraControllerChanged);
          setState(() => _isCameraInitialized = true);
        } else {
          await fallback.dispose();
        }
      }
    } catch (e) {
      debugPrint('All recovery attempts exhausted: $e');
    } finally {
      _isRecovering = false;
      _isSwitchingLens = false;
    }
  }

  Future<void> _onNewCameraSelected(CameraDescription cameraDescription, {double? initialZoom}) async {
    final oldController = _controller;
    _controller = null;
    if (mounted) {
      setState(() => _isCameraInitialized = false);
    }
    if (oldController != null) {
      try {
        oldController.removeListener(_onCameraControllerChanged);
        await oldController.dispose();
      } catch (_) {}
      // Vital grace period for Android Camera2 HAL to finish tearing down SurfaceTexture and capture session
      await Future.delayed(const Duration(milliseconds: 200));
    }

    final bool isBackLens = cameraDescription.lensDirection == CameraLensDirection.back;

    CameraController? cameraController;
    // Prefer ResolutionPreset.high (1080p) first for lightning fast allocation and 100% Android compatibility
    final presets = [ResolutionPreset.high, ResolutionPreset.medium, ResolutionPreset.veryHigh];

    bool initialized = false;
    for (final preset in presets) {
      for (int attempt = 0; attempt < 2; attempt++) {
        CameraController? candidate;
        try {
          candidate = CameraController(
            cameraDescription,
            preset,
            enableAudio: _selectedMode == 'VIDEO',
          );
          await candidate.initialize();
          cameraController = candidate;
          initialized = true;
          break;
        } catch (presetErr) {
          debugPrint('Preset $preset attempt $attempt failed on ${cameraDescription.lensDirection}: $presetErr');
          if (candidate != null) {
            try {
              await candidate.dispose();
            } catch (_) {}
          }
          if (attempt < 1) {
            await Future.delayed(Duration(milliseconds: 150 * (attempt + 1)));
          }
        }
      }
      if (initialized) break;
    }

    if (!initialized || cameraController == null) {
      debugPrint('Failed to initialize any camera preset on ${cameraDescription.lensDirection}, triggering safe auto-recovery...');
      if (mounted) setState(() => _isCameraInitialized = false);
      Future.delayed(const Duration(milliseconds: 300), () {
        if (mounted) _safeRecoverCamera();
      });
      return;
    }

    try {
      try {
        if (isBackLens) {
          await cameraController.setFlashMode(_flashMode);
        } else {
          await cameraController.setFlashMode(FlashMode.off);
        }
      } catch (_) {}

      try {
        double minZ = 1.0;
        double maxZ = 4.0;
        try {
          minZ = await cameraController.getMinZoomLevel();
        } catch (_) {}
        try {
          maxZ = await cameraController.getMaxZoomLevel();
        } catch (_) {}

        if (isBackLens) {
          if (!_zoomProbed) {
            if (minZ < 0.95) {
              minZ = double.parse(minZ.clamp(0.5, 0.9).toStringAsFixed(1));
              _hasLogicalZoomOut = true;
              _ultraWideZoomFactor = minZ <= 0.55 ? 0.5 : minZ;
              _backMinZoom = _ultraWideZoomFactor;
            } else if (_hasLogicalZoomOut && _ultraWideZoomFactor < 0.95) {
              try {
                await cameraController.setZoomLevel(_ultraWideZoomFactor);
                await cameraController.setZoomLevel(1.0);
                _backMinZoom = _ultraWideZoomFactor;
              } catch (_) {
                _hasLogicalZoomOut = false;
                _backMinZoom = _hasSeparateUltraWideLens ? _ultraWideZoomFactor : 1.0;
              }
            } else if (_hasSeparateUltraWideLens && _ultraWideBackCamera != null) {
              _backMinZoom = _ultraWideZoomFactor;
            } else {
              for (final candidate in [0.5, 0.6, 0.7]) {
                try {
                  await cameraController.setZoomLevel(candidate);
                  await cameraController.setZoomLevel(1.0);
                  _hasLogicalZoomOut = true;
                  _ultraWideZoomFactor = candidate;
                  _backMinZoom = candidate;
                  break;
                } catch (_) {}
              }
            }

            _backMaxZoom = maxZ > 10.0 ? 10.0 : (maxZ < 1.0 ? 4.0 : maxZ);
            _zoomProbed = true;
          }

          _minZoom = _backMinZoom;
          _maxZoom = _backMaxZoom;
        } else {
          _minZoom = 1.0;
          _maxZoom = maxZ > 10.0 ? 10.0 : (maxZ < 1.0 ? 4.0 : maxZ);
        }

        final bool isUltraWideLens = isBackLens && _ultraWideBackCamera != null && cameraDescription == _ultraWideBackCamera;
        if (!isBackLens) {
          _currentZoom = 1.0;
        } else if (isUltraWideLens) {
          _currentZoom = _ultraWideZoomFactor;
        } else if (initialZoom != null) {
          _currentZoom = initialZoom.clamp(_minZoom, _maxZoom);
        } else if (_currentZoom < _minZoom || _currentZoom > _maxZoom) {
          _currentZoom = 1.0.clamp(_minZoom, _maxZoom);
        }

        _updateWheelZooms();

        try {
          if (isUltraWideLens) {
            await cameraController.setZoomLevel(1.0);
          } else {
            await cameraController.setZoomLevel(_currentZoom);
          }
        } catch (_) {}
      } catch (e) {
        debugPrint('Error setting up zoom: $e');
      }

      try {
        _minExposure = await cameraController.getMinExposureOffset();
        _maxExposure = await cameraController.getMaxExposureOffset();
        final double defaultExposure = AppSettingsService.cameraExposure.clamp(_minExposure, _maxExposure);
        _currentExposure = defaultExposure;
        await cameraController.setExposureOffset(defaultExposure);
      } catch (_) {}

      try {
        await cameraController.setFocusMode(FocusMode.auto);
      } catch (_) {}
      try {
        await cameraController.setExposureMode(ExposureMode.auto);
      } catch (_) {}

      // Always re-assert selected flash mode after focus/exposure/zoom setup
      await _applyFlashMode(cameraController);

      cameraController.addListener(_onCameraControllerChanged);

      if (mounted && !_isCoveredByRoute) {
        _autoRecoveryAttempts = 0;
        setState(() {
          _controller = cameraController;
          _isCameraInitialized = true;
        });
      } else {
        try {
          cameraController.removeListener(_onCameraControllerChanged);
          await cameraController.dispose();
        } catch (_) {}
      }
    } catch (e) {
      debugPrint('Camera configuration error: $e');
      try {
        await cameraController.dispose();
      } catch (_) {}
      if (mounted) {
        setState(() => _isCameraInitialized = false);
      }
    }
  }

  Future<void> _fetchLocation({bool silent = false, bool forceRegeocode = false}) async {
    try {
      final location = await LocationService.getCurrentLocation(forceRegeocode: forceRegeocode);
      if (mounted) {
        setState(() {
          _currentLocation = location;
        });
      }
    } catch (e) {
      debugPrint('Error fetching location: $e');
    }
  }

  Future<void> _loadLatestPhotoInfo() async {
    final photos = await PhotoStorageService.loadPhotos();
    if (mounted) {
      final DateTime now = DateTime.now();
      final todayPhotos = photos.where((p) =>
        p.dateTaken.year == now.year &&
        p.dateTaken.month == now.month &&
        p.dateTaken.day == now.day
      ).toList();

      setState(() {
        _photoCount = todayPhotos.length;
        if (photos.isNotEmpty) {
          _lastPhotoFile = File(photos.first.thumbnailPath);
        } else {
          _lastPhotoFile = null;
        }
      });
    }
  }

  void _triggerCaptureAnimation(File file) {
    if (!mounted) return;
    setState(() {
      _showShutterFlash = true;
      _flyingPhotoFile = file;
      _flyAnimKey++;
    });

    // Fade out white shutter flash after 120ms
    Timer(const Duration(milliseconds: 120), () {
      if (mounted) {
        setState(() {
          _showShutterFlash = false;
        });
      }
    });

    // Reset flying thumbnail after 550ms animation completes
    Timer(const Duration(milliseconds: 550), () {
      if (mounted) {
        setState(() {
          _flyingPhotoFile = null;
        });
        _loadLatestPhotoInfo();
      }
    });
  }

  
  
  void _showLogoSettingsModal() {
    final String activeLogoPath = _selectedLogoPath;
    final String activeKey = AppSettingsService.getLogoKey(activeLogoPath);
    final String logoDisplayName = activeKey == 'standard'
        ? 'camera.logo_standard'.trSafe()
        : (activeKey == 'hi'
            ? 'camera.logo_hi'.trSafe()
            : (activeKey == 'panda1'
                ? 'camera.logo_panda'.trSafe()
                : 'camera.logo_panda2'.trSafe()));

    double tempScale = AppSettingsService.getLogoScaleFor(activeLogoPath);
    double tempOffsetX = AppSettingsService.getLogoOffsetXFor(activeLogoPath);
    double tempOffsetY = AppSettingsService.getLogoOffsetYFor(activeLogoPath);

    final Color surfaceColor = AppTheme.getSurfaceColor(context);
    final Color textPri = AppTheme.getTextPrimary(context);
    final Color textSec = AppTheme.getTextSecondary(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  top: 16,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.withOpacity(0.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryRed.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.tune_rounded, color: AppTheme.primaryRed, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'camera.adjust_logo_title'.trSafe(),
                                  style: GoogleFonts.outfit(
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    color: textPri,
                                  ),
                                ),
                                Text(
                                  logoDisplayName,
                                  style: GoogleFonts.inter(
                                    fontSize: 12,
                                    color: AppTheme.primaryRed,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            color: textSec,
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Control 1: Ukuran Logo (Scale 50% - 200%)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.withOpacity(0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.photo_size_select_large_rounded, size: 20, color: AppTheme.primaryRed),
                                    const SizedBox(width: 8),
                                    Text(
                                      'camera.settings_size'.trSafe(),
                                      style: GoogleFonts.outfit(color: textPri, fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryRed.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${(tempScale * 100).toInt()}%',
                                    style: GoogleFonts.outfit(color: AppTheme.primaryRed, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline_rounded, size: 22),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempScale - 0.05).clamp(0.5, 2.0);
                                    setModalState(() => tempScale = newVal);
                                    AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: newVal, offsetX: tempOffsetX, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryRed,
                                      inactiveTrackColor: Colors.grey.withOpacity(0.3),
                                      thumbColor: AppTheme.primaryRed,
                                      overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                    ),
                                    child: Slider(
                                      value: tempScale,
                                      min: 0.5,
                                      max: 2.0,
                                      divisions: 30,
                                      onChanged: (val) {
                                        setModalState(() => tempScale = val);
                                        AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: val, offsetX: tempOffsetX, offsetY: tempOffsetY);
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline_rounded, size: 22),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempScale + 0.05).clamp(0.5, 2.0);
                                    setModalState(() => tempScale = newVal);
                                    AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: newVal, offsetX: tempOffsetX, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Control 2: Geser Kiri / Kanan (Horizontal -50px to +50px)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.withOpacity(0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.swap_horiz_rounded, size: 20, color: AppTheme.primaryRed),
                                    const SizedBox(width: 8),
                                    Text(
                                      'camera.settings_horizontal'.trSafe(),
                                      style: GoogleFonts.outfit(color: textPri, fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryRed.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${tempOffsetX > 0 ? '+' : ''}${tempOffsetX.toInt()} px',
                                    style: GoogleFonts.outfit(color: AppTheme.primaryRed, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_left_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetX - 2).clamp(-60.0, 60.0);
                                    setModalState(() => tempOffsetX = newVal);
                                    AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: tempScale, offsetX: newVal, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryRed,
                                      inactiveTrackColor: Colors.grey.withOpacity(0.3),
                                      thumbColor: AppTheme.primaryRed,
                                      overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                    ),
                                    child: Slider(
                                      value: tempOffsetX,
                                      min: -60.0,
                                      max: 60.0,
                                      divisions: 60,
                                      onChanged: (val) {
                                        setModalState(() => tempOffsetX = val);
                                        AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: tempScale, offsetX: val, offsetY: tempOffsetY);
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.arrow_right_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetX + 2).clamp(-60.0, 60.0);
                                    setModalState(() => tempOffsetX = newVal);
                                    AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: tempScale, offsetX: newVal, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Control 3: Geser Atas / Bawah (Vertical -50px to +50px)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.withOpacity(0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.swap_vert_rounded, size: 20, color: AppTheme.primaryRed),
                                    const SizedBox(width: 8),
                                    Text(
                                      'camera.settings_vertical'.trSafe(),
                                      style: GoogleFonts.outfit(color: textPri, fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryRed.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${tempOffsetY > 0 ? '+' : ''}${tempOffsetY.toInt()} px',
                                    style: GoogleFonts.outfit(color: AppTheme.primaryRed, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_drop_up_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetY - 2).clamp(-80.0, 80.0);
                                    setModalState(() => tempOffsetY = newVal);
                                    AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: tempScale, offsetX: tempOffsetX, offsetY: newVal);
                                    setState(() {});
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryRed,
                                      inactiveTrackColor: Colors.grey.withOpacity(0.3),
                                      thumbColor: AppTheme.primaryRed,
                                      overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                    ),
                                    child: Slider(
                                      value: tempOffsetY,
                                      min: -80.0,
                                      max: 80.0,
                                      divisions: 80,
                                      onChanged: (val) {
                                        setModalState(() => tempOffsetY = val);
                                        AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: tempScale, offsetX: tempOffsetX, offsetY: val);
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.arrow_drop_down_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetY + 2).clamp(-80.0, 80.0);
                                    setModalState(() => tempOffsetY = newVal);
                                    AppSettingsService.saveLogoSettingsFor(activeLogoPath, scale: tempScale, offsetX: tempOffsetX, offsetY: newVal);
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Actions: Reset & Selesai
                      Row(
                        children: [
                          Expanded(
                            flex: 1,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                side: BorderSide(color: Colors.grey.withOpacity(0.3)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.restart_alt_rounded, size: 18),
                              label: Text('camera.reset'.trSafe(), style: GoogleFonts.outfit(fontWeight: FontWeight.w600)),
                              onPressed: () {
                                final defScale = AppSettingsService.getDefaultScaleFor(activeLogoPath);
                                final defOffX = AppSettingsService.getDefaultOffsetXFor(activeLogoPath);
                                final defOffY = AppSettingsService.getDefaultOffsetYFor(activeLogoPath);
                                setModalState(() {
                                  tempScale = defScale;
                                  tempOffsetX = defOffX;
                                  tempOffsetY = defOffY;
                                });
                                AppSettingsService.saveLogoSettingsFor(
                                  activeLogoPath,
                                  scale: defScale,
                                  offsetX: defOffX,
                                  offsetY: defOffY,
                                );
                                setState(() {});
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFE52D27), Color(0xFFB31217)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.primaryRed.withOpacity(0.35),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                                label: Text(
                                  'camera.done_save'.trSafe(),
                                  style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                onPressed: () {
                                  AppSettingsService.saveLogoSettingsFor(
                                    activeLogoPath,
                                    scale: tempScale,
                                    offsetX: tempOffsetX,
                                    offsetY: tempOffsetY,
                                  );
                                  Navigator.pop(ctx);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }

  void _showTimeSettingsModal() => _showTimeAndLocationSettingsModal();
  void _showLocationSettingsModal() => _showTimeAndLocationSettingsModal();

  void _showTimeAndLocationSettingsModal() {
    double tempScale = _currentTimeScale;
    double tempOffsetX = _currentTimeOffsetX;
    double tempOffsetY = _currentTimeOffsetY;

    final Color surfaceColor = AppTheme.getSurfaceColor(context);
    final Color textPrim = AppTheme.getTextPrimary(context);
    final Color textSec = AppTheme.getTextSecondary(context);

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (context, setModalState) {
            return SafeArea(
              child: Padding(
                padding: EdgeInsets.only(
                  left: 20,
                  right: 20,
                  top: 16,
                  bottom: MediaQuery.of(ctx).viewInsets.bottom + 16,
                ),
                child: SingleChildScrollView(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: Colors.grey.withOpacity(0.3),
                            borderRadius: BorderRadius.circular(2),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),

                      Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(8),
                            decoration: BoxDecoration(
                              color: AppTheme.primaryRed.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: const Icon(Icons.access_time_rounded, color: AppTheme.primaryRed, size: 20),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Text(
                              'camera.adjust_time_location_title'.trSafe(),
                              style: GoogleFonts.outfit(
                                fontSize: 18,
                                fontWeight: FontWeight.bold,
                                color: textPrim,
                              ),
                            ),
                          ),
                          IconButton(
                            icon: const Icon(Icons.close_rounded),
                            color: textSec,
                            onPressed: () => Navigator.pop(ctx),
                          ),
                        ],
                      ),
                      const SizedBox(height: 18),

                      // Control 1: Ukuran (Scale 50% - 200%)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.withOpacity(0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.format_size_rounded, size: 20, color: AppTheme.primaryRed),
                                    const SizedBox(width: 8),
                                    Text(
                                      'camera.settings_size'.trSafe(),
                                      style: GoogleFonts.outfit(color: textPrim, fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryRed.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${(tempScale * 100).toInt()}%',
                                    style: GoogleFonts.outfit(color: AppTheme.primaryRed, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.remove_circle_outline_rounded, size: 22),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempScale - 0.05).clamp(0.5, 2.0);
                                    setModalState(() => tempScale = newVal);
                                    AppSettingsService.saveTimeAndLocationSettings(scale: newVal, offsetX: tempOffsetX, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryRed,
                                      inactiveTrackColor: Colors.grey.withOpacity(0.3),
                                      thumbColor: AppTheme.primaryRed,
                                      overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                    ),
                                    child: Slider(
                                      value: tempScale,
                                      min: 0.5,
                                      max: 2.0,
                                      divisions: 30,
                                      onChanged: (val) {
                                        setModalState(() => tempScale = val);
                                        AppSettingsService.saveTimeAndLocationSettings(scale: val, offsetX: tempOffsetX, offsetY: tempOffsetY);
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.add_circle_outline_rounded, size: 22),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempScale + 0.05).clamp(0.5, 2.0);
                                    setModalState(() => tempScale = newVal);
                                    AppSettingsService.saveTimeAndLocationSettings(scale: newVal, offsetX: tempOffsetX, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Control 2: Geser Kiri / Kanan (Horizontal -50px to +50px)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.withOpacity(0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.swap_horiz_rounded, size: 20, color: AppTheme.primaryRed),
                                    const SizedBox(width: 8),
                                    Text(
                                      'camera.settings_horizontal'.trSafe(),
                                      style: GoogleFonts.outfit(color: textPrim, fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryRed.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${tempOffsetX > 0 ? '+' : ''}${tempOffsetX.toInt()} px',
                                    style: GoogleFonts.outfit(color: AppTheme.primaryRed, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_left_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetX - 2).clamp(-60.0, 60.0);
                                    setModalState(() => tempOffsetX = newVal);
                                    AppSettingsService.saveTimeAndLocationSettings(scale: tempScale, offsetX: newVal, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryRed,
                                      inactiveTrackColor: Colors.grey.withOpacity(0.3),
                                      thumbColor: AppTheme.primaryRed,
                                      overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                    ),
                                    child: Slider(
                                      value: tempOffsetX,
                                      min: -60.0,
                                      max: 60.0,
                                      divisions: 60,
                                      onChanged: (val) {
                                        setModalState(() => tempOffsetX = val);
                                        AppSettingsService.saveTimeAndLocationSettings(scale: tempScale, offsetX: val, offsetY: tempOffsetY);
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.arrow_right_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetX + 2).clamp(-60.0, 60.0);
                                    setModalState(() => tempOffsetX = newVal);
                                    AppSettingsService.saveTimeAndLocationSettings(scale: tempScale, offsetX: newVal, offsetY: tempOffsetY);
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 12),

                      // Control 3: Geser Atas / Bawah (Vertical -50px to +50px)
                      Container(
                        padding: const EdgeInsets.all(14),
                        decoration: BoxDecoration(
                          color: Colors.grey.withOpacity(0.06),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(color: Colors.grey.withOpacity(0.15)),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceBetween,
                              children: [
                                Row(
                                  children: [
                                    const Icon(Icons.swap_vert_rounded, size: 20, color: AppTheme.primaryRed),
                                    const SizedBox(width: 8),
                                    Text(
                                      'camera.settings_vertical'.trSafe(),
                                      style: GoogleFonts.outfit(color: textPrim, fontWeight: FontWeight.w600, fontSize: 14),
                                    ),
                                  ],
                                ),
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.primaryRed.withOpacity(0.12),
                                    borderRadius: BorderRadius.circular(8),
                                  ),
                                  child: Text(
                                    '${tempOffsetY > 0 ? '+' : ''}${tempOffsetY.toInt()} px',
                                    style: GoogleFonts.outfit(color: AppTheme.primaryRed, fontWeight: FontWeight.bold, fontSize: 13),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 6),
                            Row(
                              children: [
                                IconButton(
                                  icon: const Icon(Icons.arrow_drop_up_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetY - 2).clamp(-80.0, 80.0);
                                    setModalState(() => tempOffsetY = newVal);
                                    AppSettingsService.saveTimeAndLocationSettings(scale: tempScale, offsetX: tempOffsetX, offsetY: newVal);
                                    setState(() {});
                                  },
                                ),
                                Expanded(
                                  child: SliderTheme(
                                    data: SliderTheme.of(context).copyWith(
                                      activeTrackColor: AppTheme.primaryRed,
                                      inactiveTrackColor: Colors.grey.withOpacity(0.3),
                                      thumbColor: AppTheme.primaryRed,
                                      overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                    ),
                                    child: Slider(
                                      value: tempOffsetY,
                                      min: -80.0,
                                      max: 80.0,
                                      divisions: 80,
                                      onChanged: (val) {
                                        setModalState(() => tempOffsetY = val);
                                        AppSettingsService.saveTimeAndLocationSettings(scale: tempScale, offsetX: tempOffsetX, offsetY: val);
                                        setState(() {});
                                      },
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.arrow_drop_down_rounded, size: 28),
                                  color: textSec,
                                  onPressed: () {
                                    final newVal = (tempOffsetY + 2).clamp(-80.0, 80.0);
                                    setModalState(() => tempOffsetY = newVal);
                                    AppSettingsService.saveTimeAndLocationSettings(scale: tempScale, offsetX: tempOffsetX, offsetY: newVal);
                                    setState(() {});
                                  },
                                ),
                              ],
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(height: 20),

                      // Actions: Reset & Selesai
                      Row(
                        children: [
                          Expanded(
                            flex: 1,
                            child: OutlinedButton.icon(
                              style: OutlinedButton.styleFrom(
                                padding: const EdgeInsets.symmetric(vertical: 14),
                                side: BorderSide(color: Colors.grey.withOpacity(0.3)),
                                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                              ),
                              icon: const Icon(Icons.restart_alt_rounded, size: 18),
                              label: Text('camera.reset'.trSafe(), style: GoogleFonts.outfit(fontWeight: FontWeight.w600)),
                              onPressed: () {
                                setModalState(() {
                                  tempScale = AppSettingsService.defaultTimeScale;
                                  tempOffsetX = AppSettingsService.defaultTimeOffsetX;
                                  tempOffsetY = AppSettingsService.defaultTimeOffsetY;
                                });
                                AppSettingsService.saveTimeAndLocationSettings(
                                  scale: AppSettingsService.defaultTimeScale,
                                  offsetX: AppSettingsService.defaultTimeOffsetX,
                                  offsetY: AppSettingsService.defaultTimeOffsetY,
                                );
                                setState(() {});
                              },
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            flex: 2,
                            child: Container(
                              decoration: BoxDecoration(
                                borderRadius: BorderRadius.circular(14),
                                gradient: const LinearGradient(
                                  colors: [Color(0xFFE52D27), Color(0xFFB31217)],
                                  begin: Alignment.topLeft,
                                  end: Alignment.bottomRight,
                                ),
                                boxShadow: [
                                  BoxShadow(
                                    color: AppTheme.primaryRed.withOpacity(0.35),
                                    blurRadius: 10,
                                    offset: const Offset(0, 4),
                                  ),
                                ],
                              ),
                              child: ElevatedButton.icon(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Colors.transparent,
                                  shadowColor: Colors.transparent,
                                  padding: const EdgeInsets.symmetric(vertical: 14),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                                ),
                                icon: const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                                label: Text(
                                  'camera.done_save'.trSafe(),
                                  style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 15),
                                ),
                                onPressed: () {
                                  AppSettingsService.saveTimeAndLocationSettings(
                                    scale: tempScale,
                                    offsetX: tempOffsetX,
                                    offsetY: tempOffsetY,
                                  );
                                  Navigator.pop(ctx);
                                },
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            );
          },
        );
      },
    );
  }


  void _toggleWatermark() {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppTheme.getSurfaceColor(context),
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (modalContext, setModalState) {
            return Padding(
              padding: const EdgeInsets.all(20.0),
              child: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('camera.watermark_settings'.trSafe(), style: GoogleFonts.outfit(fontSize: 18, fontWeight: FontWeight.bold, color: AppTheme.getTextPrimary(context))),
                    const SizedBox(height: 20),
                    SwitchListTile(
                      title: Text('camera.show_watermark'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                      value: _isWatermarkVisible,
                      activeColor: AppTheme.primaryRed,
                      onChanged: (val) {
                        setState(() => _isWatermarkVisible = val);
                        setModalState(() {});
                        AppSettingsService.setWatermarkVisible(val);
                      },
                    ),
              if (_isWatermarkVisible) ...[
                ListTile(
                  leading: Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: AppTheme.primaryRed.withOpacity(0.12),
                      borderRadius: BorderRadius.circular(8),
                    ),
                    child: const Icon(Icons.tune_rounded, color: AppTheme.primaryRed, size: 22),
                  ),
                  title: Text('camera.adjust_logo_menu_title'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context), fontWeight: FontWeight.w600)),
                  subtitle: Text('camera.adjust_logo_menu_desc'.trSafe(), style: GoogleFonts.inter(color: AppTheme.getTextSecondary(context), fontSize: 11)),
                  trailing: const Icon(Icons.chevron_right_rounded),
                  onTap: () {
                    Navigator.pop(ctx);
                    _showLogoSettingsModal();
                  },
                ),
                const Divider(),
                if (!BrandAssetService.isActivated) ...[
                  // Mode GENERAL: hanya ada 2 pilihan logo (Logo HDL 2 dan Panda 2)
                  ListTile(
                    leading: Image(image: BrandAssetService.getImageProvider(BrandAssetService.activeHiLogo), width: 40),
                    title: Text('camera.logo_hi'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: (_selectedLogoPath == BrandAssetService.activeHiLogo ||
                            _selectedLogoPath == 'assets/images/default_logo1.png' ||
                            _selectedLogoPath == 'assets/images/hdl_logo_2.png' ||
                            _selectedLogoPath.contains('hi_logo'))
                        ? const Icon(Icons.check_circle, color: AppTheme.primaryRed)
                        : null,
                    onTap: () {
                      final path = BrandAssetService.activeHiLogo;
                      setState(() => _selectedLogoPath = path);
                      AppSettingsService.setWatermarkLogo(path);
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: Image(image: BrandAssetService.getImageProvider(BrandAssetService.activeTemplateLogo), width: 40),
                    title: Text('camera.logo_panda2'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: (_selectedLogoPath == BrandAssetService.activeTemplateLogo ||
                            _selectedLogoPath == 'assets/images/mascot_2.png' ||
                            _selectedLogoPath == 'assets/images/hdl_panda_2.png' ||
                            _selectedLogoPath.contains('panda2') ||
                            _selectedLogoPath.contains('mascot_2'))
                        ? const Icon(Icons.check_circle, color: AppTheme.primaryRed)
                        : null,
                    onTap: () {
                      final path = BrandAssetService.activeTemplateLogo;
                      setState(() => _selectedLogoPath = path);
                      AppSettingsService.setWatermarkLogo(path);
                      Navigator.pop(ctx);
                    },
                  ),
                ] else ...[
                  // Mode HDL-STORE: pilihan lengkap
                  ListTile(
                    leading: Container(
                      width: 40,
                      height: 40,
                      decoration: BoxDecoration(
                        color: Colors.grey.withOpacity(0.15),
                        borderRadius: BorderRadius.circular(8),
                      ),
                      child: const Icon(Icons.block_rounded, color: Colors.grey, size: 24),
                    ),
                    title: Text('camera.logo_none'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: _selectedLogoPath.isEmpty ? const Icon(Icons.check_circle, color: AppTheme.primaryRed) : null,
                    onTap: () {
                      setState(() => _selectedLogoPath = '');
                      AppSettingsService.setWatermarkLogo('');
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: Image(image: BrandAssetService.getImageProvider(BrandAssetService.activeWatermarkLogo), width: 40),
                    title: Text('camera.logo_standard'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: (_selectedLogoPath == BrandAssetService.activeWatermarkLogo ||
                            _selectedLogoPath == 'assets/images/hdl_logo_1.png' ||
                            _selectedLogoPath.contains('hdl_logo_1'))
                        ? const Icon(Icons.check_circle, color: AppTheme.primaryRed)
                        : null,
                    onTap: () {
                      final path = BrandAssetService.activeWatermarkLogo;
                      setState(() => _selectedLogoPath = path);
                      AppSettingsService.setWatermarkLogo(path);
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: Image(image: BrandAssetService.getImageProvider(BrandAssetService.activeHiLogo), width: 40),
                    title: Text('camera.logo_hi'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: (_selectedLogoPath == BrandAssetService.activeHiLogo ||
                            _selectedLogoPath == 'assets/images/default_logo1.png' ||
                            _selectedLogoPath == 'assets/images/hdl_logo_2.png' ||
                            _selectedLogoPath.contains('hi_logo'))
                        ? const Icon(Icons.check_circle, color: AppTheme.primaryRed)
                        : null,
                    onTap: () {
                      final path = BrandAssetService.activeHiLogo;
                      setState(() => _selectedLogoPath = path);
                      AppSettingsService.setWatermarkLogo(path);
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: Image(image: BrandAssetService.getImageProvider(BrandAssetService.activeCollageLogo), width: 40),
                    title: Text('camera.logo_panda'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: (_selectedLogoPath == BrandAssetService.activeCollageLogo ||
                            _selectedLogoPath == 'assets/images/mascot_1.png' ||
                            _selectedLogoPath == 'assets/images/hdl_panda_1.png' ||
                            _selectedLogoPath.contains('panda1') ||
                            _selectedLogoPath.contains('mascot_1'))
                        ? const Icon(Icons.check_circle, color: AppTheme.primaryRed)
                        : null,
                    onTap: () {
                      final path = BrandAssetService.activeCollageLogo;
                      setState(() => _selectedLogoPath = path);
                      AppSettingsService.setWatermarkLogo(path);
                      Navigator.pop(ctx);
                    },
                  ),
                  ListTile(
                    leading: Image(image: BrandAssetService.getImageProvider(BrandAssetService.activeTemplateLogo), width: 40),
                    title: Text('camera.logo_panda2'.trSafe(), style: GoogleFonts.outfit(color: AppTheme.getTextPrimary(context))),
                    trailing: (_selectedLogoPath == BrandAssetService.activeTemplateLogo ||
                            _selectedLogoPath == 'assets/images/mascot_2.png' ||
                            _selectedLogoPath == 'assets/images/hdl_panda_2.png' ||
                            _selectedLogoPath.contains('panda2') ||
                            _selectedLogoPath.contains('mascot_2'))
                        ? const Icon(Icons.check_circle, color: AppTheme.primaryRed)
                        : null,
                    onTap: () {
                      final path = BrandAssetService.activeTemplateLogo;
                      setState(() => _selectedLogoPath = path);
                      AppSettingsService.setWatermarkLogo(path);
                      Navigator.pop(ctx);
                    },
                  ),
                ],
              ],
              const Divider(),
              ListTile(
                leading: Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: AppTheme.primaryRed.withOpacity(0.12),
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: const Icon(Icons.tune_rounded, color: AppTheme.primaryRed, size: 22),
                ),
                title: Text(
                  BrandAssetService.isActivated ? 'camera.mode_store_active'.trSafe() : 'camera.mode_general_neutral'.trSafe(),
                  style: GoogleFonts.outfit(
                    color: AppTheme.getTextPrimary(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
                subtitle: Text(
                  BrandAssetService.isActivated
                      ? 'camera.tap_switch_general'.trSafe()
                      : 'camera.tap_activate_hdl'.trSafe(),
                  style: GoogleFonts.outfit(color: Colors.grey, fontSize: 12),
                ),
                trailing: const Icon(Icons.arrow_forward_ios_rounded, size: 16, color: Colors.grey),
                onTap: () {
                  Navigator.pop(ctx);
                  Navigator.of(context).push(
                    MaterialPageRoute(builder: (_) => const StoreActivationScreen(fromSettings: true)),
                  ).then((_) {
                    if (mounted) {
                      setState(() {
                        _selectedLogoPath = BrandAssetService.isActivated
                            ? AppSettingsService.watermarkLogo
                            : BrandAssetService.activeHiLogo;
                        _isWatermarkVisible = AppSettingsService.watermarkVisible;
                      });
                      _resumeCameraAfterNavigation();
                    }
                  });
                },
              ),
            ],
            ),
          ),
        );
          },
        );
      },
    );
  }

  void _showLogoPickerModal() {
    _toggleWatermark();
  }

  Future<void> _applyFlashMode(CameraController controller) async {
    if (!controller.value.isInitialized) return;
    final bool isBackLens = controller.description.lensDirection == CameraLensDirection.back;
    final FlashMode targetMode = isBackLens ? _flashMode : FlashMode.off;
    try {
      await controller.setFlashMode(targetMode);
    } catch (e) {
      debugPrint('Failed to apply flash mode $targetMode: $e');
      if (targetMode != FlashMode.off) {
        try {
          await controller.setFlashMode(FlashMode.off);
        } catch (_) {}
      }
    }
  }

  Future<void> _toggleFlash() async {
    if (_controller == null || !_controller!.value.isInitialized) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('camera.flash_not_ready'.trSafe(), style: GoogleFonts.outfit(color: Colors.white)),
          duration: const Duration(seconds: 1),
          backgroundColor: Colors.black87,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final bool isFrontCamera = _controller?.description.lensDirection == CameraLensDirection.front;
    if (isFrontCamera) {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('camera.flash_front_unavailable'.trSafe(), style: GoogleFonts.outfit(color: Colors.white)),
          duration: const Duration(seconds: 1),
          backgroundColor: Colors.black87,
          behavior: SnackBarBehavior.floating,
        ),
      );
      return;
    }

    final modes = [FlashMode.off, FlashMode.auto, FlashMode.always, FlashMode.torch];
    final currentIndex = modes.indexOf(_flashMode);

    for (int step = 1; step <= modes.length; step++) {
      final nextCandidate = modes[(currentIndex + step) % modes.length];
      try {
        await _controller!.setFlashMode(nextCandidate);
        AppSettingsService.setCameraFlashMode(_flashModeToString(nextCandidate));
        if (mounted) {
          setState(() => _flashMode = nextCandidate);
        }
        return;
      } catch (e) {
        debugPrint('Flash mode $nextCandidate not supported: $e');
      }
    }

    try {
      await _controller!.setFlashMode(FlashMode.off);
      AppSettingsService.setCameraFlashMode('off');
      if (mounted) setState(() => _flashMode = FlashMode.off);
    } catch (_) {}
  }

  Future<void> _toggleVideoRecording() async {
    if (_controller == null || !_controller!.value.isInitialized) return;

    if (_isRecordingVideo) {
      await _stopVideoRecording();
    } else {
      await _startVideoRecording();
    }
  }

  Future<void> _startVideoRecording() async {
    if (_controller == null || !_isCameraInitialized || !_controller!.value.isInitialized) {
      await _initializeCamera();
      if (_controller == null || !_isCameraInitialized || !_controller!.value.isInitialized) return;
    }
    if (_controller!.value.isRecordingVideo) return;

    try {
      await _applyFlashMode(_controller!);
      await _controller!.prepareForVideoRecording();
      await _controller!.startVideoRecording();
      if (_flashMode == FlashMode.torch && _controller != null && _controller!.value.isInitialized) {
        await _applyFlashMode(_controller!);
      }
      _videoRecordSeconds = 0;
      _videoTimer?.cancel();
      _videoTimer = Timer.periodic(const Duration(seconds: 1), (timer) {
        if (mounted) {
          setState(() {
            _videoRecordSeconds++;
          });
        }
      });
      setState(() {
        _isRecordingVideo = true;
      });
    } on CameraException catch (e) {
      debugPrint('Error starting video recording: $e');
      // If native camera session/ImageReader was invalidated, cleanly re-initialize
      await _initializeCamera();
      if (mounted) {
        AppTheme.showCustomAlert(
          context,
          message: '${'camera.recording_failed'.trSafe()}: ${e.description ?? e.code}',
          icon: Icons.error_outline_rounded,
          duration: const Duration(seconds: 3),
        );
      }
    }
  }

  Future<void> _stopVideoRecording() async {
    if (_controller == null || !_controller!.value.isRecordingVideo) return;

    final String locStr = _currentLocation.address;

    _videoTimer?.cancel();

    try {
      final XFile rawVideoXFile = await _controller!.stopVideoRecording();
      setState(() {
        _isRecordingVideo = false;
        _videoRecordSeconds = 0;
      });

      if (_controller != null && _controller!.value.isInitialized) {
        await _applyFlashMode(_controller!);
      }

      final File rawVideoFile = File(rawVideoXFile.path);

      // Instant thumbnail extraction for immediate gallery box preview
      String? initialThumb;
      try {
        initialThumb = await VideoWatermarkService.getVideoThumbnail(rawVideoFile.path);
      } catch (_) {}
      final String previewPath = initialThumb ?? rawVideoFile.path;

      if (mounted) {
        setState(() {
          _lastPhotoFile = File(previewPath);
          _photoCount++;
        });
        _triggerCaptureAnimation(File(previewPath));
      }

      final bool isLandscape = _nativeOrientation == NativeDeviceOrientation.landscapeLeft ||
          _nativeOrientation == NativeDeviceOrientation.landscapeRight;
      final double effectiveRatio = isLandscape ? (1.0 / _aspectRatioValue) : _aspectRatioValue;
      final bool isFrontCamera = _controller?.description.lensDirection == CameraLensDirection.front;

      if (widget.isPickerMode) {
        final File? savedVideo = await VideoWatermarkService.applyWatermarkAndSave(
          inputVideoFile: rawVideoFile,
          locationText: locStr,
          targetAspectRatio: effectiveRatio,
          viewfinderWidth: 390.0,
          logoAssetPath: _selectedLogoPath,
          isWatermarkVisible: _isWatermarkVisible,
          saveToPublicGallery: true,
          orientationDegrees: _deviceDegrees,
          isFrontCamera: isFrontCamera,
        );
        if (mounted && savedVideo != null && savedVideo.existsSync()) {
          Navigator.pop(context, [
            WatermarkedPhoto(
              id: savedVideo.path,
              path: savedVideo.path,
              dateTaken: DateTime.now(),
              locationText: locStr,
              branchName: 'HDL-CAM Official',
              fileSize: savedVideo.lengthSync(),
            )
          ]);
        }
      } else {
        // Enqueue to background watermark queue instantly without blocking UI
        WatermarkQueueService.enqueueVideo(
          rawVideoFile: rawVideoFile,
          thumbnailPath: previewPath,
          locationText: locStr,
          targetAspectRatio: effectiveRatio,
          viewfinderWidth: 390.0,
          logoAssetPath: _selectedLogoPath,
          isWatermarkVisible: _isWatermarkVisible,
          orientationDegrees: _deviceDegrees,
          isFrontCamera: isFrontCamera,
        );
      }
    } on CameraException catch (e) {
      debugPrint('Error stopping video recording: $e');
    } catch (e) {
      debugPrint('Error processing video watermark: $e');
    }
  }

  Future<void> _switchCamera() async {
    if (_isSwitchingLens || _isSwitchCoolingDown || _isCapturing || _isRecordingVideo) return;
    _isSwitchingLens = true;

    try {
      if (_cameras.isEmpty || _frontCamera == null) {
        try {
          _cameras = await availableCameras();
          final fCams = _cameras.where((c) => c.lensDirection == CameraLensDirection.front).toList();
          final bCams = _cameras.where((c) => c.lensDirection == CameraLensDirection.back).toList();
          if (fCams.isNotEmpty) _frontCamera = fCams.first;
          if (bCams.isNotEmpty) _primaryBackCamera = bCams.first;
        } catch (_) {}
      }

      final currentDesc = _controller?.description;
      final frontCameras = _cameras.where((c) => c.lensDirection == CameraLensDirection.front).toList();
      final backCameras = _cameras.where((c) => c.lensDirection == CameraLensDirection.back).toList();

      final bool isCurrentlyBack = currentDesc == null || currentDesc.lensDirection == CameraLensDirection.back;
      CameraDescription? target;

      if (isCurrentlyBack) {
        target = _frontCamera ?? (frontCameras.isNotEmpty ? frontCameras.first : null);
      } else {
        target = _primaryBackCamera ?? (backCameras.isNotEmpty ? backCameras.first : null);
      }

      if (target == null) {
        final remaining = _cameras.where((c) => c != currentDesc).toList();
        if (remaining.isNotEmpty) {
          target = remaining.first;
        }
      }

      if (target != null) {
        _selectedCameraIndex = _cameras.indexOf(target);
        AppSettingsService.setCameraLensIsFront(target.lensDirection == CameraLensDirection.front);
        await _onNewCameraSelected(target);
      }
    } catch (e) {
      debugPrint('Error switching camera: $e');
    } finally {
      _isSwitchingLens = false;
      _isSwitchCoolingDown = true;
      Future.delayed(const Duration(milliseconds: 350), () {
        _isSwitchCoolingDown = false;
      });
    }
  }

  Future<void> _takePicture() async {
    final controller = _controller;
    if (controller == null || !controller.value.isInitialized || controller.value.isTakingPicture || _isCapturing) {
      return;
    }

    final bool isLandscape = _nativeOrientation == NativeDeviceOrientation.landscapeLeft ||
        _nativeOrientation == NativeDeviceOrientation.landscapeRight;
    final double targetRatio = isLandscape ? (1.0 / _aspectRatioValue) : _aspectRatioValue;
    final LocationInfo locInfo = _currentLocation;
    final bool applyWm = _isWatermarkVisible;
    final String logoPath = _selectedLogoPath;
    final filterMatrix = _getColorMatrixList(_activeFilter);
    final bool isFrontCamera = controller.description.lensDirection == CameraLensDirection.front;

    _isCapturing = true;

    XFile? rawPhoto;
    try {
      await _applyFlashMode(controller);
      rawPhoto = await controller.takePicture();
    } catch (e) {
      debugPrint('Error taking picture on primary attempt: $e');
      final errStr = e.toString().toLowerCase();
      // Handle known native Camera2 ImageReader null or session failure by auto-recovering
      if (errStr.contains('imagereader') || errStr.contains('null object reference') || errStr.contains('error')) {
        debugPrint('Attempting auto-recovery for Camera2 ImageReader...');
        try {
          await _safeRecoverCamera();
          final activeController = _controller;
          if (activeController != null && activeController.value.isInitialized && !activeController.value.isTakingPicture) {
            await _applyFlashMode(activeController);
            rawPhoto = await activeController.takePicture();
          }
        } catch (retryErr) {
          debugPrint('Retry capture after auto-recovery also failed: $retryErr');
        }
      }
    } finally {
      _isCapturing = false;
      final activeController = _controller;
      if (activeController != null &&
          activeController.value.isInitialized &&
          activeController.description.lensDirection == CameraLensDirection.back) {
        // Re-apply flash mode after capture so torch stays ON (some Camera2 HALs reset torch after still capture)
        if (_flashMode == FlashMode.torch) {
          await _applyFlashMode(activeController);
          Future.delayed(const Duration(milliseconds: 180), () {
            final c = _controller;
            if (mounted &&
                !_isCoveredByRoute &&
                !_isCapturing &&
                !_isRecordingVideo &&
                _flashMode == FlashMode.torch &&
                c != null &&
                c.value.isInitialized &&
                c.description.lensDirection == CameraLensDirection.back) {
              _applyFlashMode(c);
            }
          });
        }
      }
    }

    if (rawPhoto == null) {
      if (mounted) {
        AppTheme.showCustomAlert(
          context,
          message: 'camera.capture_failed'.trSafe(),
          icon: Icons.error_outline_rounded,
          duration: const Duration(seconds: 3),
        );
      }
      return;
    }

    final File rawFile = File(rawPhoto.path);
    final Uint8List? annotationOverlayBytes = (_annotationKey.currentState?.hasAnnotations == true)
        ? await _annotationKey.currentState!.captureOverlayPng()
        : null;

    // Instantly release shutter button state & trigger fly animation into gallery icon
    if (mounted) {
      setState(() {
        _lastPhotoFile = rawFile;
        _photoCount++;
      });
      _triggerCaptureAnimation(rawFile);
    }

    if (widget.isPickerMode) {
      File? savedPhoto;
      if (applyWm || isFrontCamera || filterMatrix != null || _deviceDegrees != 0 || annotationOverlayBytes != null) {
        savedPhoto = await WatermarkService.applyWatermarkAndSave(
          imageFile: rawFile,
          locationText: locInfo.address.isNotEmpty ? locInfo.address : 'HDL-CAM',
          targetAspectRatio: targetRatio,
          viewfinderWidth: 390.0,
          latitude: locInfo.latitude,
          longitude: locInfo.longitude,
          logoAssetPath: logoPath,
          colorMatrix: filterMatrix,
          orientationDegrees: _deviceDegrees,
          isFrontCamera: isFrontCamera,
          drawWatermark: applyWm,
          annotationOverlayBytes: annotationOverlayBytes,
        );
      } else {
        final Directory dir = await WatermarkService.getHdlCameraDirectory();
        final String filename = 'HDL_PHOTO_${DateTime.now().millisecondsSinceEpoch}.jpg';
        savedPhoto = await rawFile.copy('${dir.path}${Platform.pathSeparator}$filename');
      }
      if (savedPhoto != null) {
        final int length = await savedPhoto.length();
        if (mounted) {
          final photoMeta = WatermarkedPhoto(
            id: DateTime.now().millisecondsSinceEpoch.toString(),
            path: savedPhoto.path,
            dateTaken: DateTime.now(),
            branchName: locInfo.address,
            locationText: locInfo.address,
            fileSize: length,
          );
          Navigator.pop(context, [photoMeta]);
        }
      }
    } else {
      // Enqueue to background watermark queue instantly without blocking UI
      WatermarkQueueService.enqueuePhoto(
        rawFile: rawFile,
        locationText: locInfo.address.isNotEmpty ? locInfo.address : 'HDL-CAM',
        targetAspectRatio: targetRatio,
        viewfinderWidth: 390.0,
        latitude: locInfo.latitude,
        longitude: locInfo.longitude,
        logoAssetPath: logoPath,
        isWatermarkVisible: applyWm,
        colorMatrix: filterMatrix,
        orientationDegrees: _deviceDegrees,
        isFrontCamera: isFrontCamera,
        annotationOverlayBytes: annotationOverlayBytes,
      );
    }
  }

  void _openGallery() async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (context) => const GalleryScreen()),
    );
    if (mounted) {
      await _resumeCameraAfterNavigation();
    }
  }

  Future<void> _applySelectedLocale(BuildContext dialogCtx, Locale newLocale) async {
    Navigator.pop(dialogCtx);
    await context.setLocale(newLocale);
    LocaleService.update(newLocale);
    if (mounted) {
      setState(() {
        _currentLocation = LocationService.localizeLocationInfo(
          _currentLocation,
          LocaleService.languageCode,
        );
      });
      _fetchLocation(silent: true, forceRegeocode: true);
    }
  }

  void _showLanguageSelector() {
    showDialog(
      context: context,
      builder: (ctx) {
        final Color surfaceColor = AppTheme.getSurfaceColor(context);
        final Color textPrimary = AppTheme.getTextPrimary(context);
        final Color goldColor = AppTheme.getGoldColor(context);
        return AlertDialog(
          backgroundColor: surfaceColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(Icons.language_rounded, color: goldColor, size: 26),
              const SizedBox(width: 10),
              Text(
                'language.title'.tr(),
                style: GoogleFonts.outfit(color: textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('Bahasa Indonesia', style: GoogleFonts.outfit(color: textPrimary)),
                trailing: context.locale.languageCode == 'id' ? const Icon(Icons.check_rounded, color: AppTheme.primaryRed) : null,
                onTap: () => _applySelectedLocale(ctx, const Locale('id')),
              ),
              ListTile(
                title: Text('English', style: GoogleFonts.outfit(color: textPrimary)),
                trailing: context.locale.languageCode == 'en' ? const Icon(Icons.check_rounded, color: AppTheme.primaryRed) : null,
                onTap: () => _applySelectedLocale(ctx, const Locale('en')),
              ),
              ListTile(
                title: Text('简体中文', style: GoogleFonts.outfit(color: textPrimary)),
                trailing: context.locale.languageCode == 'zh' ? const Icon(Icons.check_rounded, color: AppTheme.primaryRed) : null,
                onTap: () => _applySelectedLocale(ctx, const Locale('zh')),
              ),
            ],
          ),
        );
      },
    );
  }  @override
  Widget build(BuildContext context) {
    LocaleService.update(context.locale);
    final bool isDark = ThemeService.isDarkMode;
    final Color emptySpaceColor = isDark ? const Color(0xFF141518) : Colors.white;
    final Color cardColor = isDark ? AppTheme.getCardColor(context) : const Color(0xFFF5F5F7);
    final Color surfaceColor = isDark ? AppTheme.getSurfaceColor(context) : Colors.white;

    return Scaffold(
      backgroundColor: emptySpaceColor,
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final double screenW = constraints.maxWidth;
            final double screenH = constraints.maxHeight;

            // Always keep white top bar visible above camera frame; default 4:3 (4 height : 3 width)
            const double normalTopH = 108.0;
            const double normalBottomH = 186.0;
            const double compactTopH = 78.0;
            const double compactBottomH = 164.0;

            final double camW = screenW;
            final double idealCamH = camW / _aspectRatioValue;
            final bool useCompactSpacing = (screenH - idealCamH) < (normalTopH + normalBottomH);
            final double reservedTopH = useCompactSpacing ? compactTopH : normalTopH;
            final double reservedBottomH = useCompactSpacing ? compactBottomH : normalBottomH;
            final double maxCamH = (screenH - reservedTopH - reservedBottomH).clamp(180.0, screenH);
            final double camH = idealCamH.clamp(180.0, maxCamH);
            final double uiScale = camW / 390.0;

            final Widget topSection = Container(
              width: double.infinity,
              color: surfaceColor,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                // 1. Ultra Elegant Top Title Bar OUTSIDE camera frame with Theme Switcher (Original Layout)
                Container(
                  width: double.infinity,
                  padding: EdgeInsets.symmetric(vertical: useCompactSpacing ? 0 : 8, horizontal: 16),
                  color: Colors.transparent,
                  child: Stack(
                    alignment: Alignment.center,
                    children: [
                      // Left-aligned Language Selector Button (Bahasa Indonesia, English, Mandarin)
                      Positioned(
                        left: 0,
                        child: IconButton(
                          icon: Icon(
                            Icons.language_rounded,
                            color: AppTheme.primaryRed,
                            size: useCompactSpacing ? 21 : 24,
                          ),
                          constraints: useCompactSpacing
                              ? const BoxConstraints(minWidth: 36, minHeight: 36)
                              : null,
                          padding: useCompactSpacing ? const EdgeInsets.all(4) : const EdgeInsets.all(8),
                          onPressed: _showLanguageSelector,
                          tooltip: 'language.title'.trSafe(),
                        ),
                      ),

                      // HDL-CAM Center Title Badge
                      Container(
                        padding: EdgeInsets.symmetric(horizontal: 18, vertical: useCompactSpacing ? 4 : 6),
                        decoration: BoxDecoration(
                          gradient: const LinearGradient(
                            colors: [Color(0xFFB71C1C), Color(0xFFC62828), Color(0xFFD32F2F)],
                          ),
                          borderRadius: BorderRadius.circular(24),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFFC62828).withOpacity(0.25),
                              blurRadius: 8,
                              offset: const Offset(0, 3),
                            ),
                          ],
                          border: Border.all(color: Colors.white24, width: 1.2),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.star_rounded, color: Colors.white70, size: 14),
                            const SizedBox(width: 6),
                            Text(
                              'HDL-CAM',
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                                fontSize: 13,
                                letterSpacing: 1.2,
                                shadows: const [
                                  Shadow(offset: Offset(0, 1), blurRadius: 2, color: Colors.black26),
                                ],
                              ),
                            ),
                            const SizedBox(width: 6),
                            const Icon(Icons.star_rounded, color: Colors.white70, size: 14),
                          ],
                        ),
                      ),

                      // Right-aligned Theme Switcher Button
                      Positioned(
                        right: 0,
                        child: IconButton(
                          icon: Icon(
                            isDark ? Icons.light_mode_rounded : Icons.dark_mode_rounded,
                            color: AppTheme.primaryRed,
                            size: useCompactSpacing ? 20 : 22,
                          ),
                          constraints: useCompactSpacing
                              ? const BoxConstraints(minWidth: 36, minHeight: 36)
                              : null,
                          padding: useCompactSpacing ? const EdgeInsets.all(4) : const EdgeInsets.all(8),
                          onPressed: () => ThemeService.toggleTheme(),
                          tooltip: isDark ? 'Beralih ke Mode Terang' : 'Beralih ke Mode Gelap',
                        ),
                      ),
                    ],
                  ),
                ),

                // 2. Elegant Divider Line between Header and Camera Controls Bar
                Container(
                  width: double.infinity,
                  height: 1.0,
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [
                        Colors.transparent,
                        isDark ? Colors.white.withOpacity(0.18) : Colors.black.withOpacity(0.08),
                        isDark ? Colors.white.withOpacity(0.35) : Colors.black.withOpacity(0.18),
                        isDark ? Colors.white.withOpacity(0.18) : Colors.black.withOpacity(0.08),
                        Colors.transparent,
                      ],
                    ),
                  ),
                ),

                // 3. Camera Controls Bar (Flash, Kecerahan, Efek/Filter, Aspect Ratio, Switch Kamera)
                Builder(
                  builder: (context) {
                    final Color defaultControlIconColor =
                        isDark ? Colors.white70 : const Color(0xFF757575);
                    return Container(
                      width: double.infinity,
                      color: Colors.transparent,
                      padding: EdgeInsets.symmetric(horizontal: 16, vertical: useCompactSpacing ? 0 : 4),
                      child: Row(
                        mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                        children: [
                          // Flash Button
                          Builder(
                            builder: (context) {
                              final bool isFrontCamera =
                                  _controller?.description.lensDirection == CameraLensDirection.front;
                              final FlashMode effectiveFlash =
                                  isFrontCamera ? FlashMode.off : _flashMode;
                              return IconButton(
                                icon: Icon(
                                  effectiveFlash == FlashMode.off
                                      ? Icons.flash_off_rounded
                                      : effectiveFlash == FlashMode.auto
                                          ? Icons.flash_auto_rounded
                                          : effectiveFlash == FlashMode.always
                                              ? Icons.flash_on_rounded
                                              : Icons.highlight_rounded,
                                  color: effectiveFlash != FlashMode.off
                                      ? AppTheme.primaryRed
                                      : defaultControlIconColor,
                                  size: 20,
                                ),
                                onPressed: _toggleFlash,
                                tooltip: 'camera.tooltip_flash'.trSafe(),
                                constraints: BoxConstraints(
                                  minWidth: useCompactSpacing ? 32 : 40,
                                  minHeight: useCompactSpacing ? 32 : 40,
                                ),
                                padding: EdgeInsets.all(useCompactSpacing ? 2 : 8),
                              );
                            },
                          ),

                          // Exposure / Brightness Toggle Button
                          IconButton(
                            icon: Icon(
                              Icons.wb_sunny_rounded,
                              color: _showBrightnessSlider ? AppTheme.primaryRed : defaultControlIconColor,
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() {
                                _showBrightnessSlider = !_showBrightnessSlider;
                                _showFilterSelector = false;
                              });
                              if (_showBrightnessSlider) {
                                _startPopupAutoCloseTimer();
                              } else {
                                _popupAutoCloseTimer?.cancel();
                              }
                            },
                            tooltip: 'camera.tooltip_brightness'.trSafe(),
                            constraints: const BoxConstraints(),
                            padding: EdgeInsets.all(useCompactSpacing ? 4 : 6),
                          ),

                          // Beauty & Color Filter Preset Toggle Button
                          IconButton(
                            icon: Icon(
                              Icons.auto_fix_high_rounded,
                              color: (_showFilterSelector || _activeFilter != 'original')
                                  ? AppTheme.primaryRed
                                  : defaultControlIconColor,
                              size: 20,
                            ),
                            onPressed: () {
                              setState(() {
                                _showFilterSelector = !_showFilterSelector;
                                _showBrightnessSlider = false;
                              });
                              if (_showFilterSelector) {
                                _startPopupAutoCloseTimer();
                              } else {
                                _popupAutoCloseTimer?.cancel();
                              }
                            },
                            tooltip: 'camera.tooltip_filter'.trSafe(),
                            constraints: const BoxConstraints(),
                            padding: EdgeInsets.all(useCompactSpacing ? 4 : 6),
                          ),

                          // Camera Ratio Setting (5:3 / 4:3 / 4:5 / 1:1)
                          InkWell(
                            onTap: _toggleAspectRatio,
                            borderRadius: BorderRadius.circular(20),
                            child: Container(
                              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                              decoration: BoxDecoration(
                                color: isDark
                                    ? Colors.white.withOpacity(0.14)
                                    : Colors.black.withOpacity(0.06),
                                borderRadius: BorderRadius.circular(16),
                                border: Border.all(
                                  color: isDark ? Colors.white24 : Colors.black12,
                                ),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.aspect_ratio_rounded,
                                    color: defaultControlIconColor,
                                    size: 14,
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    _aspectRatioMode,
                                    style: GoogleFonts.outfit(
                                      color: defaultControlIconColor,
                                      fontSize: 11,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),

                          // Switch Camera (Front / Rear)
                          IconButton(
                            icon: Icon(
                              Icons.cameraswitch_rounded,
                              color: defaultControlIconColor,
                              size: 20,
                            ),
                            onPressed: _switchCamera,
                            tooltip: 'camera.btn_switch_camera'.trSafe(),
                            constraints: const BoxConstraints(),
                            padding: EdgeInsets.all(useCompactSpacing ? 4 : 6),
                          ),
                        ],
                      ),
                    );
                  },
                ),
                ],
              ),
            );

                // 4. Camera Viewfinder Frame - Full Width Edge-to-Edge Matching Exact Setting Ratio
            final Widget viewfinderSection = SizedBox(
              width: camW,
              height: camH,
              child: Container(
                width: double.infinity,
                height: camH,
                color: Colors.black,
                child: ClipRect(
                  child: Stack(
                    children: [
                      // 1. Camera live preview with GestureDetector
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTapUp: (details) => _onTapToFocus(details, BoxConstraints.tightFor(width: camW, height: camH)),
                            onScaleStart: _handleScaleStart,
                            onScaleUpdate: _handleScaleUpdate,
                            onScaleEnd: _handleScaleEnd,
                            child: (_isCameraInitialized && _controller != null && _controller!.value.isInitialized)
                                ? FittedBox(
                                    fit: BoxFit.cover,
                                    child: SizedBox(
                                      width: _controller!.value.previewSize?.height ?? 1,
                                      height: _controller!.value.previewSize?.width ?? 1,
                                      child: _getColorFilter(_activeFilter) != null
                                          ? ColorFiltered(
                                              colorFilter: _getColorFilter(_activeFilter)!,
                                              child: CameraPreview(_controller!),
                                            )
                                          : CameraPreview(_controller!),
                                    ),
                                  )
                                : GestureDetector(
                                    behavior: HitTestBehavior.opaque,
                                    onTap: () {
                                      debugPrint('Tapped camera loading indicator, executing recovery...');
                                      _isCoveredByRoute = false;
                                      _autoRecoveryAttempts = 0;
                                      _autoRecoveryTimer?.cancel();
                                      if (_isRecovering) return;
                                      _safeRecoverCamera();
                                    },
                                    child: Container(
                                      color: Colors.black,
                                      alignment: Alignment.center,
                                      child: Column(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const SizedBox(
                                            width: 32,
                                            height: 32,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2.5,
                                              color: AppTheme.primaryRed,
                                            ),
                                          ),
                                          const SizedBox(height: 12),
                                          Text(
                                            'camera.preparing_camera'.trSafe(),
                                            style: GoogleFonts.outfit(
                                              color: Colors.white70,
                                              fontSize: 12,
                                              fontWeight: FontWeight.w500,
                                              letterSpacing: 0.5,
                                            ),
                                          ),
                                          const SizedBox(height: 10),
                                          Padding(
                                            padding: const EdgeInsets.symmetric(horizontal: 12),
                                            child: Container(
                                              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                                              decoration: BoxDecoration(
                                                color: Colors.white.withOpacity(0.10),
                                                borderRadius: BorderRadius.circular(16),
                                                border: Border.all(color: Colors.white24),
                                              ),
                                              child: Row(
                                                mainAxisSize: MainAxisSize.min,
                                                children: [
                                                  const Icon(
                                                    Icons.touch_app_rounded,
                                                    color: Colors.white70,
                                                    size: 14,
                                                  ),
                                                  const SizedBox(width: 6),
                                                  Flexible(
                                                    child: Text(
                                                      'camera.tap_to_open_camera'.trSafe(),
                                                      overflow: TextOverflow.ellipsis,
                                                      style: GoogleFonts.inter(
                                                        color: Colors.white70,
                                                        fontSize: 11,
                                                        fontWeight: FontWeight.w500,
                                                      ),
                                                    ),
                                                  ),
                                                ],
                                              ),
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                          ),
                        ),

                          // 3. Tap-to-Focus Circle Ring Indicator
                          if (_showFocusCircle && _focusPoint != null)
                            Positioned(
                              left: _focusPoint!.dx - 32,
                              top: _focusPoint!.dy - 32,
                              child: TweenAnimationBuilder<double>(
                                tween: Tween(begin: 1.4, end: 1.0),
                                duration: const Duration(milliseconds: 200),
                                builder: (context, scale, child) {
                                  return Transform.scale(
                                    scale: scale,
                                    child: Container(
                                      width: 64,
                                      height: 64,
                                      decoration: BoxDecoration(
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppTheme.primaryRed, width: 2),
                                      ),
                                      child: const Center(
                                        child: Icon(Icons.center_focus_weak_rounded, color: AppTheme.primaryRed, size: 28),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ),

                          // 4. Floating Pinch-to-Zoom Badge Indicator
                          if (_showPinchZoomBadge)
                            Center(
                              child: Container(
                                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                                decoration: BoxDecoration(
                                  color: Colors.black.withOpacity(0.68),
                                  borderRadius: BorderRadius.circular(22),
                                  border: Border.all(color: AppTheme.primaryRed, width: 1.5),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.4),
                                      blurRadius: 12,
                                      spreadRadius: 2,
                                    ),
                                  ],
                                ),
                                child: Text(
                                  '${_currentZoom.toStringAsFixed(1)}x',
                                  style: GoogleFonts.outfit(
                                    color: Colors.white,
                                    fontSize: 18,
                                    fontWeight: FontWeight.bold,
                                    letterSpacing: 0.5,
                                  ),
                                ),
                              ),
                            ),

                          // 5. Interactive Brightness Slider
                          if (_showBrightnessSlider)
                            Positioned(
                              top: 8,
                              left: 12,
                              right: 12,
                              child: GestureDetector(
                                onTap: _startPopupAutoCloseTimer,
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.55),
                                    borderRadius: BorderRadius.circular(30),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                  child: Row(
                                    children: [
                                      const Icon(Icons.brightness_low_rounded, color: Colors.white70, size: 16),
                                      Expanded(
                                        child: SliderTheme(
                                          data: SliderTheme.of(context).copyWith(
                                            activeTrackColor: AppTheme.primaryRed,
                                            inactiveTrackColor: Colors.white24,
                                            thumbColor: Colors.white,
                                            overlayColor: AppTheme.primaryRed.withOpacity(0.2),
                                            trackHeight: 3,
                                            thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 6),
                                          ),
                                          child: Slider(
                                            value: _currentExposure.clamp(_minExposure, _maxExposure),
                                            min: _minExposure,
                                            max: _maxExposure,
                                            onChanged: (val) {
                                              _setBrightness(val);
                                            },
                                          ),
                                        ),
                                      ),
                                      const Icon(Icons.wb_sunny_rounded, color: AppTheme.primaryRed, size: 16),
                                      const SizedBox(width: 6),
                                      Text(
                                        '${_currentExposure >= 0 ? '+' : ''}${_currentExposure.toStringAsFixed(1)}',
                                        style: GoogleFonts.outfit(
                                          color: Colors.white,
                                          fontSize: 11,
                                          fontWeight: FontWeight.bold,
                                        ),
                                      ),
                                      const SizedBox(width: 4),
                                      IconButton(
                                        icon: const Icon(Icons.refresh_rounded, color: Colors.white70, size: 16),
                                        constraints: const BoxConstraints(),
                                        padding: const EdgeInsets.all(4),
                                        onPressed: () {
                                          _setBrightness(0.0);
                                        },
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ),

                          // 6. Interactive Filter Selector
                          if (_showFilterSelector)
                            Positioned(
                              top: 8,
                              left: 12,
                              right: 12,
                              child: GestureDetector(
                                onTap: _startPopupAutoCloseTimer,
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: Colors.black.withOpacity(0.55),
                                    borderRadius: BorderRadius.circular(30),
                                    border: Border.all(color: Colors.white24),
                                  ),
                                  child: SingleChildScrollView(
                                    scrollDirection: Axis.horizontal,
                                    physics: const BouncingScrollPhysics(),
                                    child: Row(
                                      children: _filterPresets.map((f) {
                                        final isSelected = _activeFilter == f['id'];
                                        return GestureDetector(
                                          onTap: () {
                                            _startPopupAutoCloseTimer();
                                            final nextFilter = f['id'] as String;
                                            setState(() {
                                              _activeFilter = nextFilter;
                                            });
                                            AppSettingsService.setCameraFilter(nextFilter);
                                          },
                                          child: AnimatedContainer(
                                            duration: const Duration(milliseconds: 150),
                                            margin: const EdgeInsets.symmetric(horizontal: 3),
                                            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
                                            decoration: BoxDecoration(
                                              color: isSelected ? AppTheme.primaryRed : Colors.white.withOpacity(0.12),
                                              borderRadius: BorderRadius.circular(20),
                                              border: Border.all(
                                                color: isSelected ? AppTheme.primaryRed : Colors.transparent,
                                              ),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                Icon(
                                                  f['icon'] as IconData,
                                                  size: 13,
                                                  color: isSelected ? Colors.white : Colors.white70,
                                                ),
                                                const SizedBox(width: 4),
                                                Text(
                                                  (f['key'] as String).tr(),
                                                  style: GoogleFonts.outfit(
                                                    color: isSelected ? Colors.white : Colors.white70,
                                                    fontSize: 11,
                                                    fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        );
                                      }).toList(),
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // 8. Elegant Top-Center Recording Badge inside Camera Frame
                          if (_isRecordingVideo)
                            Builder(
                              builder: (context) {
                                double recTurns = 0.0;
                                switch (_nativeOrientation) {
                                  case NativeDeviceOrientation.landscapeLeft:
                                    recTurns = 0.25;
                                    break;
                                  case NativeDeviceOrientation.landscapeRight:
                                    recTurns = -0.25;
                                    break;
                                  case NativeDeviceOrientation.portraitDown:
                                    recTurns = 0.5;
                                    break;
                                  case NativeDeviceOrientation.portraitUp:
                                  case NativeDeviceOrientation.unknown:
                                  default:
                                    recTurns = 0.0;
                                    break;
                                }

                                return Positioned(
                                  top: 14,
                                  left: 0,
                                  right: 0,
                                  child: Center(
                                    child: AnimatedRotation(
                                      turns: recTurns,
                                      duration: const Duration(milliseconds: 250),
                                      curve: Curves.easeInOutCubic,
                                      child: ClipRRect(
                                        borderRadius: BorderRadius.circular(30),
                                        child: BackdropFilter(
                                          filter: ui.ImageFilter.blur(sigmaX: 12, sigmaY: 12),
                                          child: Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6.5),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(0.55),
                                              borderRadius: BorderRadius.circular(30),
                                              border: Border.all(
                                                color: Colors.white.withOpacity(0.20),
                                                width: 1.0,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black.withOpacity(0.35),
                                                  blurRadius: 12,
                                                  offset: const Offset(0, 3),
                                                ),
                                              ],
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              crossAxisAlignment: CrossAxisAlignment.center,
                                              children: [
                                                // Pulsing Glowing Red Record Indicator
                                                AnimatedContainer(
                                                  duration: const Duration(milliseconds: 300),
                                                  width: 8.5,
                                                  height: 8.5,
                                                  decoration: BoxDecoration(
                                                    color: const Color(0xFFFF3B30),
                                                    shape: BoxShape.circle,
                                                    boxShadow: [
                                                      BoxShadow(
                                                        color: const Color(0xFFFF3B30).withOpacity(_videoRecordSeconds % 2 == 0 ? 0.9 : 0.25),
                                                        blurRadius: _videoRecordSeconds % 2 == 0 ? 8 : 2,
                                                        spreadRadius: _videoRecordSeconds % 2 == 0 ? 2 : 0,
                                                      ),
                                                    ],
                                                  ),
                                                ),
                                                const SizedBox(width: 7),
                                                // "REC" Typography
                                                Text(
                                                  'REC',
                                                  style: GoogleFonts.outfit(
                                                    color: const Color(0xFFFF3B30),
                                                    fontWeight: FontWeight.w800,
                                                    fontSize: 12,
                                                    letterSpacing: 1.5,
                                                  ),
                                                ),
                                                // Elegant Vertical Divider
                                                Container(
                                                  width: 1.0,
                                                  height: 12,
                                                  margin: const EdgeInsets.symmetric(horizontal: 8),
                                                  color: Colors.white.withOpacity(0.25),
                                                ),
                                                // Digital Stopwatch Timer
                                                Text(
                                                  _formatDuration(_videoRecordSeconds),
                                                  style: GoogleFonts.outfit(
                                                    color: Colors.white,
                                                    fontWeight: FontWeight.w600,
                                                    fontSize: 13,
                                                    letterSpacing: 1.2,
                                                    fontFeatures: const [ui.FontFeature.tabularFigures()],
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                          // 9. TimeMark Style Live Watermark Overlay (Inside frame, proportional to 390 reference width)
                          if (_isWatermarkVisible)
                            Builder(
                              builder: (context) {
                                final double marginL = 16.0 * uiScale;
                                final double marginB = 24.0 * uiScale;
                                final double padR = 74.0 * uiScale;
                                double? wmLeft;
                                double? wmTop;
                                double? wmRight;
                                double? wmBottom;
                                int wmQuarterTurns = 0;
                                Alignment wmAlign = Alignment.bottomLeft;

                                switch (_nativeOrientation) {
                                  case NativeDeviceOrientation.landscapeLeft:
                                    wmLeft = marginL;
                                    wmTop = marginB;
                                    wmBottom = padR;
                                    wmRight = null;
                                    wmQuarterTurns = 1;
                                    wmAlign = Alignment.topLeft;
                                    break;
                                  case NativeDeviceOrientation.landscapeRight:
                                    wmRight = marginL;
                                    wmBottom = marginB;
                                    wmTop = padR;
                                    wmLeft = null;
                                    wmQuarterTurns = 3;
                                    wmAlign = Alignment.bottomRight;
                                    break;
                                  case NativeDeviceOrientation.portraitDown:
                                    wmRight = marginL;
                                    wmTop = marginB;
                                    wmLeft = padR;
                                    wmBottom = null;
                                    wmQuarterTurns = 2;
                                    wmAlign = Alignment.topRight;
                                    break;
                                  case NativeDeviceOrientation.portraitUp:
                                  case NativeDeviceOrientation.unknown:
                                  default:
                                    wmLeft = marginL;
                                    wmBottom = marginB;
                                    wmRight = padR;
                                    wmTop = null;
                                    wmQuarterTurns = 0;
                                    wmAlign = Alignment.bottomLeft;
                                    break;
                                }

                                return Positioned(
                                  left: wmLeft,
                                  top: wmTop,
                                  right: wmRight,
                                  bottom: wmBottom,
                                  child: Align(
                                    alignment: wmAlign,
                                    child: RotatedBox(
                                      quarterTurns: wmQuarterTurns,
                                      child: _buildLiveWatermarkOverlayContent(context, uiScale),
                                    ),
                                  ),
                                );
                              },
                            ),

                          // 9b. HDL-STORE Top-Right Semi-Transparent Gray Hi Stamp
                          if (_isWatermarkVisible && BrandAssetService.isActivated)
                            Builder(
                              builder: (context) {
                                final double margin = WatermarkService.storeHiCornerMargin * uiScale;
                                final double cornerH = WatermarkService.storeHiCornerHeight * uiScale;
                                final double cornerMaxW = WatermarkService.storeHiCornerMaxWidth * uiScale;
                                double? cornerLeft;
                                double? cornerTop;
                                double? cornerRight;
                                double? cornerBottom;
                                int cornerQuarterTurns = 0;
                                Alignment cornerAlign = Alignment.topRight;

                                switch (_nativeOrientation) {
                                  case NativeDeviceOrientation.landscapeLeft:
                                    cornerRight = margin;
                                    cornerBottom = margin;
                                    cornerQuarterTurns = 1;
                                    cornerAlign = Alignment.bottomRight;
                                    break;
                                  case NativeDeviceOrientation.landscapeRight:
                                    cornerLeft = margin;
                                    cornerTop = margin;
                                    cornerQuarterTurns = 3;
                                    cornerAlign = Alignment.topLeft;
                                    break;
                                  case NativeDeviceOrientation.portraitDown:
                                    cornerLeft = margin;
                                    cornerBottom = margin;
                                    cornerQuarterTurns = 2;
                                    cornerAlign = Alignment.bottomLeft;
                                    break;
                                  case NativeDeviceOrientation.portraitUp:
                                  case NativeDeviceOrientation.unknown:
                                  default:
                                    cornerRight = margin;
                                    cornerTop = margin;
                                    cornerQuarterTurns = 0;
                                    cornerAlign = Alignment.topRight;
                                    break;
                                }

                                return Positioned(
                                  left: cornerLeft,
                                  top: cornerTop,
                                  right: cornerRight,
                                  bottom: cornerBottom,
                                  child: IgnorePointer(
                                    child: Align(
                                      alignment: cornerAlign,
                                      child: RotatedBox(
                                        quarterTurns: cornerQuarterTurns,
                                        child: ColorFiltered(
                                          colorFilter: const ColorFilter.matrix(
                                            WatermarkService.storeHiCornerColorMatrix,
                                          ),
                                          child: ConstrainedBox(
                                            constraints: BoxConstraints(
                                              maxHeight: cornerH,
                                              maxWidth: cornerMaxW,
                                            ),
                                            child: Image(
                                              image: BrandAssetService.getImageProvider(
                                                BrandAssetService.activeHiLogo,
                                              ),
                                              height: cornerH,
                                              fit: BoxFit.contain,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                                );
                              },
                            ),

                          // 10. Shutter Flash & Fly Animation
                          if (_showShutterFlash)
                            Positioned.fill(
                              child: Container(color: Colors.white.withOpacity(0.85)),
                            ),
                          if (_flyingPhotoFile != null)
                            Positioned.fill(
                              child: KeyedSubtree(
                                key: ValueKey(_flyAnimKey),
                                child: TweenAnimationBuilder<double>(
                                  tween: Tween(begin: 0.0, end: 1.0),
                                  duration: const Duration(milliseconds: 500),
                                  curve: Curves.easeInOutCubic,
                                  builder: (context, progress, child) {
                                    final flyingFile = _flyingPhotoFile;
                                    if (flyingFile == null) return const SizedBox.shrink();
                                    final Alignment align = Alignment.lerp(
                                      Alignment.center,
                                      const Alignment(-0.72, 0.82),
                                      progress,
                                    )!;
                                    final double size = ui.lerpDouble(240.0, 52.0, progress)!;
                                    final double opacity = progress > 0.85 ? (1.0 - progress) / 0.15 : 1.0;
                                    return Align(
                                      alignment: align,
                                      child: Opacity(
                                        opacity: opacity.clamp(0.0, 1.0),
                                        child: Container(
                                          width: size,
                                          height: size,
                                          decoration: BoxDecoration(
                                            color: Colors.black,
                                            borderRadius: BorderRadius.circular(ui.lerpDouble(16.0, 14.0, progress)!),
                                            border: Border.all(color: AppTheme.primaryRed, width: 2),
                                            boxShadow: [
                                              BoxShadow(
                                                color: AppTheme.primaryRed.withOpacity(0.5),
                                                blurRadius: 10,
                                              ),
                                            ],
                                            image: DecorationImage(
                                              image: FileImage(flyingFile),
                                              fit: BoxFit.cover,
                                            ),
                                          ),
                                        ),
                                      ),
                                    );
                                  },
                                ),
                              ),
                            ),

                          // Live Pre-Capture Annotation Overlay (always visible when annotations exist, interactive in edit mode)
                          Positioned.fill(
                            child: CameraAnnotationOverlay(
                              key: _annotationKey,
                              isEditMode: _isAnnotationEditMode,
                              currentTool: _annotationTool,
                              selectedColor: _annotationColor,
                              selectedBackgroundColor: _annotationBgColor,
                              strokeWidth: _annotationStrokeWidth,
                              isEraser: _annotationIsEraser,
                              onChanged: () {
                                if (mounted) setState(() {});
                              },
                            ),
                          ),

                          // Live Draw / Annotation Mode Indicator Badge
                          if (_isAnnotationEditMode)
                            Positioned(
                              top: 10,
                              left: 0,
                              right: 0,
                              child: IgnorePointer(
                                child: Center(
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                                    decoration: BoxDecoration(
                                      color: Colors.black.withOpacity(0.65),
                                      borderRadius: BorderRadius.circular(20),
                                      border: Border.all(
                                        color: AppTheme.primaryRed.withOpacity(0.9),
                                        width: 1.2,
                                      ),
                                      boxShadow: [
                                        BoxShadow(
                                          color: Colors.black.withOpacity(0.3),
                                          blurRadius: 6,
                                        ),
                                      ],
                                    ),
                                    child: Row(
                                      mainAxisSize: MainAxisSize.min,
                                      children: [
                                        const Icon(
                                          Icons.draw_rounded,
                                          color: AppTheme.primaryRed,
                                          size: 14,
                                        ),
                                        const SizedBox(width: 6),
                                        Text(
                                          'edit.live_mode_badge'.trSafe(),
                                          style: GoogleFonts.outfit(
                                            color: Colors.white,
                                            fontSize: 11.5,
                                            fontWeight: FontWeight.w600,
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                ),
                              ),
                            ),

                          // 11. Dynamic Rotational Location Controls (GPS Button)
                          Builder(
                            builder: (context) {
                              double? locLeft;
                              double? locTop;
                              double? locRight;
                              double? locBottom;
                              double locTurns = 0.0;

                              switch (_nativeOrientation) {
                                case NativeDeviceOrientation.landscapeLeft:
                                  locLeft = 14;
                                  locBottom = 14;
                                  locTurns = 0.25;
                                  break;
                                case NativeDeviceOrientation.landscapeRight:
                                  locRight = 14;
                                  locTop = 14;
                                  locTurns = -0.25;
                                  break;
                                case NativeDeviceOrientation.portraitDown:
                                  locLeft = 14;
                                  locTop = 14;
                                  locTurns = 0.5;
                                  break;
                                case NativeDeviceOrientation.portraitUp:
                                case NativeDeviceOrientation.unknown:
                                default:
                                  locRight = 14;
                                  locBottom = 14;
                                  locTurns = 0.0;
                                  break;
                              }

                              return AnimatedPositioned(
                                duration: const Duration(milliseconds: 300),
                                curve: Curves.easeOutCubic,
                                left: locLeft,
                                top: locTop,
                                right: locRight,
                                bottom: locBottom,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    // Live Draw / Edit Button directly above Location (GPS) icon
                                    if (!_isAnnotationEditMode) ...[
                                      AnimatedRotation(
                                        turns: locTurns,
                                        duration: const Duration(milliseconds: 300),
                                        curve: Curves.easeOutCubic,
                                        child: GestureDetector(
                                          behavior: HitTestBehavior.opaque,
                                          onTap: () {
                                            setState(() {
                                              _annotationTool = CameraAnnotationTool.pen;
                                              _annotationIsEraser = false;
                                              _isAnnotationEditMode = true;
                                              _showFilterSelector = false;
                                              _showBrightnessSlider = false;
                                              _popupAutoCloseTimer?.cancel();
                                            });
                                          },
                                          child: Container(
                                            width: 44,
                                            height: 44,
                                            decoration: BoxDecoration(
                                              color: (_annotationKey.currentState?.hasAnnotations == true)
                                                  ? AppTheme.primaryRed.withOpacity(0.85)
                                                  : Colors.black.withOpacity(0.55),
                                              shape: BoxShape.circle,
                                              border: Border.all(
                                                color: (_annotationKey.currentState?.hasAnnotations == true)
                                                    ? Colors.white.withOpacity(0.85)
                                                    : const Color(0xFFE0E0E0).withOpacity(0.6),
                                                width: 1.5,
                                              ),
                                              boxShadow: [
                                                BoxShadow(
                                                  color: Colors.black.withOpacity(0.3),
                                                  blurRadius: 8,
                                                ),
                                              ],
                                            ),
                                            child: Icon(
                                              Icons.draw_rounded,
                                              color: (_annotationKey.currentState?.hasAnnotations == true)
                                                  ? Colors.white
                                                  : const Color(0xFFE0E0E0),
                                              size: 22,
                                            ),
                                          ),
                                        ),
                                      ),
                                      const SizedBox(height: 10),
                                    ],
                                    // Location (GPS) Button
                                    AnimatedRotation(
                                      turns: locTurns,
                                      duration: const Duration(milliseconds: 300),
                                      curve: Curves.easeOutCubic,
                                      child: GestureDetector(
                                        behavior: HitTestBehavior.opaque,
                                        onTap: () => _fetchLocation(silent: false),
                                        child: Container(
                                          width: 44,
                                          height: 44,
                                          decoration: BoxDecoration(
                                            color: Colors.black.withOpacity(0.55),
                                            shape: BoxShape.circle,
                                            border: Border.all(
                                              color: const Color(0xFFE0E0E0).withOpacity(0.6),
                                              width: 1.5,
                                            ),
                                            boxShadow: [
                                              BoxShadow(
                                                color: Colors.black.withOpacity(0.3),
                                                blurRadius: 8,
                                              ),
                                            ],
                                          ),
                                          child: const Icon(
                                            Icons.my_location_rounded,
                                            color: Color(0xFFE0E0E0),
                                            size: 22,
                                          ),
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  ),
            );

                // 3. Bottom Space Area (Adjusts spacing automatically when 5:3 / tall frame fills screen)
            final Widget bottomSection = Container(
              width: double.infinity,
              color: emptySpaceColor,
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: _isAnnotationEditMode
                  ? Center(
                      child: SingleChildScrollView(
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: _buildLiveAnnotationToolbar(),
                      ),
                    )
                  : Column(
                      mainAxisSize: MainAxisSize.max,
                      children: [
                  const Spacer(),

                  // Compact Horizontal Zoom Control
                  _buildCompactHorizontalZoomControl(),
                  SizedBox(height: useCompactSpacing ? 4 : 8),

                  // Mode Selector Tabs (PILIH LOGO, KOLASE, TEMPLATE)
                  SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    physics: const BouncingScrollPhysics(),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        _buildModeTab(
                          label: 'camera.mode_watermark_on'.trSafe(),
                          icon: Icons.image_rounded,
                          isHighlighted: true,
                          onTap: _showLogoPickerModal,
                        ),
                        _buildModeTab(
                          label: 'camera.mode_collage'.trSafe(),
                          icon: Icons.dashboard_customize_rounded,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (context) => const CollageScreen(photos: [])),
                            ).then((_) {
                              if (mounted) _resumeCameraAfterNavigation();
                            });
                          },
                        ),
                        _buildModeTab(
                          label: 'camera.mode_template'.trSafe(),
                          icon: Icons.style_rounded,
                          onTap: () {
                            Navigator.push(
                              context,
                              MaterialPageRoute(builder: (context) => const ComparisonTemplateScreen(photos: [])),
                            ).then((_) {
                              if (mounted) _resumeCameraAfterNavigation();
                            });
                          },
                        ),
                      ],
                    ),
                  ),
                  SizedBox(height: useCompactSpacing ? 6 : 10),

                  // Bottom Action Buttons (Gallery Thumbnail, Shutter Button, Quick Video Switch)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                      children: [
                        // Gallery Thumbnail
                        GestureDetector(
                          onTap: _openGallery,
                          child: Stack(
                            clipBehavior: Clip.none,
                            children: [
                              Container(
                                width: useCompactSpacing ? 44 : 48,
                                height: useCompactSpacing ? 44 : 48,
                                decoration: BoxDecoration(
                                  color: cardColor,
                                  borderRadius: BorderRadius.circular(13),
                                  border: Border.all(color: AppTheme.primaryRed.withOpacity(0.8), width: 2),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Colors.black.withOpacity(0.08),
                                      blurRadius: 6,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                  image: _lastPhotoFile != null && !_lastPhotoFile!.path.toLowerCase().endsWith('.mp4')
                                      ? DecorationImage(
                                          image: FileImage(_lastPhotoFile!),
                                          fit: BoxFit.cover,
                                        )
                                      : null,
                                ),
                                child: _lastPhotoFile == null
                                    ? Icon(Icons.photo_library, color: AppTheme.getTextSecondary(context), size: 22)
                                    : (_lastPhotoFile!.path.toLowerCase().endsWith('.mp4')
                                        ? const Center(child: Icon(Icons.videocam_rounded, color: Colors.white, size: 24))
                                        : null),
                              ),
                              if (_photoCount > 0)
                                Positioned(
                                  top: -6,
                                  right: -6,
                                  child: Container(
                                    padding: const EdgeInsets.all(5),
                                    decoration: const BoxDecoration(
                                      color: AppTheme.primaryRed,
                                      shape: BoxShape.circle,
                                    ),
                                    child: Text(
                                      '$_photoCount',
                                      style: GoogleFonts.outfit(
                                        color: Colors.white,
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ),
                                ),
                              ValueListenableBuilder<int>(
                                valueListenable: WatermarkQueueService.queueCountNotifier,
                                builder: (context, count, _) {
                                  if (count <= 0) return const SizedBox.shrink();
                                  return Positioned(
                                    bottom: -4,
                                    right: -4,
                                    child: Container(
                                      padding: const EdgeInsets.all(3),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.85),
                                        shape: BoxShape.circle,
                                        border: Border.all(color: AppTheme.primaryRed, width: 1.5),
                                      ),
                                      child: const SizedBox(
                                        width: 12,
                                        height: 12,
                                        child: CircularProgressIndicator(
                                          color: AppTheme.primaryRed,
                                          strokeWidth: 2,
                                        ),
                                      ),
                                    ),
                                  );
                                },
                              ),
                            ],
                          ),
                        ),

                        // Sleek Shutter Button (Handles Photo & Video Modes)
                        GestureDetector(
                          onTap: _isCapturing
                              ? null
                              : (_selectedMode == 'VIDEO' ? _toggleVideoRecording : _takePicture),
                          child: Container(
                            width: useCompactSpacing ? 64 : 70,
                            height: useCompactSpacing ? 64 : 70,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: _selectedMode == 'VIDEO'
                                    ? Colors.redAccent.withOpacity(0.3)
                                    : AppTheme.primaryRed.withOpacity(0.25),
                                width: 4,
                              ),
                              color: surfaceColor,
                              boxShadow: [
                                BoxShadow(
                                  color: (_selectedMode == 'VIDEO' ? Colors.redAccent : AppTheme.primaryRed).withOpacity(0.2),
                                  blurRadius: 12,
                                  spreadRadius: 2,
                                ),
                              ],
                            ),
                            child: Center(
                              child: Container(
                                width: useCompactSpacing ? 50 : 56,
                                height: useCompactSpacing ? 50 : 56,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: _selectedMode == 'VIDEO' ? Colors.redAccent : AppTheme.primaryRed,
                                    width: 3,
                                  ),
                                ),
                                child: Center(
                                  child: _selectedMode == 'VIDEO'
                                      ? AnimatedContainer(
                                          key: const ValueKey('video_shutter_btn'),
                                          duration: const Duration(milliseconds: 200),
                                          width: _isRecordingVideo ? 22 : (useCompactSpacing ? 38 : 44),
                                          height: _isRecordingVideo ? 22 : (useCompactSpacing ? 38 : 44),
                                          decoration: BoxDecoration(
                                            color: Colors.redAccent,
                                            borderRadius: BorderRadius.circular(_isRecordingVideo ? 6 : 22),
                                          ),
                                          child: Icon(
                                            _isRecordingVideo ? Icons.stop_rounded : Icons.videocam_rounded,
                                            color: Colors.white,
                                            size: _isRecordingVideo ? 16 : 22,
                                          ),
                                        )
                                      : AnimatedContainer(
                                          key: const ValueKey('photo_shutter_btn'),
                                          duration: const Duration(milliseconds: 100),
                                          width: useCompactSpacing ? 38 : 44,
                                          height: useCompactSpacing ? 38 : 44,
                                          decoration: BoxDecoration(
                                            color: AppTheme.primaryRed,
                                            borderRadius: BorderRadius.circular(22),
                                          ),
                                        ),
                                ),
                              ),
                            ),
                          ),
                        ),

                        // Quick Video Mode Toggle Button
                        GestureDetector(
                          onTap: () {
                            final nextMode = _selectedMode == 'VIDEO' ? 'FOTO' : 'VIDEO';
                            setState(() {
                              _selectedMode = nextMode;
                            });
                            AppSettingsService.setCameraCaptureMode(nextMode);
                          },
                          child: Container(
                            width: useCompactSpacing ? 44 : 48,
                            height: useCompactSpacing ? 44 : 48,
                            decoration: BoxDecoration(
                              color: _selectedMode == 'VIDEO' ? Colors.redAccent.withOpacity(0.15) : cardColor,
                              borderRadius: BorderRadius.circular(13),
                              border: Border.all(
                                color: _selectedMode == 'VIDEO' ? Colors.redAccent : AppTheme.primaryRed.withOpacity(0.8),
                                width: 2,
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Colors.black.withOpacity(0.08),
                                  blurRadius: 6,
                                  offset: const Offset(0, 2),
                                ),
                              ],
                            ),
                            child: Center(
                              child: Icon(
                                _selectedMode == 'VIDEO' ? Icons.camera_alt_rounded : Icons.videocam_rounded,
                                color: _selectedMode == 'VIDEO'
                                    ? Colors.redAccent
                                    : AppTheme.primaryRed,
                                size: 24,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),

                  const Spacer(),

                  // Elegant Soft Divider Line above Footer
                  Container(
                    margin: const EdgeInsets.symmetric(horizontal: 28),
                    height: 1.0,
                    decoration: BoxDecoration(
                      gradient: LinearGradient(
                        colors: [
                          Colors.transparent,
                          isDark ? Colors.white.withOpacity(0.16) : Colors.black.withOpacity(0.08),
                          isDark ? Colors.white.withOpacity(0.32) : Colors.black.withOpacity(0.20),
                          isDark ? Colors.white.withOpacity(0.16) : Colors.black.withOpacity(0.08),
                          Colors.transparent,
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: useCompactSpacing ? 3 : 5),

                  // HDL-CAM Documentation System Footer Text
                  Padding(
                    padding: EdgeInsets.only(bottom: useCompactSpacing ? 2 : 4),
                    child: Text(
                      'HDL-CAM Documentation System',
                      style: GoogleFonts.outfit(
                        fontSize: 11,
                        fontWeight: FontWeight.w600,
                        letterSpacing: 1.5,
                        color: isDark ? Colors.white38 : Colors.black45,
                      ),
                    ),
                  ),
                ],
              ),
            );

            return Column(
              children: [
                topSection,
                viewfinderSection,
                Expanded(child: bottomSection),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildModeTab({
    required String label,
    required IconData icon,
    required VoidCallback onTap,
    bool isHighlighted = false,
    bool isSelected = false,
  }) {
    final Color unselectedBg = AppTheme.getCardColor(context);
    final Color unselectedText = AppTheme.getTextSecondary(context);
    final bool active = isSelected || isHighlighted;

    return GestureDetector(
      onTap: onTap,
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 200),
        margin: const EdgeInsets.symmetric(horizontal: 4),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: active ? AppTheme.primaryRed : unselectedBg,
          borderRadius: BorderRadius.circular(20),
          border: Border.all(
            color: active ? AppTheme.primaryRed : AppTheme.getBorderColor(context),
          ),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              icon,
              size: 14,
              color: active ? Colors.white : unselectedText,
            ),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.outfit(
                color: active ? Colors.white : unselectedText,
                fontWeight: active ? FontWeight.bold : FontWeight.w500,
                fontSize: 12,
                letterSpacing: 0.5,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _showLiveTextNoteDialog() async {
    final controller = TextEditingController();
    final String? text = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: const Color(0xFF1E1E24),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        title: Text(
          'edit.text_dialog_title'.trSafe(),
          style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 16),
        ),
        content: TextField(
          controller: controller,
          autofocus: true,
          style: const TextStyle(color: Colors.white),
          decoration: InputDecoration(
            hintText: 'edit.text_dialog_hint'.trSafe(),
            hintStyle: const TextStyle(color: Colors.white38),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: Colors.white24),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(10),
              borderSide: const BorderSide(color: AppTheme.primaryRed, width: 1.5),
            ),
          ),
          onSubmitted: (val) => Navigator.pop(ctx, val),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: Text('edit.cancel'.trSafe(), style: const TextStyle(color: Colors.white60)),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryRed,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            onPressed: () => Navigator.pop(ctx, controller.text),
            child: Text('edit.add_btn'.trSafe(), style: const TextStyle(fontWeight: FontWeight.bold)),
          ),
        ],
      ),
    );
    if (text != null && text.trim().isNotEmpty) {
      _annotationKey.currentState?.addTextNote(text);
    }
  }

  Widget _buildLiveAnnotationToolbar() {
    final state = _annotationKey.currentState;
    final bool canUndo = state?.canUndo ?? false;
    final bool canRedo = state?.canRedo ?? false;

    Widget buildSymbolBtn(CameraSymbolType type, IconData icon) {
      return InkWell(
        onTap: () => state?.addSymbol(type),
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.all(6),
          decoration: BoxDecoration(
            color: Colors.white.withOpacity(0.12),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: Colors.white, size: 18),
        ),
      );
    }

    Widget buildToolTab(CameraAnnotationTool tool, IconData icon, String label, VoidCallback? onExtraTap) {
      final bool selected = _annotationTool == tool;
      return InkWell(
        onTap: () {
          setState(() {
            _annotationTool = tool;
            _annotationIsEraser = false;
          });
          onExtraTap?.call();
        },
        borderRadius: BorderRadius.circular(10),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
          decoration: BoxDecoration(
            color: selected ? AppTheme.primaryRed.withOpacity(0.24) : Colors.transparent,
            borderRadius: BorderRadius.circular(10),
            border: selected ? Border.all(color: AppTheme.primaryRed, width: 1) : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(icon, color: selected ? AppTheme.primaryRed : Colors.white70, size: 15),
              const SizedBox(width: 4),
              Text(
                label,
                style: GoogleFonts.outfit(
                  color: selected ? AppTheme.primaryRed : Colors.white70,
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.bold : FontWeight.w500,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(
        color: const Color(0xDD141418),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.white.withOpacity(0.14)),
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          // Row 1 (Top): Tool tabs + Undo/Redo/Clear + Simpan/Selesai
          Row(
            children: [
              Expanded(
                child: SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      buildToolTab(CameraAnnotationTool.symbol, Icons.category_rounded, 'edit.tool_symbol'.trSafe(), null),
                      buildToolTab(CameraAnnotationTool.textNote, Icons.text_fields_rounded, 'edit.tool_text'.trSafe(), _showLiveTextNoteDialog),
                      buildToolTab(CameraAnnotationTool.stepNumber, Icons.format_list_numbered_rounded, 'edit.tool_number'.trSafe(), () => state?.addStepNumber()),
                      buildToolTab(CameraAnnotationTool.pen, Icons.draw_rounded, 'edit.tool_draw'.trSafe(), null),
                    ],
                  ),
                ),
              ),
              IconButton(
                icon: Icon(Icons.undo_rounded, color: canUndo ? Colors.white : Colors.white24, size: 18),
                onPressed: canUndo ? () => state?.undo() : null,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(),
                tooltip: 'edit.undo'.trSafe(),
              ),
              IconButton(
                icon: Icon(Icons.redo_rounded, color: canRedo ? Colors.white : Colors.white24, size: 18),
                onPressed: canRedo ? () => state?.redo() : null,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(),
                tooltip: 'edit.redo'.trSafe(),
              ),
              IconButton(
                icon: const Icon(Icons.delete_outline_rounded, color: Colors.white70, size: 18),
                onPressed: (state?.hasAnnotations ?? false) ? () => state?.clearAll() : null,
                padding: const EdgeInsets.all(4),
                constraints: const BoxConstraints(),
                tooltip: 'edit.clear_all'.trSafe(),
              ),
              const SizedBox(width: 4),
              InkWell(
                onTap: () {
                  state?.clearSelection();
                  setState(() => _isAnnotationEditMode = false);
                },
                borderRadius: BorderRadius.circular(10),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryRed,
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Text(
                    'edit.save'.trSafe(),
                    style: GoogleFonts.outfit(color: Colors.white, fontSize: 11, fontWeight: FontWeight.bold),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          // Row 2 (Middle): Active tool sub-options
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                if (_annotationTool == CameraAnnotationTool.symbol) ...[
                  buildSymbolBtn(CameraSymbolType.arrow, Icons.arrow_forward_rounded),
                  const SizedBox(width: 6),
                  buildSymbolBtn(CameraSymbolType.circleRing, Icons.circle_outlined),
                  const SizedBox(width: 6),
                  buildSymbolBtn(CameraSymbolType.rectangleBox, Icons.crop_square_rounded),
                  const SizedBox(width: 6),
                  buildSymbolBtn(CameraSymbolType.checkmark, Icons.check_circle_rounded),
                  const SizedBox(width: 6),
                  buildSymbolBtn(CameraSymbolType.cross, Icons.cancel_rounded),
                ] else if (_annotationTool == CameraAnnotationTool.pen) ...[
                  InkWell(
                    onTap: () => setState(() => _annotationIsEraser = !_annotationIsEraser),
                    borderRadius: BorderRadius.circular(10),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
                      decoration: BoxDecoration(
                        color: _annotationIsEraser ? AppTheme.primaryRed : Colors.white12,
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(Icons.cleaning_services_rounded, color: Colors.white, size: 16),
                    ),
                  ),
                  const SizedBox(width: 8),
                  for (final w in [3.0, 6.0, 10.0])
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: InkWell(
                        onTap: () => setState(() {
                          _annotationIsEraser = false;
                          _annotationStrokeWidth = w;
                        }),
                        borderRadius: BorderRadius.circular(10),
                        child: Container(
                          width: 24,
                          height: 24,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: !_annotationIsEraser && _annotationStrokeWidth == w
                                ? AppTheme.primaryRed.withOpacity(0.28)
                                : Colors.white10,
                            border: !_annotationIsEraser && _annotationStrokeWidth == w
                                ? Border.all(color: AppTheme.primaryRed)
                                : null,
                          ),
                          child: Center(
                            child: Container(
                              width: w + 2,
                              height: w + 2,
                              decoration: BoxDecoration(color: _annotationColor, shape: BoxShape.circle),
                            ),
                          ),
                        ),
                      ),
                    ),
                ] else if (_annotationTool == CameraAnnotationTool.textNote) ...[
                  ElevatedButton.icon(
                    onPressed: _showLiveTextNoteDialog,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryRed,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 28),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.text_fields_rounded, size: 14),
                    label: Text('edit.add_text_btn'.trSafe(), style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ] else if (_annotationTool == CameraAnnotationTool.stepNumber) ...[
                  ElevatedButton.icon(
                    onPressed: () => state?.addStepNumber(),
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryRed,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      minimumSize: const Size(0, 28),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    icon: const Icon(Icons.looks_one_rounded, size: 14),
                    label: Text('edit.add_number_btn'.trSafe(), style: GoogleFonts.outfit(fontSize: 11, fontWeight: FontWeight.bold)),
                  ),
                ],
              ],
            ),
          ),
          const SizedBox(height: 6),
          // Row 3 (Bottom): Foreground color selector
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                Text(
                  'edit.color'.trSafe(),
                  style: GoogleFonts.outfit(
                    color: Colors.white60,
                    fontSize: 10.5,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(width: 6),
                for (final c in _annotationPalette)
                  GestureDetector(
                    onTap: () {
                      setState(() {
                        _annotationColor = c;
                        _annotationIsEraser = false;
                      });
                      state?.applyColorToSelected(c);
                    },
                    child: Container(
                      width: 22,
                      height: 22,
                      margin: const EdgeInsets.symmetric(horizontal: 3),
                      decoration: BoxDecoration(
                        color: c,
                        shape: BoxShape.circle,
                        border: Border.all(
                          color: _annotationColor == c ? AppTheme.primaryRed : Colors.white54,
                          width: _annotationColor == c ? 2.2 : 1,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
          // Row 4 (Bottom): Background color selector (Default: Transparent)
          if (_annotationTool != CameraAnnotationTool.pen)
            Padding(
              padding: const EdgeInsets.only(top: 6),
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: [
                    Text(
                      'edit.bg_color'.trSafe(),
                      style: GoogleFonts.outfit(
                        color: Colors.white60,
                        fontSize: 10.5,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(width: 6),
                    GestureDetector(
                      onTap: () {
                        setState(() => _annotationBgColor = null);
                        state?.applyBackgroundColorToSelected(null);
                      },
                      child: Container(
                        width: 22,
                        height: 22,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                          color: Colors.transparent,
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: _annotationBgColor == null ? AppTheme.primaryRed : Colors.white54,
                            width: _annotationBgColor == null ? 2.2 : 1,
                          ),
                        ),
                        child: const Icon(Icons.block_rounded, color: Colors.white70, size: 13),
                      ),
                    ),
                    for (final c in _annotationPalette)
                      GestureDetector(
                        onTap: () {
                          setState(() => _annotationBgColor = c);
                          state?.applyBackgroundColorToSelected(c);
                        },
                        child: Container(
                          width: 20,
                          height: 20,
                          margin: const EdgeInsets.symmetric(horizontal: 3),
                          decoration: BoxDecoration(
                            color: c,
                            shape: BoxShape.circle,
                            border: Border.all(
                              color: _annotationBgColor == c ? AppTheme.primaryRed : Colors.white54,
                              width: _annotationBgColor == c ? 2.2 : 1,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildCompactHorizontalZoomControl() {
    final bool isDark = ThemeService.isDarkMode;
    const Color activeColor = AppTheme.primaryRed;
    final Color inactiveColor = isDark ? Colors.white : const Color(0xFF333333);
    final bool isFront = _controller?.description.lensDirection == CameraLensDirection.front;
    final bool hasUltraWide = !isFront && _minZoom < 0.95;

    final List<double> presets = [
      if (hasUltraWide) double.parse(_minZoom.toStringAsFixed(1)),
      1.0,
      if (_maxZoom >= 2.0) 2.0,
    ];

    int activeIndex = 0;
    double bestDiff = double.infinity;
    for (int i = 0; i < presets.length; i++) {
      final double diff = (_currentZoom - presets[i]).abs();
      if (diff < bestDiff) {
        bestDiff = diff;
        activeIndex = i;
      }
    }

    String formatZoomLabel(double preset, bool isActive) {
      if (isActive && (_currentZoom - preset).abs() >= 0.08) {
        return '${_currentZoom.toStringAsFixed(1)}x';
      }
      if (preset < 1.0) {
        final String s = preset.toStringAsFixed(1);
        return isActive ? '${s}x' : s;
      }
      final String s = preset.toStringAsFixed(0);
      return isActive ? '${s}x' : s;
    }

    return Center(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragUpdate: (details) {
          final double delta = details.delta.dx * 0.025;
          final double minZ = isFront ? 1.0 : _minZoom;
          final double newZoom = (_currentZoom + delta).clamp(minZ, _maxZoom);
          _setZoom(newZoom);
        },
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
          decoration: BoxDecoration(
            color: isDark ? Colors.black.withOpacity(0.35) : Colors.black.withOpacity(0.08),
            borderRadius: BorderRadius.circular(20),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: List.generate(presets.length, (i) {
              final double preset = presets[i];
              final bool isActive = i == activeIndex;
              return GestureDetector(
                behavior: HitTestBehavior.opaque,
                onTap: () => _setZoom(preset),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 160),
                  curve: Curves.easeOut,
                  margin: const EdgeInsets.symmetric(horizontal: 2),
                  padding: EdgeInsets.symmetric(
                    horizontal: isActive ? 9 : 7,
                    vertical: 4,
                  ),
                  constraints: const BoxConstraints(minWidth: 28, minHeight: 24),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    color: isActive ? activeColor : Colors.transparent,
                    borderRadius: BorderRadius.circular(14),
                  ),
                  child: Text(
                    formatZoomLabel(preset, isActive),
                    style: GoogleFonts.outfit(
                      fontSize: isActive ? 11.5 : 10.5,
                      fontWeight: isActive ? FontWeight.bold : FontWeight.w500,
                      color: isActive ? Colors.white : inactiveColor.withOpacity(0.85),
                      height: 1.0,
                    ),
                  ),
                ),
              );
            }),
          ),
        ),
      ),
    );
  }

  Widget _buildLiveWatermarkOverlayContent(BuildContext context, double s) {
    final String timeStr = DateFormat('HH:mm').format(_now);
    final String dateStr = DateFormat('dd/MM/yyyy').format(_now);
    final String dayStr = DateFormat('EEEE', LocaleService.currentLocaleCode).format(_now);

    final TextPainter timePainter = TextPainter(
      text: TextSpan(
        text: timeStr,
        style: GoogleFonts.outfit(
          fontSize: 38.0 * s,
          fontWeight: FontWeight.bold,
          letterSpacing: -1.0 * s,
          height: 1.0,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();

    final TextPainter datePainter = TextPainter(
      text: TextSpan(
        text: dateStr,
        style: GoogleFonts.outfit(
          fontSize: 13.0 * s,
          fontWeight: FontWeight.w600,
          height: 1.1,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();

    final TextPainter dayPainter = TextPainter(
      text: TextSpan(
        text: dayStr,
        style: GoogleFonts.inter(
          fontSize: 12.0 * s,
          fontWeight: FontWeight.w500,
          height: 1.1,
        ),
      ),
      textDirection: ui.TextDirection.ltr,
      textScaler: TextScaler.noScaling,
    )..layout();

    final double dateColWidth = datePainter.width > dayPainter.width
        ? datePainter.width
        : dayPainter.width;
    final double timeDateBlockWidth = timePainter.width + (17.5 * s) + dateColWidth;
    final bool isLandscape = _nativeOrientation == NativeDeviceOrientation.landscapeLeft ||
        _nativeOrientation == NativeDeviceOrientation.landscapeRight;
    final double maxTextWidth = isLandscape ? (400.0 * s) : (300.0 * s);

    return MediaQuery(
      data: MediaQuery.of(context).copyWith(textScaler: TextScaler.noScaling),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          if (_selectedLogoPath.isNotEmpty) ...[
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: _showLogoSettingsModal,
              child: Transform.translate(
                offset: Offset(_currentLogoOffsetX * s, _currentLogoOffsetY * s),
                child: Transform.scale(
                  scale: _currentLogoScale,
                  alignment: Alignment.bottomLeft,
                  child: Builder(
                    builder: (context) {
                      if (_selectedLogoPath.contains('hi_logo') || _selectedLogoPath.contains('default_logo1') || _selectedLogoPath.contains('hdl_logo_2')) {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Image(
                              image: BrandAssetService.getImageProvider(_selectedLogoPath),
                              height: 112.0 * s,
                              alignment: Alignment.centerLeft,
                              fit: BoxFit.contain,
                            ),
                            SizedBox(height: 4.0 * s),
                          ],
                        );
                      } else if (_selectedLogoPath.contains('mascot_1') ||
                          _selectedLogoPath.contains('panda1') ||
                          _selectedLogoPath.contains('hdl_panda_1') ||
                          _selectedLogoPath.contains('hdl_panda.') ||
                          _selectedLogoPath.contains('mascot_2') ||
                          _selectedLogoPath.contains('panda2') ||
                          _selectedLogoPath.contains('hdl_panda_2') ||
                          _selectedLogoPath.contains('hdl_panda2')) {
                        final bool isPanda2 = _selectedLogoPath.contains('mascot_2') ||
                            _selectedLogoPath.contains('panda2') ||
                            _selectedLogoPath.contains('hdl_panda_2') ||
                            _selectedLogoPath.contains('hdl_panda2');
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Transform.translate(
                              offset: isPanda2 ? Offset(8.0 * s, 0.0) : Offset.zero,
                              child: Stack(
                                alignment: Alignment.centerLeft,
                                children: [
                                  Transform.translate(
                                    offset: Offset.zero,
                                    child: ImageFiltered(
                                      imageFilter: ui.ImageFilter.blur(sigmaX: 3.5 * s, sigmaY: 3.5 * s),
                                      child: ColorFiltered(
                                        colorFilter: const ColorFilter.mode(Colors.white, BlendMode.srcATop),
                                        child: Image(
                                          image: BrandAssetService.getImageProvider(_selectedLogoPath),
                                          height: 110.0 * s,
                                          fit: BoxFit.contain,
                                        ),
                                      ),
                                    ),
                                  ),
                                  Image(
                                    image: BrandAssetService.getImageProvider(_selectedLogoPath),
                                    height: 110.0 * s,
                                    fit: BoxFit.contain,
                                  ),
                                ],
                              ),
                            ),
                            SizedBox(height: 4.0 * s),
                          ],
                        );
                      } else {
                        return Column(
                          mainAxisSize: MainAxisSize.min,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: timeDateBlockWidth,
                              child: Image(
                                image: BrandAssetService.getImageProvider(_selectedLogoPath),
                                fit: BoxFit.fitWidth,
                                alignment: Alignment.centerLeft,
                              ),
                            ),
                            SizedBox(height: 2.0 * s),
                          ],
                        );
                      }
                    },
                  ),
                ),
              ),
            ),
          ],
          // Time, Vertical Line Divider, Date & Day Block (Clickable to customize scale & position)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _showTimeSettingsModal,
            child: Transform.translate(
              offset: Offset(_currentTimeOffsetX * s, _currentTimeOffsetY * s),
              child: Transform.scale(
                scale: _currentTimeScale,
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxTextWidth),
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.center,
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          timeStr,
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 38.0 * s,
                            fontWeight: FontWeight.bold,
                            letterSpacing: -1.0 * s,
                            height: 1.0,
                            shadows: [
                              Shadow(offset: Offset(1.0 * s, 1.0 * s), blurRadius: 5.0 * s, color: Colors.black54),
                            ],
                          ),
                        ),
                        SizedBox(width: 8.0 * s),
                        Container(
                          width: 1.5 * s,
                          height: 30.0 * s,
                          color: Colors.white.withOpacity(0.8),
                        ),
                        SizedBox(width: 8.0 * s),
                        Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              dateStr,
                              style: GoogleFonts.outfit(
                                color: Colors.white,
                                fontSize: 13.0 * s,
                                fontWeight: FontWeight.w600,
                                height: 1.1,
                                shadows: [
                                  Shadow(offset: Offset(1.0 * s, 1.0 * s), blurRadius: 4.0 * s, color: Colors.black54),
                                ],
                              ),
                            ),
                            SizedBox(height: 2.0 * s),
                            Text(
                              dayStr,
                              style: GoogleFonts.inter(
                                color: Colors.white,
                                fontSize: 12.0 * s,
                                fontWeight: FontWeight.w500,
                                height: 1.1,
                                shadows: [
                                  Shadow(offset: Offset(1.0 * s, 1.0 * s), blurRadius: 4.0 * s, color: Colors.black54),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(height: 4.0 * s),

          // Multi-line Geocoded Address (Clickable to customize scale & position)
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: _showLocationSettingsModal,
            child: Transform.translate(
              offset: Offset(_currentLocationOffsetX * s, _currentLocationOffsetY * s),
              child: Transform.scale(
                scale: _currentLocationScale,
                alignment: Alignment.centerLeft,
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: maxTextWidth),
                  child: Text(
                    _currentLocation.address,
                    style: GoogleFonts.inter(
                      color: Colors.white,
                      fontSize: 12.0 * s,
                      height: 1.3,
                      fontWeight: FontWeight.w400,
                      shadows: [
                        Shadow(offset: Offset(1.0 * s, 1.0 * s), blurRadius: 5.0 * s, color: Colors.black),
                        Shadow(offset: Offset(-1.0 * s, -1.0 * s), blurRadius: 5.0 * s, color: Colors.black),
                      ],
                    ),
                    maxLines: 3,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

