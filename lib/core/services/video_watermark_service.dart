import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:gal/gal.dart';
import 'package:intl/intl.dart';
import 'package:path/path.dart' as p;
import 'package:hdl_cam/core/services/watermark_service.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/ffprobe_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';

class VideoWatermarkService {
  static const MethodChannel _channel = MethodChannel('com.hdl.hdl_cam/video_watermark');

  /// Applies aspect-ratio crop and transparent watermark overlay to the recorded video,
  /// matching the live camera viewfinder frame 1:1.
  /// Saves the final video to the dedicated HdlCamera directory and device gallery.
  static Future<File?> applyWatermarkAndSave({
    required File inputVideoFile,
    required String locationText,
    double targetAspectRatio = 3 / 4,
    double viewfinderWidth = 390.0,
    String logoAssetPath = 'assets/images/default_logo.png',
    bool isWatermarkVisible = true,
    bool saveToPublicGallery = true,
    int orientationDegrees = 0,
    bool isFrontCamera = false,
  }) async {
    File? watermarkPngFile;
    try {
      if (!inputVideoFile.existsSync()) {
        debugPrint('Input video file does not exist: ${inputVideoFile.path}');
        return null;
      }

      // 1. Get real video resolution to match photo aspect ratio crop and pixel scale 1:1
      double videoW = 1080.0;
      double videoH = 1920.0;
      try {
        final Map<dynamic, dynamic>? dims = await _channel.invokeMethod('getVideoDimensions', {
          'inputPath': inputVideoFile.path,
        });
        if (dims != null) {
          final int? w = dims['width'] as int?;
          final int? h = dims['height'] as int?;
          if (w != null && h != null && w > 0 && h > 0) {
            videoW = w.toDouble();
            videoH = h.toDouble();
          }
        }
      } catch (dimErr) {
        debugPrint('Could not retrieve video dimensions: $dimErr');
      }

      // 2. Calculate target crop dimensions matching live camera viewfinder BoxFit.cover exactly
      final bool isLandscape = orientationDegrees == 90 || orientationDegrees == 270;
      final double effectiveRatio = isLandscape
          ? (targetAspectRatio < 1.0 ? 1.0 / targetAspectRatio : targetAspectRatio)
          : (targetAspectRatio > 1.0 ? 1.0 / targetAspectRatio : targetAspectRatio);

      final double rawAspect = videoW / videoH;
      double cropW = videoW;
      double cropH = videoH;

      if (rawAspect > effectiveRatio) {
        // Raw video wider than target aspect ratio -> crop width
        cropW = videoH * effectiveRatio;
        cropH = videoH;
      } else {
        // Raw video taller than target aspect ratio -> crop height
        cropW = videoW;
        cropH = videoW / effectiveRatio;
      }

      // Hardware H.264 encoders require 16-pixel macroblock alignment to prevent monochrome edge artifacts
      if (cropW > 1072.0) {
        final double factor = 1072.0 / cropW;
        cropW = 1072.0;
        cropH = cropH * factor;
      }
      final int targetWidth = ((cropW / 16.0).round() * 16).clamp(16, 1072).toInt();
      final int targetHeight = ((cropH / 16.0).round() * 16).clamp(16, 1920).toInt();

      // 3. Generate exact transparent watermark PNG with 1:1 scale relative to viewfinder matching photo
      if (isWatermarkVisible) {
        watermarkPngFile = await WatermarkService.generateTransparentWatermarkPng(
          targetWidth: targetWidth.toDouble(),
          targetHeight: targetHeight.toDouble(),
          locationText: locationText,
          viewfinderWidth: viewfinderWidth > 0 ? viewfinderWidth : 390.0,
          logoAssetPath: logoAssetPath,
          orientationDegrees: orientationDegrees,
        );
      }

      // Output destination in HdlCamera storage directory
      final Directory targetDir = await WatermarkService.getHdlCameraDirectory();
      final DateTime now = DateTime.now();
      final String fileName = 'HDL_VID_${DateFormat('yyyyMMdd_HHmm').format(now)}_${now.millisecond}.mp4';
      final String targetOutputPath = p.join(targetDir.path, fileName);

      debugPrint('Processing video watermark: input=${inputVideoFile.path}, output=$targetOutputPath, targetSize=${targetWidth}x$targetHeight');

      // Call native AndroidX Media3 Transformer pipeline (with FFmpegKit cross-platform fallback)
      File? savedVideo;
      try {
        final String? resultPath = await _channel.invokeMethod<String>('applyVideoWatermark', {
          'inputPath': inputVideoFile.path,
          'outputPath': targetOutputPath,
          'watermarkPngPath': watermarkPngFile?.path,
          'targetAspectRatio': targetAspectRatio,
          'targetWidth': targetWidth,
          'targetHeight': targetHeight,
          'viewfinderWidth': viewfinderWidth > 0 ? viewfinderWidth : 390.0,
          'locationText': locationText,
          'logoAssetPath': logoAssetPath,
          'isWatermarkVisible': isWatermarkVisible,
          'isFrontCamera': isFrontCamera,
        });
        final String finalPath = resultPath ?? targetOutputPath;
        final File candidate = File(finalPath);
        if (candidate.existsSync() && candidate.lengthSync() > 1000) {
          savedVideo = candidate;
        }
      } catch (nativeErr) {
        debugPrint('Native applyVideoWatermark unavailable or failed ($nativeErr), trying FFmpegKit...');
      }

      if (savedVideo == null) {
        final int overscanW = (((targetWidth * 1.015) / 2.0).ceil() * 2);
        final int overscanH = (((targetHeight * 1.015) / 2.0).ceil() * 2);
        final String flipPrefix = isFrontCamera ? 'hflip,' : '';
        final List<String> ffArgs = ['-i', inputVideoFile.path];
        if (watermarkPngFile != null && watermarkPngFile.existsSync()) {
          ffArgs.addAll([
            '-i',
            watermarkPngFile.path,
            '-filter_complex',
            '[0:v]${flipPrefix}scale=$overscanW:$overscanH:force_original_aspect_ratio=increase,crop=$targetWidth:$targetHeight[cropped];[cropped][1:v]overlay=0:0[outv]',
            '-map',
            '[outv]',
            '-map',
            '0:a?',
          ]);
        } else {
          ffArgs.addAll([
            '-vf',
            '${flipPrefix}scale=$overscanW:$overscanH:force_original_aspect_ratio=increase,crop=$targetWidth:$targetHeight',
          ]);
        }
        ffArgs.addAll([
          '-c:v',
          'libx264',
          '-preset',
          'ultrafast',
          '-crf',
          '23',
          '-pix_fmt',
          'yuv420p',
          '-c:a',
          'aac',
          '-b:a',
          '128k',
          '-movflags',
          '+faststart',
          '-y',
          targetOutputPath,
        ]);
        final ffSession = await FFmpegKit.executeWithArguments(ffArgs);
        final ffCode = await ffSession.getReturnCode();
        final File candidate = File(targetOutputPath);
        if (ReturnCode.isSuccess(ffCode) && candidate.existsSync() && candidate.lengthSync() > 1000) {
          savedVideo = candidate;
          await getVideoThumbnail(savedVideo.path, forceRegenerate: true);
        }
      }

      if (savedVideo == null || !savedVideo.existsSync()) {
        throw Exception('Transformed video file was not created');
      }

      // Save to device public gallery via Gal package
      if (saveToPublicGallery) {
        try {
          final hasAccess = await Gal.hasAccess();
          if (!hasAccess) {
            await Gal.requestAccess();
          }
          await Gal.putVideo(savedVideo.path, album: 'HDL-CAM');
          debugPrint('Successfully saved watermarked video to public gallery (Gal)');
        } catch (galErr) {
          debugPrint('Gal video save notification: $galErr');
        }
      }

      // Clean up raw temp video
      try {
        if (inputVideoFile.existsSync() && inputVideoFile.path != savedVideo.path) {
          await inputVideoFile.delete();
        }
      } catch (_) {}

      return savedVideo;
    } catch (e) {
      debugPrint('Video watermark error: $e. Using fallback copy.');
      try {
        // Fallback: Copy raw video to HdlCamera dir so user never loses their recording
        final Directory targetDir = await WatermarkService.getHdlCameraDirectory();
        final DateTime now = DateTime.now();
        final String fileName = 'HDL_VID_${DateFormat('yyyyMMdd_HHmm').format(now)}_${now.millisecond}.mp4';
        final String fallbackPath = p.join(targetDir.path, fileName);
        final File copiedFile = await inputVideoFile.copy(fallbackPath);

        if (saveToPublicGallery) {
          try {
            await Gal.putVideo(copiedFile.path, album: 'HDL-CAM');
          } catch (_) {}
        }

        return copiedFile;
      } catch (fallbackErr) {
        debugPrint('Fallback copy also failed: $fallbackErr');
        return null;
      }
    } finally {
      // Clean up temporary watermark PNG
      if (watermarkPngFile != null && watermarkPngFile.existsSync()) {
        try {
          await watermarkPngFile.delete();
        } catch (_) {}
      }
    }
  }

  /// Retrieves or generates thumbnail for a video file.
  /// Uses FFmpegKit to extract a high-quality frame at 0.5s for guaranteed rich, accurate collage/video visuals.
  static Future<String?> getVideoThumbnail(String videoPath, {bool forceRegenerate = false}) async {
    final dotIndex = videoPath.lastIndexOf('.');
    if (dotIndex == -1) return null;
    final thumbCandidate = '${videoPath.substring(0, dotIndex)}_thumb.jpg';
    final thumbFile = File(thumbCandidate);

    if (!forceRegenerate && thumbFile.existsSync() && thumbFile.lengthSync() > 1000) {
      return thumbCandidate;
    }

    // Try extracting frame at 0.5s using FFmpegKit for 100% exact visual match
    try {
      final session = await FFmpegKit.executeWithArguments([
        '-ss',
        '0.5',
        '-i',
        videoPath,
        '-vframes',
        '1',
        '-q:v',
        '2',
        '-y',
        thumbCandidate,
      ]);
      final code = await session.getReturnCode();
      if (ReturnCode.isSuccess(code) && thumbFile.existsSync() && thumbFile.lengthSync() > 1000) {
        return thumbCandidate;
      }
    } catch (e) {
      debugPrint('FFmpegKit thumbnail extraction error: $e');
    }

    try {
      final String? thumbPath = await _channel.invokeMethod<String>('getVideoThumbnail', {
        'videoPath': videoPath,
        'force': forceRegenerate,
      });
      return thumbPath;
    } catch (e) {
      debugPrint('Error getting video thumbnail: $e');
      return null;
    }
  }

  /// Opens the video in the default system video player using FileProvider.
  static Future<bool> openVideo(String videoPath) async {
    try {
      final bool? success = await _channel.invokeMethod<bool>('openVideo', {
        'videoPath': videoPath,
      });
      return success ?? false;
    } catch (e) {
      debugPrint('Error opening video: $e');
      return false;
    }
  }

  static final Map<String, int> _durationCache = {};

  /// Retrieves the duration of a video in milliseconds.
  /// Uses MediaMetadataRetriever on Android via MethodChannel (fast, ~1-3ms),
  /// falling back to FFprobeKit if needed. Caches result in memory.
  static Future<int?> getVideoDurationMs(String videoPath) async {
    if (_durationCache.containsKey(videoPath)) {
      return _durationCache[videoPath];
    }
    try {
      final int? duration = await _channel.invokeMethod<int>('getVideoDuration', {
        'videoPath': videoPath,
      });
      if (duration != null && duration > 0) {
        _durationCache[videoPath] = duration;
        return duration;
      }
    } catch (_) {}

    // Fallback using FFprobeKit
    try {
      final probeSession = await FFprobeKit.getMediaInformation(videoPath);
      final mediaInfo = probeSession.getMediaInformation();
      final durStr = mediaInfo?.getDuration();
      if (durStr != null) {
        final double? sec = double.tryParse(durStr);
        if (sec != null && sec > 0) {
          final int ms = (sec * 1000).toInt();
          _durationCache[videoPath] = ms;
          return ms;
        }
      }
    } catch (_) {}

    return null;
  }

  /// Formats duration in milliseconds into a clean time string like "00:15" or "01:23:45".
  static String formatDurationMs(int ms) {
    final int totalSec = (ms / 1000).round();
    final int hours = totalSec ~/ 3600;
    final int minutes = (totalSec % 3600) ~/ 60;
    final int seconds = totalSec % 60;

    if (hours > 0) {
      return '${hours.toString().padLeft(2, '0')}:${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    } else {
      return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}';
    }
  }

  /// Compiles multiple videos and/or photos into a collage frame layout, generating an MP4 video file.
  /// All video slots play and loop simultaneously inside their respective boxes, with audio mixed.
  static Future<File?> renderCollageVideo({
    List<Map<String, dynamic>>? videoSlots,
    String? videoPath,
    required File overlayPngFile,
    required int collageWidth,
    required int collageHeight,
    double slotX = 0.0,
    double slotY = 0.0,
    double slotWidth = 0.0,
    double slotHeight = 0.0,
    double cropScale = 1.0,
    double cropOffsetX = 0.0,
    double cropOffsetY = 0.0,
    bool isDarkMode = true,
    Function(double progress)? onProgress,
  }) async {
    try {
      final List<Map<String, dynamic>> slots = [];
      if (videoSlots != null && videoSlots.isNotEmpty) {
        slots.addAll(videoSlots);
      } else if (videoPath != null && videoPath.isNotEmpty) {
        slots.add({
          'videoPath': videoPath,
          'slotX': slotX,
          'slotY': slotY,
          'slotWidth': slotWidth,
          'slotHeight': slotHeight,
          'cropScale': cropScale,
          'cropOffsetX': cropOffsetX,
          'cropOffsetY': cropOffsetY,
        });
      }

      if (slots.isEmpty || !overlayPngFile.existsSync()) {
        debugPrint('renderCollageVideo invalid arguments: slots=${slots.length}, overlay=${overlayPngFile.existsSync()}');
        return null;
      }

      final Directory targetDir = await WatermarkService.getHdlCameraDirectory();
      final DateTime now = DateTime.now();
      final String fileName = 'HDL_CAM_KOLASE_VID_${DateFormat('yyyyMMdd_HHmm').format(now)}_${now.millisecond}.mp4';
      final String targetOutputPath = p.join(targetDir.path, fileName);

      // 1. Probe input video durations and audio streams using FFprobe
      double maxDuration = 0.0;
      final List<int> audioInputIndices = [];

      for (int i = 0; i < slots.length; i++) {
        final slot = slots[i];
        final String vPath = slot['videoPath'] as String;
        try {
          final probeSession = await FFprobeKit.getMediaInformation(vPath);
          final mediaInfo = probeSession.getMediaInformation();
          if (mediaInfo != null) {
            final String? durStr = mediaInfo.getDuration();
            if (durStr != null) {
              final double? d = double.tryParse(durStr);
              if (d != null && d > maxDuration) {
                maxDuration = d;
              }
            }
            final streams = mediaInfo.getStreams();
            if (streams.any((s) => s.getType() == 'audio')) {
              audioInputIndices.add(i);
            }
          }
        } catch (probeErr) {
          debugPrint('Error probing video $vPath: $probeErr');
        }
      }

      if (maxDuration <= 0.0) {
        maxDuration = 10.0;
      }
      maxDuration = maxDuration.clamp(2.0, 180.0);
      final String durationStr = maxDuration.toStringAsFixed(2);

      // 2. Build input arguments for FFmpeg
      final List<String> args = [];
      for (int i = 0; i < slots.length; i++) {
        final slot = slots[i];
        final String vPath = slot['videoPath'] as String;
        args.addAll(['-stream_loop', '-1', '-i', vPath]);
      }

      // Add overlay PNG as the last input
      final int overlayIndex = slots.length;
      args.addAll(['-loop', '1', '-i', overlayPngFile.path]);

      // 3. Construct filter_complex
      final StringBuffer filter = StringBuffer();
      final String canvasColor = isDarkMode ? '0x141414' : '0xF5F5F7';

      // Base solid canvas matching collage dimensions & duration
      filter.write('color=c=$canvasColor:s=${collageWidth}x$collageHeight:d=$durationStr[base];');

      // Scale, crop, and normalize PTS for each video slot.
      // Slightly over-bleed each video under the opaque PNG frame by 2px on every side
      // so there is NEVER any black gap or black line at the top/edges of a slot.
      final List<int> placedX = [];
      final List<int> placedY = [];

      for (int i = 0; i < slots.length; i++) {
        final slot = slots[i];
        final double rawX = (slot['slotX'] as num).toDouble();
        final double rawY = (slot['slotY'] as num).toDouble();
        final double slotW = (slot['slotWidth'] as num).toDouble();
        final double slotH = (slot['slotHeight'] as num).toDouble();

        final int vx = (((rawX.floor() - 2) ~/ 2) * 2).clamp(0, (collageWidth - 16).clamp(0, collageWidth));
        final int vy = (((rawY.floor() - 2) ~/ 2) * 2).clamp(0, (collageHeight - 16).clamp(0, collageHeight));
        final int maxW = (collageWidth - vx).clamp(16, collageWidth);
        final int maxH = (collageHeight - vy).clamp(16, collageHeight);
        final int sw = ((((rawX + slotW).ceil() + 2 - vx + 1) ~/ 2) * 2).clamp(16, maxW);
        final int sh = ((((rawY + slotH).ceil() + 2 - vy + 1) ~/ 2) * 2).clamp(16, maxH);

        placedX.add(vx);
        placedY.add(vy);

        // Backing matches canvas theme color instead of black so no black line can ever show through
        filter.write('color=c=$canvasColor:s=${sw}x$sh:d=$durationStr[sbg$i];');

        final double cScale = (slot['cropScale'] as num?)?.toDouble() ?? 1.0;
        final double cOffX = (slot['cropOffsetX'] as num?)?.toDouble() ?? 0.0;
        final double cOffY = (slot['cropOffsetY'] as num?)?.toDouble() ?? 0.0;

        if (cScale > 1.05 || cOffX.abs() > 0.05 || cOffY.abs() > 0.05) {
          final int scaleW = ((sw * cScale / 2.0).round() * 2).clamp(sw + 4, collageWidth * 3);
          final int scaleH = ((sh * cScale / 2.0).round() * 2).clamp(sh + 4, collageHeight * 3);
          final double fx = ((cOffX + 1.0) / 2.0).clamp(0.0, 1.0);
          final double fy = ((cOffY + 1.0) / 2.0).clamp(0.0, 1.0);
          filter.write('[$i:v]setpts=PTS-STARTPTS,scale=$scaleW:$scaleH:force_original_aspect_ratio=increase,scale=trunc(iw/2)*2:trunc(ih/2)*2,crop=$sw:$sh:trunc((in_w-out_w)*$fx/2)*2:trunc((in_h-out_h)*$fy/2)*2[v$i];');
        } else {
          final int overW = sw + 4;
          final int overH = sh + 4;
          filter.write('[$i:v]setpts=PTS-STARTPTS,scale=$overW:$overH:force_original_aspect_ratio=increase,scale=trunc(iw/2)*2:trunc(ih/2)*2,crop=$sw:$sh[v$i];');
        }
      }

      // Overlay videos sequentially onto base canvas
      for (int i = 0; i < slots.length; i++) {
        final int sx = placedX[i];
        final int sy = placedY[i];
        final String prevBg = i == 0 ? 'base' : 'bg${i - 1}';
        final String slotBg = 'sbg_placed$i';
        final String nextBg = 'bg$i';
        filter.write('[$prevBg][sbg$i]overlay=x=$sx:y=$sy:shortest=1[$slotBg];');
        filter.write('[$slotBg][v$i]overlay=x=$sx:y=$sy:shortest=1:eof_action=repeat[$nextBg];');
      }

      // Overlay the PNG frame (headers, borders, notes, photos) on top of all videos
      filter.write('[bg${slots.length - 1}][$overlayIndex:v]overlay=x=0:y=0:shortest=1[outv]');

      // Audio mixing
      bool hasAudio = false;
      if (audioInputIndices.isNotEmpty) {
        hasAudio = true;
        if (audioInputIndices.length == 1) {
          filter.write(';[${audioInputIndices.first}:a]aformat=sample_fmts=fltp:sample_rates=44100:channel_layouts=stereo[outa]');
        } else {
          filter.write(';');
          for (final idx in audioInputIndices) {
            filter.write('[$idx:a]');
          }
          filter.write('amix=inputs=${audioInputIndices.length}:duration=longest[outa]');
        }
      }

      args.addAll([
        '-filter_complex',
        filter.toString(),
        '-map',
        '[outv]',
      ]);

      if (hasAudio) {
        args.addAll([
          '-map',
          '[outa]',
          '-c:a',
          'aac',
          '-b:a',
          '128k',
        ]);
      }

      args.addAll([
        '-t',
        durationStr,
        '-c:v',
        'libx264',
        '-preset',
        'ultrafast',
        '-crf',
        '23',
        '-pix_fmt',
        'yuv420p',
        '-movflags',
        '+faststart',
        '-y',
        targetOutputPath,
      ]);

      debugPrint('Executing FFmpegKit for Video Collage with ${slots.length} videos, duration=$durationStr s');

      if (onProgress != null) {
        double highestP = 0.0;
        FFmpegKitConfig.enableStatisticsCallback((statistics) {
          if (maxDuration > 0) {
            final double timeMs = statistics.getTime().toDouble();
            if (timeMs > 0) {
              final double p = (timeMs / (maxDuration * 1000.0)).clamp(0.0, 1.0);
              if (p > highestP) {
                highestP = p;
                onProgress(highestP);
              }
            }
          }
        });
      }

      final session = await FFmpegKit.executeWithArguments(args);
      final returnCode = await session.getReturnCode();

      if (ReturnCode.isSuccess(returnCode)) {
        final savedFile = File(targetOutputPath);
        if (savedFile.existsSync() && savedFile.lengthSync() > 1000) {
          debugPrint('FFmpeg collage generation SUCCESS: ${savedFile.path} (${savedFile.lengthSync()} bytes)');

          // Generate companion thumbnail immediately using FFmpeg at 0.5s for crystal-clear gallery preview
          await getVideoThumbnail(savedFile.path, forceRegenerate: true);

          try {
            final hasAccess = await Gal.hasAccess();
            if (!hasAccess) await Gal.requestAccess();
            await Gal.putVideo(savedFile.path, album: 'HDL-CAM');
          } catch (galError) {
            debugPrint('Gal putVideo error: $galError');
          }
          return savedFile;
        }
      }

      // If FFmpeg encountered an issue, log diagnostics
      final logs = await session.getAllLogsAsString();
      final failStackTrace = await session.getFailStackTrace();
      debugPrint('FFmpeg collage failed (returnCode=$returnCode):\n$logs\nFailStack: $failStackTrace');

      // Fallback to native channel if needed
      final Map<String, dynamic> channelArgs = {
        'outputPath': targetOutputPath,
        'overlayPngPath': overlayPngFile.path,
        'collageWidth': collageWidth,
        'collageHeight': collageHeight,
        'videoSlots': slots,
      };
      final String? fallbackPath = await _channel.invokeMethod<String>('renderCollageVideo', channelArgs);
      if (fallbackPath != null && File(fallbackPath).existsSync()) {
        final fbFile = File(fallbackPath);
        try {
          final hasAccess = await Gal.hasAccess();
          if (!hasAccess) await Gal.requestAccess();
          await Gal.putVideo(fbFile.path, album: 'HDL-CAM');
        } catch (_) {}
        return fbFile;
      }

      return null;
    } catch (e, st) {
      debugPrint('Error in renderCollageVideo: $e\n$st');
      return null;
    } finally {
      if (onProgress != null) {
        FFmpegKitConfig.enableStatisticsCallback(null);
      }
    }
  }

  /// Records the collage live preview from the screen using hardware PixelCopy,
  /// capturing moving video widgets with 100% visual fidelity and muxing audio from the source video.
  static Future<File?> recordCollagePreview({
    required int rectLeft,
    required int rectTop,
    required int rectWidth,
    required int rectHeight,
    required int durationMs,
    required String audioPath,
    int fps = 20,
  }) async {
    try {
      final Directory targetDir = await WatermarkService.getHdlCameraDirectory();
      final DateTime now = DateTime.now();
      final String fileName = 'HDL_CAM_KOLASE_VID_${DateFormat('yyyyMMdd_HHmm').format(now)}_${now.millisecond}.mp4';
      final String targetOutputPath = p.join(targetDir.path, fileName);

      final Map<String, dynamic> arguments = {
        'rectLeft': rectLeft,
        'rectTop': rectTop,
        'rectWidth': rectWidth,
        'rectHeight': rectHeight,
        'durationMs': durationMs,
        'audioPath': audioPath,
        'outputPath': targetOutputPath,
        'fps': fps,
      };

      final String? resultPath = await _channel.invokeMethod<String>('recordCollagePreview', arguments);

      if (resultPath != null && File(resultPath).existsSync()) {
        final savedFile = File(resultPath);
        try {
          final hasAccess = await Gal.hasAccess();
          if (!hasAccess) await Gal.requestAccess();
          await Gal.putVideo(savedFile.path, album: 'HDL-CAM');
        } catch (e) {
          debugPrint('Gal save video notification error: $e');
        }
        return savedFile;
      }
      return null;
    } catch (e) {
      debugPrint('Error in recordCollagePreview: $e');
      return null;
    }
  }
}
