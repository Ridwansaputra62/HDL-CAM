import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'dart:io';
import 'dart:ui' as ui;
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:intl/intl.dart';
import 'package:path_provider/path_provider.dart';
import 'package:path/path.dart' as p;

import 'package:hdl_cam/core/services/locale_service.dart';

class WatermarkService {
  static final Map<String, Uint8List> _logoBytesCache = {};

  /// Processes captured image file bytes and bakes the exact TimeMark layout into the final photo.
  /// Uses native Flutter ui.Canvas & TextPainter to guarantee 100% vector-precise match
  /// with the live camera screen preview layout.
  static Future<File?> applyWatermarkAndSave({
    required File imageFile,
    required String locationText,
    double? targetAspectRatio,
    double viewfinderWidth = 390.0,
    double? latitude,
    double? longitude,
    String logoAssetPath = 'assets/images/default_logo.png',
    bool saveToPublicGallery = true,
    List<double>? colorMatrix,
    int orientationDegrees = 0,
  }) async {
    try {
      final Uint8List rawBytes = await imageFile.readAsBytes();

      // Ultra-fast libjpeg-turbo downsampled decode via C++ Skia (instant decode in ~30ms)
      final ui.Codec codec = await ui.instantiateImageCodec(
        rawBytes,
        targetWidth: 1080,
        allowUpscaling: false,
      );
      final ui.FrameInfo frameInfo = await codec.getNextFrame();
      final ui.Image photoUiImage = frameInfo.image;

      final double originalW = photoUiImage.width.toDouble();
      final double originalH = photoUiImage.height.toDouble();

      final bool isLandscape = orientationDegrees == 90 || orientationDegrees == 270;

      final double baseAspect = (targetAspectRatio != null && targetAspectRatio > 0)
          ? targetAspectRatio
          : (originalW / originalH);

      final double aspect = isLandscape
          ? (baseAspect < 1.0 ? 1.0 / baseAspect : baseAspect)
          : (baseAspect > 1.0 ? 1.0 / baseAspect : baseAspect);

      // Target optimized resolution canvas size matching target aspect ratio exactly for instant saving
      const double maxOutputDimension = 1080.0;
      double outW, outH;
      if (isLandscape) {
        outW = maxOutputDimension;
        outH = outW / aspect;
        if (outH > maxOutputDimension) {
          outH = maxOutputDimension;
          outW = outH * aspect;
        }
      } else {
        outH = maxOutputDimension;
        outW = outH * aspect;
        if (outW > maxOutputDimension) {
          outW = maxOutputDimension;
          outH = outW / aspect;
        }
      }

      final Rect dstRect = Rect.fromLTWH(0, 0, outW, outH);

      // 3. Setup ui.Canvas & PictureRecorder
      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder, dstRect);

      // Draw cropped camera photo on canvas with optional beauty / enhancement color filter
      final Paint photoPaint = Paint()..filterQuality = ui.FilterQuality.high;
      if (colorMatrix != null) {
        photoPaint.colorFilter = ColorFilter.matrix(colorMatrix);
      }

      final bool photoIsPortrait = originalH >= originalW;

      if (isLandscape && photoIsPortrait) {
        // Skia rotates the portrait photo 90° so it matches the landscape canvas orientation
        final double effAspect = originalH / originalW;
        double srcW, srcH, srcX, srcY;

        if (effAspect > aspect) {
          final double cropH = originalW * aspect;
          srcW = originalW;
          srcH = cropH;
          srcX = 0;
          srcY = (originalH - cropH) / 2.0;
        } else {
          final double cropW = originalH / aspect;
          srcW = cropW;
          srcH = originalH;
          srcX = (originalW - cropW) / 2.0;
          srcY = 0;
        }

        canvas.save();
        canvas.translate(outW / 2.0, outH / 2.0);
        if (orientationDegrees == 270) {
          canvas.rotate(-3.141592653589793 / 2.0); // -90° counter-clockwise (landscapeLeft)
        } else {
          canvas.rotate(3.141592653589793 / 2.0); // +90° clockwise (landscapeRight)
        }
        final Rect rotatedDst = Rect.fromCenter(
          center: Offset.zero,
          width: outH,
          height: outW,
        );
        canvas.drawImageRect(photoUiImage, Rect.fromLTWH(srcX, srcY, srcW, srcH), rotatedDst, photoPaint);
        canvas.restore();
      } else {
        final double rawAspect = originalW / originalH;
        double srcW = originalW;
        double srcH = originalH;
        double srcX = 0;
        double srcY = 0;

        if (rawAspect > aspect) {
          srcW = originalH * aspect;
          srcX = (originalW - srcW) / 2.0;
        } else {
          srcH = originalW / aspect;
          srcY = (originalH - srcH) / 2.0;
        }

        if (orientationDegrees == 180) {
          canvas.save();
          canvas.translate(outW / 2.0, outH / 2.0);
          canvas.rotate(3.141592653589793);
          final Rect centeredDst = Rect.fromCenter(
            center: Offset.zero,
            width: outW,
            height: outH,
          );
          canvas.drawImageRect(photoUiImage, Rect.fromLTWH(srcX, srcY, srcW, srcH), centeredDst, photoPaint);
          canvas.restore();
        } else {
          canvas.drawImageRect(photoUiImage, Rect.fromLTWH(srcX, srcY, srcW, srcH), dstRect, photoPaint);
        }
      }

      // 4. Calculate scale factor relative to viewfinder screen width
      final double scale = (isLandscape ? outH : outW) / (viewfinderWidth > 0 ? viewfinderWidth : 390.0);

      // Layout constants matching CameraScreen preview 1:1
      final double marginL = 16.0 * scale;
      final double marginB = 24.0 * scale;
      final bool hasLogo = logoAssetPath.isNotEmpty;
      final bool isHiLogo = hasLogo && (logoAssetPath.contains('hi_logo') || logoAssetPath.contains('default_logo1') || logoAssetPath.contains('hdl_logo_2'));
      final bool isPanda1 = hasLogo && (logoAssetPath.contains('mascot_1') || logoAssetPath.contains('panda1') || logoAssetPath.contains('hdl_panda_1') || logoAssetPath.contains('hdl_panda.'));
      final bool isPanda2 = hasLogo && (logoAssetPath.contains('mascot_2') || logoAssetPath.contains('panda2') || logoAssetPath.contains('hdl_panda_2') || logoAssetPath.contains('hdl_panda2'));
      final bool isMascotLogo = isPanda1 || isPanda2;
      final bool isStandardLogo = hasLogo && !isHiLogo && !isMascotLogo;
      final double logoTargetHeight = !hasLogo
          ? 0.0
          : (isHiLogo
              ? (112.0 * scale)
              : (isMascotLogo
                  ? (110.0 * scale)
                  : (120.0 * scale)));
      final double rightConstraintWidth = (viewfinderWidth - 16.0 - 74.0) * scale;

      final DateTime now = DateTime.now();
      final String timeStr = DateFormat('HH:mm').format(now);
      final String dateStr = DateFormat('dd/MM/yyyy').format(now);
      final String dayStr = LocaleService.dayName(now);

      // Prepare Address Painter
      final TextPainter addressPainter = TextPainter(
        text: TextSpan(
          text: locationText,
          style: TextStyle(
            fontFamily: GoogleFonts.inter().fontFamily,
            fontSize: 12.0 * scale,
            height: 1.3,
            fontWeight: FontWeight.w400,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 5.0 * scale, color: Colors.black),
              Shadow(offset: Offset(-1.0 * scale, -1.0 * scale), blurRadius: 5.0 * scale, color: Colors.black),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        maxLines: 3,
      );
      addressPainter.layout(maxWidth: rightConstraintWidth > 100 ? rightConstraintWidth : (outW * 0.7));

      // Prepare Time Painter
      final TextPainter timePainter = TextPainter(
        text: TextSpan(
          text: timeStr,
          style: TextStyle(
            fontFamily: GoogleFonts.outfit().fontFamily,
            fontSize: 38.0 * scale,
            fontWeight: FontWeight.bold,
            letterSpacing: -1.0 * scale,
            height: 1.0,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 5.0 * scale, color: Colors.black54),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      timePainter.layout();

      // Prepare Date Painter
      final TextPainter datePainter = TextPainter(
        text: TextSpan(
          text: dateStr,
          style: TextStyle(
            fontFamily: GoogleFonts.outfit().fontFamily,
            fontSize: 13.0 * scale,
            fontWeight: FontWeight.w600,
            height: 1.1,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 4.0 * scale, color: Colors.black54),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      datePainter.layout();

      // Prepare Day Painter
      final TextPainter dayPainter = TextPainter(
        text: TextSpan(
          text: dayStr,
          style: TextStyle(
            fontFamily: GoogleFonts.inter().fontFamily,
            fontSize: 12.0 * scale,
            fontWeight: FontWeight.w500,
            height: 1.1,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 4.0 * scale, color: Colors.black54),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      dayPainter.layout();
      // Total width of Time, Divider (17.5*scale) and Date/Day
      final double dateColW = datePainter.width > dayPainter.width ? datePainter.width : dayPainter.width;
      final double timeDateTotalWidth = timePainter.width + (17.5 * scale) + dateColW;

      // Prepare Logo Image
      ui.Image? logoUiImage;
      double logoW = logoTargetHeight * 1.5;
      if (hasLogo) {
        try {
          Uint8List? logoBytes = _logoBytesCache[logoAssetPath];
          if (logoBytes == null) {
            final file = File(logoAssetPath);
            if (file.existsSync()) {
              logoBytes = await file.readAsBytes();
            } else {
              final ByteData logoData = await rootBundle.load(logoAssetPath);
              logoBytes = logoData.buffer.asUint8List();
            }
            _logoBytesCache[logoAssetPath] = logoBytes;
          }
          final ui.Codec logoCodec = await ui.instantiateImageCodec(logoBytes);
          final ui.FrameInfo logoFrame = await logoCodec.getNextFrame();
          logoUiImage = logoFrame.image;
          if (isStandardLogo) {
            logoW = timeDateTotalWidth;
          } else {
            double calcH = logoTargetHeight;
            logoW = logoUiImage.width.toDouble() * (calcH / logoUiImage.height.toDouble());
            if (logoW > rightConstraintWidth && rightConstraintWidth > 0) {
              calcH = rightConstraintWidth * (logoUiImage.height.toDouble() / logoUiImage.width.toDouble());
              logoW = rightConstraintWidth;
            }
          }
        } catch (logoErr) {
          debugPrint('Logo load error: $logoErr');
        }
      }

      // Calculate vertical Y offsets from canvas bottom (matching Column layout)
      final double addressY = outH - marginB - addressPainter.height;
      final double dateTimeBlockHeight = timePainter.height > (datePainter.height + 2.0 * scale + dayPainter.height)
          ? timePainter.height
          : (datePainter.height + 2.0 * scale + dayPainter.height);

      final double timeDateY = addressY - (4.0 * scale) - dateTimeBlockHeight;
      final double actualH = (hasLogo && logoUiImage != null)
          ? (isStandardLogo
              ? (logoW * (logoUiImage.height.toDouble() / logoUiImage.width.toDouble()))
              : ((logoUiImage.width.toDouble() * (logoTargetHeight / logoUiImage.height.toDouble()) > rightConstraintWidth && rightConstraintWidth > 0)
                  ? (rightConstraintWidth * (logoUiImage.height.toDouble() / logoUiImage.width.toDouble()))
                  : logoTargetHeight))
          : logoTargetHeight;
      final double customScale = AppSettingsService.getLogoScaleFor(logoAssetPath);
      final double customOffX = AppSettingsService.getLogoOffsetXFor(logoAssetPath) * scale;
      final double customOffY = AppSettingsService.getLogoOffsetYFor(logoAssetPath) * scale;
      final double gap = isStandardLogo
          ? (2.0 * scale)
          : (isHiLogo ? (4.0 * scale) : (4.0 * scale));
      final double logoBottomY = timeDateY - (gap * customScale);

      // 5. Draw Watermark Components on Canvas
      if (hasLogo && logoUiImage != null) {
        final double baseLogoX = isStandardLogo
            ? marginL
            : (isHiLogo
                ? marginL
                : (isPanda2
                    ? (marginL + (8.0 * scale))
                    : marginL));
        final double scaledW = logoW * customScale;
        final double scaledH = actualH * customScale;
        final double finalLogoX = baseLogoX + customOffX;
        final double finalLogoY = logoBottomY - scaledH + customOffY;

        final Rect srcRect = Rect.fromLTWH(0, 0, logoUiImage.width.toDouble(), logoUiImage.height.toDouble());
        final Rect dstRect = Rect.fromLTWH(finalLogoX, finalLogoY, scaledW, scaledH);

        // Add white shadow for Panda 1 and Panda 2
        if (isMascotLogo) {
          final Paint shadowPaint = Paint()
            ..filterQuality = ui.FilterQuality.high
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 3.5 * scale, sigmaY: 3.5 * scale)
            ..colorFilter = const ColorFilter.mode(Colors.white, BlendMode.srcATop);
          final Rect shadowDstRect = Rect.fromLTWH(finalLogoX, finalLogoY, scaledW, scaledH);
          canvas.drawImageRect(logoUiImage, srcRect, shadowDstRect, shadowPaint);
        }

        canvas.drawImageRect(
          logoUiImage,
          srcRect,
          dstRect,
          Paint()..filterQuality = ui.FilterQuality.high,
        );
      }

      // Draw Time & Date Block with custom scale and offset
      final double customTimeScale = AppSettingsService.timeScale;
      final double customTimeOffX = AppSettingsService.timeOffsetX * scale;
      final double customTimeOffY = AppSettingsService.timeOffsetY * scale;

      canvas.save();
      final double timeCenterOffsetY = (dateTimeBlockHeight * (1.0 - customTimeScale) / 2.0);
      canvas.translate(marginL + customTimeOffX, timeDateY + customTimeOffY + timeCenterOffsetY);
      if (customTimeScale != 1.0) {
        canvas.scale(customTimeScale, customTimeScale);
      }

      timePainter.paint(canvas, Offset.zero);

      final double dividerX = timePainter.width + (8.0 * scale);
      final double dividerY = (4.0 * scale);
      final double dividerH = 30.0 * scale;
      canvas.drawRect(
        Rect.fromLTWH(dividerX, dividerY, 1.5 * scale, dividerH),
        Paint()..color = Colors.white.withOpacity(0.8),
      );

      final double dateX = dividerX + (1.5 * scale) + (8.0 * scale);
      final double dateY = (2.0 * scale);
      datePainter.paint(canvas, Offset(dateX, dateY));

      final double dayY = dateY + datePainter.height + (2.0 * scale);
      dayPainter.paint(canvas, Offset(dateX, dayY));
      canvas.restore();

      // Draw Address with custom scale and offset
      final double customLocScale = AppSettingsService.locationScale;
      final double customLocOffX = AppSettingsService.locationOffsetX * scale;
      final double customLocOffY = AppSettingsService.locationOffsetY * scale;

      canvas.save();
      final double locCenterOffsetY = (addressPainter.height * (1.0 - customLocScale) / 2.0);
      canvas.translate(marginL + customLocOffX, addressY + customLocOffY + locCenterOffsetY);
      if (customLocScale != 1.0) {
        canvas.scale(customLocScale, customLocScale);
      }
      addressPainter.paint(canvas, Offset.zero);
      canvas.restore();


      final ui.Picture picture = recorder.endRecording();
      final ui.Image finalUiImage = await picture.toImage(outW.toInt(), outH.toInt());
      final ByteData? pngBytes = await finalUiImage.toByteData(format: ui.ImageByteFormat.png);
      finalUiImage.dispose();
      picture.dispose();
      photoUiImage.dispose();
      logoUiImage?.dispose();

      if (pngBytes == null) return null;
      final Uint8List finalBytes = pngBytes.buffer.asUint8List();

      // 7. Save file to app local storage directory
      final Directory targetDir = await getHdlCameraDirectory();
      final String fileName = 'HDL_${DateFormat('yyyyMMdd_HHmm').format(now)}_${now.millisecond}.png';
      final String targetPath = p.join(targetDir.path, fileName);

      final File savedFile = File(targetPath);
      await savedFile.writeAsBytes(finalBytes);

      debugPrint('Saved 100% screen-matched vector watermarked photo to: $targetPath');

      // 8. Save image to device public gallery asynchronously in background (fire-and-forget, non-blocking)
      if (saveToPublicGallery) {
        Gal.putImage(savedFile.path, album: 'HDL-CAM').catchError((galError) {
          debugPrint('Gal save notification: $galError');
        });
      }

      return savedFile;
    } catch (e) {
      debugPrint('Error applying watermark: $e');
      return null;
    }
  }

  /// Generates a transparent PNG image containing ONLY the watermark layer,
  /// perfectly scaled to [targetWidth] x [targetHeight] matching the live camera viewfinder.
  static Future<File?> generateTransparentWatermarkPng({
    required double targetWidth,
    required double targetHeight,
    required String locationText,
    double viewfinderWidth = 390.0,
    String logoAssetPath = 'assets/images/default_logo.png',
    DateTime? customDateTime,
    int orientationDegrees = 0,
  }) async {
    try {
      final double outW = targetWidth;
      final double outH = targetHeight;

      final ui.PictureRecorder recorder = ui.PictureRecorder();
      final Canvas canvas = Canvas(recorder, Rect.fromLTWH(0, 0, outW, outH));

      final bool isLandscape = outW > outH;
      final double baseScale = (isLandscape ? outH : outW) / (viewfinderWidth > 0 ? viewfinderWidth : 390.0);
      final double scale = baseScale;

      // Margins matching camera viewfinder frame 1:1
      final double marginL = 16.0 * scale;
      final double marginB = 24.0 * scale;
      final bool hasLogo = logoAssetPath.isNotEmpty;
      final bool isHiLogo = hasLogo && (logoAssetPath.contains('hi_logo') || logoAssetPath.contains('default_logo1') || logoAssetPath.contains('hdl_logo_2'));
      final bool isPanda1 = hasLogo && (logoAssetPath.contains('mascot_1') || logoAssetPath.contains('panda1') || logoAssetPath.contains('hdl_panda_1') || logoAssetPath.contains('hdl_panda.'));
      final bool isPanda2 = hasLogo && (logoAssetPath.contains('mascot_2') || logoAssetPath.contains('panda2') || logoAssetPath.contains('hdl_panda_2') || logoAssetPath.contains('hdl_panda2'));
      final bool isMascotLogo = isPanda1 || isPanda2;
      final bool isStandardLogo = hasLogo && !isHiLogo && !isMascotLogo;
      final double logoTargetHeight = !hasLogo
          ? 0.0
          : (isHiLogo
              ? (112.0 * scale)
              : (isMascotLogo
                  ? (110.0 * scale)
                  : (120.0 * scale)));
      final double rightConstraintWidth = isLandscape
          ? (outW * 0.6)
          : ((viewfinderWidth - 16.0 - 74.0) * scale);

      final DateTime now = customDateTime ?? DateTime.now();
      final String timeStr = DateFormat('HH:mm').format(now);
      final String dateStr = DateFormat('dd/MM/yyyy').format(now);
      final String dayStr = LocaleService.dayName(now);

      // Prepare Address Painter
      final TextPainter addressPainter = TextPainter(
        text: TextSpan(
          text: locationText,
          style: TextStyle(
            fontFamily: GoogleFonts.inter().fontFamily,
            fontSize: 12.0 * scale,
            height: 1.3,
            fontWeight: FontWeight.w400,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 5.0 * scale, color: Colors.black),
              Shadow(offset: Offset(-1.0 * scale, -1.0 * scale), blurRadius: 5.0 * scale, color: Colors.black),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
        maxLines: 3,
      );
      addressPainter.layout(maxWidth: rightConstraintWidth > 100 ? rightConstraintWidth : (outW * 0.7));

      // Prepare Time Painter
      final TextPainter timePainter = TextPainter(
        text: TextSpan(
          text: timeStr,
          style: TextStyle(
            fontFamily: GoogleFonts.outfit().fontFamily,
            fontSize: 38.0 * scale,
            fontWeight: FontWeight.bold,
            letterSpacing: -1.0 * scale,
            height: 1.0,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 5.0 * scale, color: Colors.black54),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      timePainter.layout();

      // Prepare Date Painter
      final TextPainter datePainter = TextPainter(
        text: TextSpan(
          text: dateStr,
          style: TextStyle(
            fontFamily: GoogleFonts.outfit().fontFamily,
            fontSize: 13.0 * scale,
            fontWeight: FontWeight.w600,
            height: 1.1,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 4.0 * scale, color: Colors.black54),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      datePainter.layout();

      // Prepare Day Painter
      final TextPainter dayPainter = TextPainter(
        text: TextSpan(
          text: dayStr,
          style: TextStyle(
            fontFamily: GoogleFonts.inter().fontFamily,
            fontSize: 12.0 * scale,
            fontWeight: FontWeight.w500,
            height: 1.1,
            color: Colors.white,
            shadows: [
              Shadow(offset: Offset(1.0 * scale, 1.0 * scale), blurRadius: 4.0 * scale, color: Colors.black54),
            ],
          ),
        ),
        textDirection: ui.TextDirection.ltr,
      );
      dayPainter.layout();
      // Total width of Time, Divider (17.5*scale) and Date/Day
      final double dateColW = datePainter.width > dayPainter.width ? datePainter.width : dayPainter.width;
      final double timeDateTotalWidth = timePainter.width + (17.5 * scale) + dateColW;

      // Prepare Logo Image
      ui.Image? logoUiImage;
      double logoW = logoTargetHeight * 1.5;
      if (hasLogo) {
        try {
          Uint8List logoBytes;
          final file = File(logoAssetPath);
          if (file.existsSync()) {
            logoBytes = await file.readAsBytes();
          } else {
            final ByteData logoData = await rootBundle.load(logoAssetPath);
            logoBytes = logoData.buffer.asUint8List();
          }
          final ui.Codec logoCodec = await ui.instantiateImageCodec(logoBytes);
          final ui.FrameInfo logoFrame = await logoCodec.getNextFrame();
          logoUiImage = logoFrame.image;
          if (isStandardLogo) {
            logoW = timeDateTotalWidth;
          } else {
            double calcH = logoTargetHeight;
            logoW = logoUiImage.width.toDouble() * (calcH / logoUiImage.height.toDouble());
            if (logoW > rightConstraintWidth && rightConstraintWidth > 0) {
              calcH = rightConstraintWidth * (logoUiImage.height.toDouble() / logoUiImage.width.toDouble());
              logoW = rightConstraintWidth;
            }
          }
        } catch (logoErr) {
          debugPrint('Logo load error: $logoErr');
        }
      }

      // Vertical layout offsets from bottom
      final double addressY = outH - marginB - addressPainter.height;
      final double dateTimeBlockHeight = timePainter.height > (datePainter.height + 2.0 * scale + dayPainter.height)
          ? timePainter.height
          : (datePainter.height + 2.0 * scale + dayPainter.height);

      final double timeDateY = addressY - (4.0 * scale) - dateTimeBlockHeight;
      final double actualH = (hasLogo && logoUiImage != null)
          ? (isStandardLogo
              ? (logoW * (logoUiImage.height.toDouble() / logoUiImage.width.toDouble()))
              : ((logoUiImage.width.toDouble() * (logoTargetHeight / logoUiImage.height.toDouble()) > rightConstraintWidth && rightConstraintWidth > 0)
                  ? (rightConstraintWidth * (logoUiImage.height.toDouble() / logoUiImage.width.toDouble()))
                  : logoTargetHeight))
          : logoTargetHeight;
      final double customScale = AppSettingsService.getLogoScaleFor(logoAssetPath);
      final double customOffX = AppSettingsService.getLogoOffsetXFor(logoAssetPath) * scale;
      final double customOffY = AppSettingsService.getLogoOffsetYFor(logoAssetPath) * scale;
      final double gap = isStandardLogo
          ? (2.0 * scale)
          : (isHiLogo ? (4.0 * scale) : (4.0 * scale));
      final double logoBottomY = timeDateY - (gap * customScale);

      // 5. Draw Watermark Components on Canvas
      if (hasLogo && logoUiImage != null) {
        final double baseLogoX = isStandardLogo
            ? marginL
            : (isHiLogo
                ? marginL
                : (isPanda2
                    ? (marginL + (8.0 * scale))
                    : marginL));
        final double scaledW = logoW * customScale;
        final double scaledH = actualH * customScale;
        final double finalLogoX = baseLogoX + customOffX;
        final double finalLogoY = logoBottomY - scaledH + customOffY;

        final Rect srcRect = Rect.fromLTWH(0, 0, logoUiImage.width.toDouble(), logoUiImage.height.toDouble());
        final Rect dstRect = Rect.fromLTWH(finalLogoX, finalLogoY, scaledW, scaledH);

        // Add white shadow for Panda 1 and Panda 2
        if (isMascotLogo) {
          final Paint shadowPaint = Paint()
            ..filterQuality = ui.FilterQuality.high
            ..imageFilter = ui.ImageFilter.blur(sigmaX: 3.5 * scale, sigmaY: 3.5 * scale)
            ..colorFilter = const ColorFilter.mode(Colors.white, BlendMode.srcATop);
          final Rect shadowDstRect = Rect.fromLTWH(finalLogoX, finalLogoY, scaledW, scaledH);
          canvas.drawImageRect(logoUiImage, srcRect, shadowDstRect, shadowPaint);
        }

        canvas.drawImageRect(
          logoUiImage,
          srcRect,
          dstRect,
          Paint()..filterQuality = ui.FilterQuality.high,
        );
      }

      // Draw Time & Date Block with custom scale and offset
      final double customTimeScale = AppSettingsService.timeScale;
      final double customTimeOffX = AppSettingsService.timeOffsetX * scale;
      final double customTimeOffY = AppSettingsService.timeOffsetY * scale;

      canvas.save();
      final double timeCenterOffsetY = (dateTimeBlockHeight * (1.0 - customTimeScale) / 2.0);
      canvas.translate(marginL + customTimeOffX, timeDateY + customTimeOffY + timeCenterOffsetY);
      if (customTimeScale != 1.0) {
        canvas.scale(customTimeScale, customTimeScale);
      }

      timePainter.paint(canvas, Offset.zero);

      final double dividerX = timePainter.width + (8.0 * scale);
      final double dividerY = (4.0 * scale);
      final double dividerH = 30.0 * scale;
      canvas.drawRect(
        Rect.fromLTWH(dividerX, dividerY, 1.5 * scale, dividerH),
        Paint()..color = Colors.white.withOpacity(0.8),
      );

      final double dateX = dividerX + (1.5 * scale) + (8.0 * scale);
      final double dateY = (2.0 * scale);
      datePainter.paint(canvas, Offset(dateX, dateY));

      final double dayY = dateY + datePainter.height + (2.0 * scale);
      dayPainter.paint(canvas, Offset(dateX, dayY));
      canvas.restore();

      // Draw Address with custom scale and offset
      final double customLocScale = AppSettingsService.locationScale;
      final double customLocOffX = AppSettingsService.locationOffsetX * scale;
      final double customLocOffY = AppSettingsService.locationOffsetY * scale;

      canvas.save();
      final double locCenterOffsetY = (addressPainter.height * (1.0 - customLocScale) / 2.0);
      canvas.translate(marginL + customLocOffX, addressY + customLocOffY + locCenterOffsetY);
      if (customLocScale != 1.0) {
        canvas.scale(customLocScale, customLocScale);
      }
      addressPainter.paint(canvas, Offset.zero);
      canvas.restore();


      final ui.Picture picture = recorder.endRecording();
      final ui.Image finalUiImage = await picture.toImage(outW.toInt(), outH.toInt());
      final ByteData? pngBytes = await finalUiImage.toByteData(format: ui.ImageByteFormat.png);
      finalUiImage.dispose();
      picture.dispose();
      logoUiImage?.dispose();

      if (pngBytes == null) return null;

      final Directory tempDir = await getTemporaryDirectory();
      final String tempPath = p.join(tempDir.path, 'video_wm_${DateTime.now().millisecondsSinceEpoch}.png');
      final File tempFile = File(tempPath);
      await tempFile.writeAsBytes(pngBytes.buffer.asUint8List());

      return tempFile;
    } catch (e) {
      debugPrint('Error generating transparent watermark PNG: $e');
      return null;
    }
  }

  /// Get dedicated local directory for storing HDL-CAM photos.
  static Future<Directory> getHdlCameraDirectory() async {
    final Directory baseDir = await getApplicationDocumentsDirectory();
    final Directory hdlDir = Directory(p.join(baseDir.path, 'HDL-CAM'));
    if (!hdlDir.existsSync()) {
      hdlDir.createSync(recursive: true);
    }
    return hdlDir;
  }
}
