import 'dart:async';
import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:gal/gal.dart';
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/video_watermark_service.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';

class PendingMediaItem {
  final String id;
  final String tempFilePath;
  final String previewPath;
  final bool isVideo;
  final DateTime createdAt;
  final String locationText;
  final double targetAspectRatio;
  final double viewfinderWidth;
  final double? latitude;
  final double? longitude;
  final String logoAssetPath;
  final bool isWatermarkVisible;
  final List<double>? colorMatrix;
  final int orientationDegrees;
  final bool isFrontCamera;
  final Uint8List? annotationOverlayBytes;
  bool isProcessing;
  String? finalFilePath;

  PendingMediaItem({
    required this.id,
    required this.tempFilePath,
    required this.previewPath,
    required this.isVideo,
    required this.createdAt,
    required this.locationText,
    required this.targetAspectRatio,
    required this.viewfinderWidth,
    this.latitude,
    this.longitude,
    required this.logoAssetPath,
    this.isWatermarkVisible = true,
    this.colorMatrix,
    this.orientationDegrees = 0,
    this.isFrontCamera = false,
    this.annotationOverlayBytes,
    this.isProcessing = true,
    this.finalFilePath,
  });

  WatermarkedPhoto toWatermarkedPhoto() {
    return WatermarkedPhoto(
      id: id,
      path: finalFilePath ?? tempFilePath,
      previewPath: previewPath,
      dateTaken: createdAt,
      locationText: locationText,
      latitude: latitude,
      longitude: longitude,
      branchName: 'HDL-CAM Official',
      fileSize: File(tempFilePath).existsSync() ? File(tempFilePath).lengthSync() : 0,
      isProcessing: isProcessing,
    );
  }
}

class WatermarkQueueService {
  WatermarkQueueService._();

  static final List<PendingMediaItem> _queue = [];
  static bool _isWorkerRunning = false;

  /// Notifies the count of items currently in the background processing queue
  static final ValueNotifier<int> queueCountNotifier = ValueNotifier<int>(0);

  /// Holds the path of the latest captured photo/thumbnail (raw or finished) for instant gallery button preview
  static final ValueNotifier<String?> latestPreviewNotifier = ValueNotifier<String?>(null);

  /// Broadcasts whenever a specific task completes processing with its (id, finalPath, tempPath)
  static final StreamController<Map<String, String>> onTaskCompleted =
      StreamController<Map<String, String>>.broadcast();

  /// Enqueue a photo for instant background watermarking
  static void enqueuePhoto({
    required File rawFile,
    required String locationText,
    required double targetAspectRatio,
    required double viewfinderWidth,
    double? latitude,
    double? longitude,
    required String logoAssetPath,
    bool isWatermarkVisible = true,
    List<double>? colorMatrix,
    int orientationDegrees = 0,
    bool isFrontCamera = false,
    Uint8List? annotationOverlayBytes,
  }) {
    final String id = 'pending_photo_${DateTime.now().millisecondsSinceEpoch}_${rawFile.path.hashCode}';
    final item = PendingMediaItem(
      id: id,
      tempFilePath: rawFile.path,
      previewPath: rawFile.path,
      isVideo: false,
      createdAt: DateTime.now(),
      locationText: locationText,
      targetAspectRatio: targetAspectRatio,
      viewfinderWidth: viewfinderWidth,
      latitude: latitude,
      longitude: longitude,
      logoAssetPath: logoAssetPath,
      isWatermarkVisible: isWatermarkVisible,
      colorMatrix: colorMatrix,
      orientationDegrees: orientationDegrees,
      isFrontCamera: isFrontCamera,
      annotationOverlayBytes: annotationOverlayBytes,
    );

    _queue.add(item);
    queueCountNotifier.value = _queue.length;
    latestPreviewNotifier.value = rawFile.path;

    _triggerWorker();
  }

  /// Enqueue a recorded video for instant background watermarking
  static void enqueueVideo({
    required File rawVideoFile,
    required String thumbnailPath,
    required String locationText,
    required double targetAspectRatio,
    required double viewfinderWidth,
    required String logoAssetPath,
    bool isWatermarkVisible = true,
    int orientationDegrees = 0,
    bool isFrontCamera = false,
  }) {
    final String id = 'pending_video_${DateTime.now().millisecondsSinceEpoch}_${rawVideoFile.path.hashCode}';
    final item = PendingMediaItem(
      id: id,
      tempFilePath: rawVideoFile.path,
      previewPath: thumbnailPath,
      isVideo: true,
      createdAt: DateTime.now(),
      locationText: locationText,
      targetAspectRatio: targetAspectRatio,
      viewfinderWidth: viewfinderWidth,
      logoAssetPath: logoAssetPath,
      isWatermarkVisible: isWatermarkVisible,
      orientationDegrees: orientationDegrees,
      isFrontCamera: isFrontCamera,
    );

    _queue.add(item);
    queueCountNotifier.value = _queue.length;
    latestPreviewNotifier.value = thumbnailPath;

    _triggerWorker();
  }

  /// Returns all currently processing items as WatermarkedPhoto list (newest first)
  static List<WatermarkedPhoto> getPendingPhotos() {
    return _queue.reversed.map((item) => item.toWatermarkedPhoto()).toList();
  }

  /// Checks if a specific path or id is still processing in background
  static bool isItemProcessing(String pathOrId) {
    return _queue.any((item) =>
        item.id == pathOrId ||
        item.tempFilePath == pathOrId ||
        item.previewPath == pathOrId ||
        (item.finalFilePath != null && item.finalFilePath == pathOrId));
  }

  /// Get pending item by ID or path
  static PendingMediaItem? getPendingItem(String pathOrId) {
    try {
      return _queue.firstWhere((item) =>
          item.id == pathOrId ||
          item.tempFilePath == pathOrId ||
          item.previewPath == pathOrId ||
          item.finalFilePath == pathOrId);
    } catch (_) {
      return null;
    }
  }

  static void _triggerWorker() {
    if (_isWorkerRunning) return;
    _isWorkerRunning = true;
    _runWorkerLoop();
  }

  static Future<void> _runWorkerLoop() async {
    while (_queue.isNotEmpty) {
      final PendingMediaItem item = _queue.first;
      item.isProcessing = true;

      try {
        if (!item.isVideo) {
          // Process Photo Watermark
          final File rawFile = File(item.tempFilePath);
          if (rawFile.existsSync()) {
            File? savedPhoto;
            if (item.isWatermarkVisible ||
                item.isFrontCamera ||
                item.colorMatrix != null ||
                item.orientationDegrees != 0 ||
                item.annotationOverlayBytes != null) {
              savedPhoto = await WatermarkService.applyWatermarkAndSave(
                imageFile: rawFile,
                locationText: item.locationText,
                targetAspectRatio: item.targetAspectRatio,
                viewfinderWidth: item.viewfinderWidth,
                latitude: item.latitude,
                longitude: item.longitude,
                logoAssetPath: item.logoAssetPath,
                colorMatrix: item.colorMatrix,
                orientationDegrees: item.orientationDegrees,
                isFrontCamera: item.isFrontCamera,
                drawWatermark: item.isWatermarkVisible,
                annotationOverlayBytes: item.annotationOverlayBytes,
              );
            } else {
              // Save clean photo without watermark
              final Directory dir = await WatermarkService.getHdlCameraDirectory();
              final String filename = 'HDL_PHOTO_${DateTime.now().millisecondsSinceEpoch}.jpg';
              final String targetPath = '${dir.path}${Platform.pathSeparator}$filename';
              savedPhoto = await rawFile.copy(targetPath);
              Gal.putImage(savedPhoto.path, album: 'HDL-CAM').catchError((_) {});
            }

            if (savedPhoto != null) {
              item.finalFilePath = savedPhoto.path;
              latestPreviewNotifier.value = savedPhoto.path;
              onTaskCompleted.add({
                'id': item.id,
                'finalPath': savedPhoto.path,
                'tempPath': item.tempFilePath,
              });
            }

            // Cleanup raw temporary photo
            if (rawFile.existsSync() && rawFile.path != savedPhoto?.path) {
              try {
                await rawFile.delete();
              } catch (_) {}
            }
          }
        } else {
          // Process Video Watermark
          final File rawVideo = File(item.tempFilePath);
          if (rawVideo.existsSync()) {
            final File? savedVideo = await VideoWatermarkService.applyWatermarkAndSave(
              inputVideoFile: rawVideo,
              locationText: item.locationText,
              targetAspectRatio: item.targetAspectRatio,
              viewfinderWidth: item.viewfinderWidth,
              logoAssetPath: item.logoAssetPath,
              isWatermarkVisible: item.isWatermarkVisible,
              saveToPublicGallery: true,
              orientationDegrees: item.orientationDegrees,
              isFrontCamera: item.isFrontCamera,
            );

            if (savedVideo != null) {
              item.finalFilePath = savedVideo.path;
              latestPreviewNotifier.value = savedVideo.path;
              onTaskCompleted.add({
                'id': item.id,
                'finalPath': savedVideo.path,
                'tempPath': item.tempFilePath,
              });
            }

            // Cleanup raw video
            if (rawVideo.existsSync() && rawVideo.path != savedVideo?.path) {
              try {
                await rawVideo.delete();
              } catch (_) {}
            }
          }
        }
      } catch (err) {
        debugPrint('WatermarkQueueService processing error for ${item.id}: $err');
      }

      _queue.remove(item);
      queueCountNotifier.value = _queue.length;
    }

    _isWorkerRunning = false;
  }
}
