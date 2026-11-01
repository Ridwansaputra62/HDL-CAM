import 'dart:io';
import 'package:flutter/foundation.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';
import 'package:hdl_cam/core/services/watermark_queue_service.dart';
import 'package:hdl_cam/core/services/video_watermark_service.dart';

enum PhotoFilter {
  today,      // Hari Ini / Today / 今天
  thisWeek,   // Minggu Ini / This Week / 本周
  thisMonth,  // Bulan Ini / This Month / 本月
  all         // Semua Foto / All Photos / 全部
}

extension PhotoFilterExtension on PhotoFilter {
  String get label {
    switch (this) {
      case PhotoFilter.today:
        return 'filter.today'.tr();
      case PhotoFilter.thisWeek:
        return 'filter.this_week'.tr();
      case PhotoFilter.thisMonth:
        return 'filter.this_month'.tr();
      case PhotoFilter.all:
        return 'filter.all'.tr();
    }
  }
}


class PhotoStorageService {
  static bool _migrated = false;

  /// Alias for loadPhotos
  static Future<List<WatermarkedPhoto>> getPhotos() => loadPhotos();

  /// Loads all watermarked photos saved in local memory.
  static Future<List<WatermarkedPhoto>> loadPhotos() async {
    final List<WatermarkedPhoto> photos = [];
    try {
      final Directory dir = await WatermarkService.getHdlCameraDirectory();

      if (!dir.existsSync()) {
        dir.createSync(recursive: true);
      }

      if (!_migrated && Platform.isAndroid) {
        _migrated = true;
        try {
          final Directory oldDir = Directory('/storage/emulated/0/Pictures/HDL-CAM');
          if (oldDir.existsSync()) {
            for (var entity in oldDir.listSync()) {
              if (entity is File) {
                final String name = p.basename(entity.path);
                final File target = File(p.join(dir.path, name));
                if (!target.existsSync()) {
                  try {
                    entity.copySync(target.path);
                  } catch (_) {}
                }
              }
            }
          }
        } catch (_) {}
      }

      final List<FileSystemEntity> entities = dir.listSync();

      for (var entity in entities) {
        if (entity is File) {
          final String lowerPath = entity.path.toLowerCase();
          // Skip companion video thumbnails from appearing as independent photos
          if (lowerPath.endsWith('_thumb.jpg') || lowerPath.endsWith('_thumb.png')) {
            continue;
          }

          final bool isPhoto = lowerPath.endsWith('.jpg') || lowerPath.endsWith('.jpeg') || lowerPath.endsWith('.png');
          final bool isVideo = lowerPath.endsWith('.mp4');

          if (isPhoto || isVideo) {
            try {
              final FileStat stat = entity.statSync();
              const String branch = 'HDL-CAM Official';

              photos.add(WatermarkedPhoto(
                id: entity.path,
                path: entity.path,
                dateTaken: stat.modified,
                locationText: 'HDL-CAM',
                branchName: branch,
                fileSize: stat.size,
              ));
            } catch (e) {
              debugPrint('Error reading photo entity ${entity.path}: $e');
            }
          }
        }
      }

      // Sort newest photo first
      photos.sort((a, b) => b.dateTaken.compareTo(a.dateTaken));
    } catch (e) {
      debugPrint('Error loading photos from disk: $e');
    }

    final pending = WatermarkQueueService.getPendingPhotos();
    final pendingPaths = <String>{};
    for (final p in pending) {
      pendingPaths.add(p.path);
      if (p.previewPath != null) pendingPaths.add(p.previewPath!);
    }
    final existingPhotos = photos.where((p) => !pendingPaths.contains(p.path)).toList();
    return [...pending, ...existingPhotos];
  }

  /// Filters a list of photos according to the selected filter type.
  static List<WatermarkedPhoto> filterPhotos(List<WatermarkedPhoto> photos, PhotoFilter filter) {
    final DateTime now = DateTime.now();

    switch (filter) {
      case PhotoFilter.today:
        return photos.where((p) {
          return p.dateTaken.year == now.year &&
              p.dateTaken.month == now.month &&
              p.dateTaken.day == now.day;
        }).toList();

      case PhotoFilter.thisWeek:
        final DateTime startOfWeek = now.subtract(Duration(days: now.weekday - 1));
        final DateTime beginningOfWeek = DateTime(startOfWeek.year, startOfWeek.month, startOfWeek.day);
        return photos.where((p) => p.dateTaken.isAfter(beginningOfWeek) || p.dateTaken.isAtSameMomentAs(beginningOfWeek)).toList();

      case PhotoFilter.thisMonth:
        return photos.where((p) {
          return p.dateTaken.year == now.year && p.dateTaken.month == now.month;
        }).toList();

      case PhotoFilter.all:
        return List.from(photos);
    }
  }

  /// Batch deletes a list of photos permanently from both local memory & phone public gallery.
  static Future<int> deletePhotos(List<WatermarkedPhoto> photosToDelete) async {
    int deletedCount = 0;
    for (var photo in photosToDelete) {
      try {
        final String filename = photo.path.split(Platform.pathSeparator).last;

        // 1. Delete physical file in public Pictures album locations
        final List<String> possiblePublicPaths = [
          '/storage/emulated/0/Pictures/HDL-CAM/$filename',
          '/storage/emulated/0/Pictures/HdlCamera/$filename',
          '/storage/emulated/0/Pictures/HDL-CAM/$filename',
          '/storage/emulated/0/Pictures/HI CAM/$filename',
        ];

        for (var pPath in possiblePublicPaths) {
          final File pubFile = File(pPath);
          if (pubFile.existsSync()) {
            try {
              await pubFile.delete();
            } catch (e) {
              debugPrint('Error deleting public file $pPath: $e');
            }
          }
        }

        // 2. Delete main physical file from disk
        final File file = File(photo.path);
        if (await file.exists()) {
          await file.delete();
          deletedCount++;
        } else {
          deletedCount++;
        }

        // 3. Delete companion video thumbnail if exists
        if (photo.isVideo) {
          final File thumbFile = photo.thumbnailFile;
          if (thumbFile.path != photo.path && await thumbFile.exists()) {
            try {
              await thumbFile.delete();
            } catch (_) {}
          }
        }
      } catch (e) {
        debugPrint('Failed to delete file ${photo.path}: $e');
      }
    }
    return deletedCount;
  }

  /// Imports photos or videos from external device gallery into HdlCamera directory.
  static Future<List<WatermarkedPhoto>> importMediaFiles(List<XFile> pickedFiles) async {
    final List<WatermarkedPhoto> imported = [];
    if (pickedFiles.isEmpty) return imported;

    try {
      final Directory targetDir = await WatermarkService.getHdlCameraDirectory();
      if (!targetDir.existsSync()) {
        targetDir.createSync(recursive: true);
      }

      int index = 0;
      for (final picked in pickedFiles) {
        try {
          final File sourceFile = File(picked.path);
          if (!sourceFile.existsSync()) continue;

          final String originalExt = p.extension(picked.path).toLowerCase();
          final bool isVideo = originalExt == '.mp4' ||
              originalExt == '.mov' ||
              originalExt == '.m4v' ||
              originalExt == '.mkv' ||
              originalExt == '.3gp';

          final String ext = isVideo ? '.mp4' : (originalExt.isNotEmpty ? originalExt : '.jpg');
          final DateTime now = DateTime.now();
          final String timestamp = DateFormat('yyyyMMdd_HHmmss').format(now);
          final String uniqueId = '${now.millisecondsSinceEpoch}_$index';
          final String prefix = isVideo ? 'VID_IMPORT' : 'IMG_IMPORT';
          final String targetFileName = '${prefix}_${timestamp}_$uniqueId$ext';
          final File destFile = File(p.join(targetDir.path, targetFileName));

          // Copy file to app's dedicated camera directory
          await sourceFile.copy(destFile.path);

          // If video, generate companion video thumbnail for grid display
          if (isVideo) {
            try {
              await VideoWatermarkService.getVideoThumbnail(destFile.path);
            } catch (e) {
              debugPrint('Error generating thumbnail for imported video: $e');
            }
          }

          final FileStat stat = destFile.statSync();
          imported.add(WatermarkedPhoto(
            id: destFile.path,
            path: destFile.path,
            dateTaken: now,
            locationText: 'HDL-CAM',
            branchName: 'HDL-CAM Official',
            fileSize: stat.size,
          ));
          index++;
        } catch (e) {
          debugPrint('Error importing single media file ${picked.path}: $e');
        }
      }
    } catch (e) {
      debugPrint('Error during importMediaFiles: $e');
    }

    return imported;
  }
}
