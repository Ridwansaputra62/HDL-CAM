import 'dart:io';
import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image/image.dart' as img;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';
import 'package:hdl_cam/core/services/location_service.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';
import 'package:hdl_cam/main.dart';
import 'package:hdl_cam/screens/camera_screen.dart';
import 'package:hdl_cam/screens/photo_view_screen.dart';

class _InMemoryAssetLoader extends AssetLoader {
  const _InMemoryAssetLoader();

  @override
  Future<Map<String, dynamic>> load(String path, Locale locale) async {
    return <String, dynamic>{
      'common': {'reset_zoom': 'Reset Zoom', 'cancel': 'Batal', 'delete': 'Hapus'},
      'photo_view': {
        'of': 'dari',
        'tooltip_back': 'Kembali',
        'tooltip_share': 'Bagikan',
        'tooltip_info': 'Info',
        'tooltip_delete': 'Hapus',
      },
    };
  }
}

void main() {
  setUpAll(() async {
    SharedPreferences.setMockInitialValues({});
    await EasyLocalization.ensureInitialized();
    await AppSettingsService.init();
  });

  test('Default first-launch settings use General mode, watermark OFF, and original filter', () {
    expect(BrandAssetService.isActivated, isFalse);
    expect(AppSettingsService.watermarkVisible, isFalse);
    expect(AppSettingsService.cameraFilter, 'original');
    expect(AppSettingsService.cameraExposure, 0.0);
    expect(AppSettingsService.cameraFlashMode, 'off');
    expect(AppSettingsService.cameraCaptureMode, 'FOTO');
    expect(AppSettingsService.cameraLensIsFront, isFalse);
    expect(AppSettingsService.cameraZoom, 1.0);
    expect(
      BrandAssetService.getSplashImageProvider(),
      const AssetImage('assets/images/initial_splash.png'),
    );
  });

  test('LocationService.localizeAddress adapts address for id, en, and zh', () {
    const idSample =
        'Jl. M.H. Thamrin No.1, Kecamatan Menteng, Kota Jakarta Pusat, Daerah Khusus Ibukota Jakarta, Indonesia';
    final enAddr = LocationService.localizeAddress(idSample, 'en');
    expect(enAddr, contains('Menteng District'));
    expect(enAddr, contains('Central Jakarta'));
    expect(enAddr, contains('Special Capital Region of Jakarta'));

    final zhAddr = LocationService.localizeAddress(idSample, 'zh');
    expect(zhAddr, contains('中雅加达'));
    expect(zhAddr, contains('雅加达首都特区'));
    expect(zhAddr, contains('印度尼西亚'));

    final backToId = LocationService.localizeAddress(enAddr, 'id');
    expect(backToId, contains('Kecamatan Menteng'));
    expect(backToId, contains('Jakarta Pusat'));
  });

  testWidgets('HDL-CAM App navigates directly to CameraScreen in General mode', (WidgetTester tester) async {
    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('id'), Locale('en'), Locale('zh')],
        path: 'assets/translations',
        assetLoader: const _InMemoryAssetLoader(),
        fallbackLocale: const Locale('id'),
        startLocale: const Locale('id'),
        child: const HdlCameraApp(),
      ),
    );
    await tester.pump();
    expect(find.byType(HdlCameraApp), findsOneWidget);

    await tester.pump(const Duration(milliseconds: 2100));
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.byType(CameraScreen), findsOneWidget);

    // Replace tree before teardown so CameraScreen's periodic clock timer is cleanly disposed,
    // then advance past LocationService's 3s geocoding timeout so no pending timers remain.
    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 8));
  });

  testWidgets('Gallery PhotoViewScreen supports InteractiveViewer image zoom', (WidgetTester tester) async {
    final samplePhoto = WatermarkedPhoto(
      id: 'test_photo_1',
      path: '${Directory.systemTemp.path}/sample_hdl_test.png',
      dateTaken: DateTime(2026, 12, 18, 8, 30),
      locationText: 'HDL-CAM Test Location',
      branchName: 'HDL-CAM Official',
      fileSize: 10240,
    );

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('id'), Locale('en'), Locale('zh')],
        path: 'assets/translations',
        assetLoader: const _InMemoryAssetLoader(),
        fallbackLocale: const Locale('id'),
        startLocale: const Locale('id'),
        child: Builder(
          builder: (context) => MaterialApp(
            localizationsDelegates: context.localizationDelegates,
            supportedLocales: context.supportedLocales,
            locale: context.locale,
            home: PhotoViewScreen(
              photos: [samplePhoto],
              initialIndex: 0,
              onDelete: () {},
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.byType(InteractiveViewer), findsOneWidget);
    expect(find.text('1.0x'), findsOneWidget);

    await tester.tap(find.byIcon(Icons.zoom_in_rounded));
    await tester.pumpAndSettle();
    expect(find.text('1.8x'), findsOneWidget);
  });

  test('User camera, collage, and template settings persist across app re-initialization', () async {
    await AppSettingsService.setCameraFilter('vivid');
    await AppSettingsService.setCameraExposure(0.8);
    await AppSettingsService.setCameraFlashMode('torch');
    await AppSettingsService.setCameraCaptureMode('VIDEO');
    await AppSettingsService.setCameraLensIsFront(true);
    await AppSettingsService.setCameraZoom(2.5);
    await AppSettingsService.setCameraAspectRatio('4:3');
    await AppSettingsService.setWatermarkVisible(true);

    await AppSettingsService.setCollageShowFooter(false);
    await AppSettingsService.setCollageTitleText('Custom Collage Title');
    await AppSettingsService.setCollageSubtitleText('Custom Collage Sub');
    await AppSettingsService.setCollageDescriptionText('Custom Collage Desc');
    await AppSettingsService.setCollageTitleFontSize(92.0);
    await AppSettingsService.setCollageSubtitleFontSize(55.0);
    await AppSettingsService.setCollageDescriptionFontSize(40.0);

    await AppSettingsService.setTemplateTitleText('Custom Template Title');
    await AppSettingsService.setTemplateSubtitleText('Custom Template Sub');
    await AppSettingsService.setTemplateDescriptionText('Custom Template Desc');
    await AppSettingsService.setTemplateTitleFontSize(88.0);
    await AppSettingsService.setTemplateSubtitleFontSize(50.0);
    await AppSettingsService.setTemplateDescriptionFontSize(38.0);

    // Simulate closing and reopening the app
    await AppSettingsService.init();

    expect(AppSettingsService.cameraFilter, 'vivid');
    expect(AppSettingsService.cameraExposure, 0.8);
    expect(AppSettingsService.cameraFlashMode, 'torch');
    expect(AppSettingsService.cameraCaptureMode, 'VIDEO');
    expect(AppSettingsService.cameraLensIsFront, isTrue);
    expect(AppSettingsService.cameraZoom, 2.5);
    expect(AppSettingsService.cameraAspectRatio, '4:3');
    expect(AppSettingsService.watermarkVisible, isTrue);

    expect(AppSettingsService.collageShowFooter, isFalse);
    expect(AppSettingsService.collageTitleText, 'Custom Collage Title');
    expect(AppSettingsService.collageSubtitleText, 'Custom Collage Sub');
    expect(AppSettingsService.collageDescriptionText, 'Custom Collage Desc');
    expect(AppSettingsService.collageTitleFontSize, 92.0);
    expect(AppSettingsService.collageSubtitleFontSize, 55.0);
    expect(AppSettingsService.collageDescriptionFontSize, 40.0);

    expect(AppSettingsService.templateTitleText, 'Custom Template Title');
    expect(AppSettingsService.templateSubtitleText, 'Custom Template Sub');
    expect(AppSettingsService.templateDescriptionText, 'Custom Template Desc');
    expect(AppSettingsService.templateTitleFontSize, 88.0);
    expect(AppSettingsService.templateSubtitleFontSize, 50.0);
    expect(AppSettingsService.templateDescriptionFontSize, 38.0);
  });

  testWidgets('WatermarkService mirrors front camera in portrait and rotates opposite in landscape', (WidgetTester tester) async {
    await tester.runAsync(() async {
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      final docsMockDir = Directory('${Directory.systemTemp.path}/hdl_cam_test_docs_${DateTime.now().millisecondsSinceEpoch}');
      await docsMockDir.create(recursive: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathChannel,
        (MethodCall call) async {
          if (call.method == 'getApplicationDocumentsDirectory') {
            return docsMockDir.path;
          }
          return null;
        },
      );

      // Create 80x160 4-quadrant test image: TL=Red, TR=Green, BL=Blue, BR=Yellow
      final src = img.Image(width: 80, height: 160);
      for (int y = 0; y < 160; y++) {
        for (int x = 0; x < 80; x++) {
          if (y < 80 && x < 40) {
            src.setPixelRgba(x, y, 255, 0, 0, 255); // TL Red
          } else if (y < 80 && x >= 40) {
            src.setPixelRgba(x, y, 0, 255, 0, 255); // TR Green
          } else if (y >= 80 && x < 40) {
            src.setPixelRgba(x, y, 0, 0, 255, 255); // BL Blue
          } else {
            src.setPixelRgba(x, y, 255, 255, 0, 255); // BR Yellow
          }
        }
      }

      final tempInput = File('${Directory.systemTemp.path}/hdl_cam_wm_orient_test.png');
      await tempInput.writeAsBytes(img.encodePng(src), flush: true);

      File? portraitFront;
      File? landscapeFront;
      File? landscapeBack;
      try {
        portraitFront = await WatermarkService.applyWatermarkAndSave(
          imageFile: tempInput,
          locationText: 'Test',
          targetAspectRatio: 0.5,
          orientationDegrees: 0,
          isFrontCamera: true,
          drawWatermark: false,
          saveToPublicGallery: false,
        );
        expect(portraitFront, isNotNull);
        final pfImg = img.decodePng(await portraitFront!.readAsBytes())!;
        // Portrait mirrored: TL becomes Green, TR becomes Red
        final pfTL = pfImg.getPixel(pfImg.width ~/ 4, pfImg.height ~/ 4);
        final pfTR = pfImg.getPixel(pfImg.width * 3 ~/ 4, pfImg.height ~/ 4);
        expect(pfTL.g, greaterThan(200));
        expect(pfTL.r, lessThan(50));
        expect(pfTR.r, greaterThan(200));
        expect(pfTR.g, lessThan(50));

        // Back camera landscapeLeft (270): rotates -90° CCW (TR Green moves to TL, TL Red moves to BL)
        landscapeBack = await WatermarkService.applyWatermarkAndSave(
          imageFile: tempInput,
          locationText: 'Test',
          targetAspectRatio: 0.5,
          orientationDegrees: 270,
          isFrontCamera: false,
          drawWatermark: false,
          saveToPublicGallery: false,
        );
        expect(landscapeBack, isNotNull);
        final lbImg = img.decodePng(await landscapeBack!.readAsBytes())!;
        expect(lbImg.width, greaterThan(lbImg.height));
        final lbTL = lbImg.getPixel(lbImg.width ~/ 4, lbImg.height ~/ 4);
        expect(lbTL.g, greaterThan(200));
        expect(lbTL.r, lessThan(50));

        // Front camera landscapeLeft (270): rotates +90° CW (opposite of back) + mirrors horizontally
        // +90° CW moves BL (Blue) to TL and TL (Red) to TR; horizontal mirror swaps TL<->TR so TL=Red, TR=Blue
        landscapeFront = await WatermarkService.applyWatermarkAndSave(
          imageFile: tempInput,
          locationText: 'Test',
          targetAspectRatio: 0.5,
          orientationDegrees: 270,
          isFrontCamera: true,
          drawWatermark: false,
          saveToPublicGallery: false,
        );
        expect(landscapeFront, isNotNull);
        final lfImg = img.decodePng(await landscapeFront!.readAsBytes())!;
        expect(lfImg.width, greaterThan(lfImg.height));
        final lfTL = lfImg.getPixel(lfImg.width ~/ 4, lfImg.height ~/ 4);
        final lfTR = lfImg.getPixel(lfImg.width * 3 ~/ 4, lfImg.height ~/ 4);
        expect(lfTL.r, greaterThan(200));
        expect(lfTL.g, lessThan(50));
        expect(lfTR.b, greaterThan(200));
      } finally {
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathChannel, null);
        if (tempInput.existsSync()) tempInput.deleteSync();
        if (portraitFront != null && portraitFront.existsSync()) portraitFront.deleteSync();
        if (landscapeBack != null && landscapeBack.existsSync()) landscapeBack.deleteSync();
        if (landscapeFront != null && landscapeFront.existsSync()) landscapeFront.deleteSync();
        if (docsMockDir.existsSync()) docsMockDir.deleteSync(recursive: true);
      }
    });
  });

  testWidgets('WatermarkService stamps semi-transparent gray Hi logo at top-right in store mode', (WidgetTester tester) async {
    await tester.runAsync(() async {
      const pathChannel = MethodChannel('plugins.flutter.io/path_provider');
      final mockDir = Directory('${Directory.systemTemp.path}/hdl_cam_corner_hi_${DateTime.now().millisecondsSinceEpoch}');
      await mockDir.create(recursive: true);
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
        pathChannel,
        (MethodCall call) async {
          if (call.method == 'getApplicationDocumentsDirectory' ||
              call.method == 'getTemporaryDirectory') {
            return mockDir.path;
          }
          return null;
        },
      );

      final logoImg = img.Image(width: 40, height: 40);
      for (int y = 0; y < 40; y++) {
        for (int x = 0; x < 40; x++) {
          // Red square background with white center block (mimics red/white Hi badge)
          final bool isCenter = x >= 12 && x < 28 && y >= 12 && y < 28;
          if (isCenter) {
            logoImg.setPixelRgba(x, y, 255, 255, 255, 255);
          } else {
            logoImg.setPixelRgba(x, y, 220, 20, 30, 255);
          }
        }
      }
      final tempLogo = File('${mockDir.path}/mock_hi_logo.png');
      await tempLogo.writeAsBytes(img.encodePng(logoImg), flush: true);

      final blackPhoto = img.Image(width: 390, height: 520);
      for (int y = 0; y < 520; y++) {
        for (int x = 0; x < 390; x++) {
          blackPhoto.setPixelRgba(x, y, 0, 0, 0, 255);
        }
      }
      final tempPhoto = File('${mockDir.path}/black_photo.png');
      await tempPhoto.writeAsBytes(img.encodePng(blackPhoto), flush: true);

      try {
        // 1. Transparent video overlay PNG: enabled vs disabled
        final overlayOn = await WatermarkService.generateTransparentWatermarkPng(
          targetWidth: 390,
          targetHeight: 520,
          locationText: 'Test Location',
          viewfinderWidth: 390,
          logoAssetPath: '',
          showStoreCornerHiLogo: true,
          storeHiLogoPath: tempLogo.path,
        );
        expect(overlayOn, isNotNull);
        final onImg = img.decodePng(await overlayOn!.readAsBytes())!;
        // Top-right stamp (x=330..374, y=16..60): sampled at (334, 20) -> red-turned-gray semi-transparent
        final trOuter = onImg.getPixel(334, 20);
        expect(trOuter.a, inInclusiveRange(80, 130)); // ~42% of 255
        expect((trOuter.r - trOuter.g).abs(), lessThanOrEqualTo(3));
        expect((trOuter.g - trOuter.b).abs(), lessThanOrEqualTo(3));
        // Top-left remains transparent
        final tlEmpty = onImg.getPixel(20, 20);
        expect(tlEmpty.a, 0);

        final overlayOff = await WatermarkService.generateTransparentWatermarkPng(
          targetWidth: 390,
          targetHeight: 520,
          locationText: 'Test Location',
          viewfinderWidth: 390,
          logoAssetPath: '',
          showStoreCornerHiLogo: false,
          storeHiLogoPath: tempLogo.path,
        );
        expect(overlayOff, isNotNull);
        final offImg = img.decodePng(await overlayOff!.readAsBytes())!;
        expect(offImg.getPixel(334, 20).a, 0);

        // 2. Photo watermark pipeline: top-right gets subtle neutral gray tint over black background
        final photoOut = await WatermarkService.applyWatermarkAndSave(
          imageFile: tempPhoto,
          locationText: 'Test Location',
          targetAspectRatio: 390 / 520,
          viewfinderWidth: 390,
          logoAssetPath: '',
          drawWatermark: true,
          saveToPublicGallery: false,
          showStoreCornerHiLogo: true,
          storeHiLogoPath: tempLogo.path,
        );
        expect(photoOut, isNotNull);
        final photoImg = img.decodePng(await photoOut!.readAsBytes())!;
        // out=810x1080 -> scale=810/390 (~2.077) -> stamp sits at ~(685..777, 33..125)
        final pOuter = photoImg.getPixel(692, 40); // red ring -> ~80 * 0.42 = ~34 neutral gray
        expect(pOuter.r, inInclusiveRange(20, 55));
        expect((pOuter.r - pOuter.g).abs(), lessThanOrEqualTo(3));
        expect((pOuter.g - pOuter.b).abs(), lessThanOrEqualTo(3));
        final pCenter = photoImg.getPixel(731, 79); // white center -> ~230 * 0.42 = ~96 silver gray
        expect(pCenter.r, inInclusiveRange(70, 125));
        expect((pCenter.r - pCenter.g).abs(), lessThanOrEqualTo(3));
        expect((pCenter.g - pCenter.b).abs(), lessThanOrEqualTo(3));
        final pTopLeft = photoImg.getPixel(20, 20);
        expect(pTopLeft.r, 0);
        expect(pTopLeft.g, 0);
        expect(pTopLeft.b, 0);
      } finally {
        WatermarkService.clearLogoCache();
        TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(pathChannel, null);
        if (mockDir.existsSync()) mockDir.deleteSync(recursive: true);
      }
    });
  });

  testWidgets('CameraScreen defaults to 4:3 viewfinder while keeping top bar visible', (WidgetTester tester) async {
    // Ensure default 4:3 is active
    await AppSettingsService.setCameraAspectRatio('4:3');

    // Standard portrait phone viewport (390x800)
    tester.view.physicalSize = const Size(390, 800);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(() {
      tester.view.resetPhysicalSize();
      tester.view.resetDevicePixelRatio();
    });

    await tester.pumpWidget(
      EasyLocalization(
        supportedLocales: const [Locale('id'), Locale('en'), Locale('zh')],
        path: 'assets/translations',
        assetLoader: const _InMemoryAssetLoader(),
        fallbackLocale: const Locale('id'),
        startLocale: const Locale('id'),
        child: const MaterialApp(
          home: CameraScreen(),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 200));

    // Viewfinder keeps full width (390) and 4:3 height (520), positioned below the white top bar
    final clipRectFinder = find.descendant(
      of: find.byType(CameraScreen),
      matching: find.byType(ClipRect),
    );
    expect(clipRectFinder, findsAtLeastNWidgets(1));
    final Size vfSize = tester.getSize(clipRectFinder.first);
    final Offset vfTopLeft = tester.getTopLeft(clipRectFinder.first);
    expect(vfSize.width, 390.0);
    expect(vfSize.height, 520.0);
    expect(vfSize.width / vfSize.height, closeTo(0.75, 0.01));
    expect(vfTopLeft.dy, greaterThan(0.0));

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pump(const Duration(seconds: 8));
  });
}
