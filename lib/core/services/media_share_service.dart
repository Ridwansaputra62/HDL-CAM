import 'dart:io';
import 'dart:ui';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:share_plus/share_plus.dart';

/// Unified media sharing helper.
///
/// On iOS, sharing a local file URL via `share_plus` can cause chat apps
/// (WhatsApp, Telegram, WeChat, Lark, etc.) to treat the photo as a generic
/// document/file attachment instead of an inline image. For images on iOS we
/// present `UIActivityViewController` directly with `UIImage` objects so chat
/// apps always display them as photos directly in the conversation.
class MediaShareService {
  static const MethodChannel _channel = MethodChannel('com.hdl.hdl_cam/device');

  static bool isVideoPath(String filePath) {
    final lower = filePath.toLowerCase();
    return lower.endsWith('.mp4') ||
        lower.endsWith('.mov') ||
        lower.endsWith('.m4v') ||
        lower.endsWith('.avi') ||
        lower.endsWith('.mkv');
  }

  static String getMimeType(String filePath) {
    final lower = filePath.toLowerCase();
    if (lower.endsWith('.mp4')) return 'video/mp4';
    if (lower.endsWith('.mov')) return 'video/quicktime';
    if (lower.endsWith('.m4v')) return 'video/x-m4v';
    if (lower.endsWith('.png')) return 'image/png';
    if (lower.endsWith('.webp')) return 'image/webp';
    if (lower.endsWith('.heic') || lower.endsWith('.heif')) return 'image/heic';
    return 'image/jpeg';
  }

  static Future<void> shareFiles(
    List<String> filePaths, {
    String? text,
    Rect? sharePositionOrigin,
  }) async {
    final existingPaths =
        filePaths.where((p) => p.isNotEmpty && File(p).existsSync()).toList();
    if (existingPaths.isEmpty) return;

    final bool hasVideo = existingPaths.any(isVideoPath);

    // On iOS, share pure image selections as native UIImage objects so chat
    // apps render them inline as photos instead of file attachments.
    if (!kIsWeb && Platform.isIOS && !hasVideo) {
      try {
        final bool? ok = await _channel.invokeMethod<bool>(
          'shareImages',
          {'paths': existingPaths},
        );
        if (ok == true) return;
      } on MissingPluginException {
        // Fall through to share_plus below.
      } catch (e) {
        debugPrint('Native iOS image share failed, falling back: $e');
      }
    }

    final xFiles = existingPaths
        .map((path) => XFile(path, mimeType: getMimeType(path)))
        .toList();

    await Share.shareXFiles(
      xFiles,
      text: text,
      sharePositionOrigin: sharePositionOrigin,
    );
  }
}
