import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:video_player/video_player.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit.dart';
import 'package:ffmpeg_kit_flutter_new/return_code.dart';
import 'package:gal/gal.dart';
import 'package:path/path.dart' as p;
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/video_watermark_service.dart';
import 'package:hdl_cam/core/services/watermark_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';
import 'package:ffmpeg_kit_flutter_new/ffmpeg_kit_config.dart';
import 'package:hdl_cam/core/widgets/percentage_loading_dialog.dart';

enum VideoEditTab { trimDuration, cropSize }

enum VideoCropAspect {
  original,
  square1x1,
  portrait3x4,
  portrait9x16,
  landscape16x9,
}

class VideoEditScreen extends StatefulWidget {
  final WatermarkedPhoto photo;

  const VideoEditScreen({super.key, required this.photo});

  @override
  State<VideoEditScreen> createState() => _VideoEditScreenState();
}

class _VideoEditScreenState extends State<VideoEditScreen> {
  late VideoPlayerController _controller;
  bool _isInitialized = false;
  bool _isPlaying = false;
  bool _isProcessing = false;

  // Tabs
  VideoEditTab _activeTab = VideoEditTab.trimDuration;

  // Trim State
  double _totalDurationSec = 0.0;
  double _trimStartSec = 0.0;
  double _trimEndSec = 0.0;
  bool _isPreviewingTrim = false;

  // Crop State
  VideoCropAspect _selectedAspect = VideoCropAspect.original;
  // Normalized crop rectangle (0.0 to 1.0)
  Rect _cropRect = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);

  @override
  void initState() {
    super.initState();
    _initVideo();
  }

  Future<void> _initVideo() async {
    try {
      _controller = VideoPlayerController.file(File(widget.photo.path));
      await _controller.initialize();
      _controller.setLooping(false);
      _controller.addListener(_videoListener);

      final total = _controller.value.duration.inMilliseconds / 1000.0;
      if (mounted) {
        setState(() {
          _isInitialized = true;
          _totalDurationSec = total;
          _trimStartSec = 0.0;
          _trimEndSec = total;
        });
      }
    } catch (e) {
      debugPrint('Error initializing video in VideoEditScreen: $e');
    }
  }

  void _videoListener() {
    if (!mounted || !_isInitialized) return;

    final posSec = _controller.value.position.inMilliseconds / 1000.0;
    if (_isPreviewingTrim && posSec >= _trimEndSec) {
      _controller.pause();
      setState(() {
        _isPlaying = false;
        _isPreviewingTrim = false;
      });
    }

    if (_isPlaying != _controller.value.isPlaying) {
      setState(() {
        _isPlaying = _controller.value.isPlaying;
      });
    }
  }

  @override
  void dispose() {
    _controller.removeListener(_videoListener);
    _controller.dispose();
    super.dispose();
  }

  // --- PLAYBACK CONTROLS ---
  void _togglePlayPause() {
    if (!_isInitialized) return;
    setState(() {
      if (_controller.value.isPlaying) {
        _controller.pause();
        _isPlaying = false;
        _isPreviewingTrim = false;
      } else {
        final currentPos = _controller.value.position.inMilliseconds / 1000.0;
        if (currentPos < _trimStartSec || currentPos >= _trimEndSec) {
          _controller.seekTo(Duration(milliseconds: (_trimStartSec * 1000).toInt()));
        }
        _controller.play();
        _isPlaying = true;
      }
    });
  }

  void _playTrimPreview() {
    if (!_isInitialized) return;
    _controller.seekTo(Duration(milliseconds: (_trimStartSec * 1000).toInt()));
    _controller.play();
    setState(() {
      _isPlaying = true;
      _isPreviewingTrim = true;
    });
  }

  // --- CROP ASPECT RATIO LOGIC ---
  void _setCropAspect(VideoCropAspect aspect) {
    setState(() {
      _selectedAspect = aspect;
      if (aspect == VideoCropAspect.original) {
        _cropRect = const Rect.fromLTWH(0.0, 0.0, 1.0, 1.0);
        return;
      }

      final double videoW = _controller.value.size.width;
      final double videoH = _controller.value.size.height;
      if (videoW <= 0 || videoH <= 0) return;

      double targetAspect = 1.0;
      switch (aspect) {
        case VideoCropAspect.square1x1:
          targetAspect = 1.0;
          break;
        case VideoCropAspect.portrait3x4:
          targetAspect = 3 / 4;
          break;
        case VideoCropAspect.portrait9x16:
          targetAspect = 9 / 16;
          break;
        case VideoCropAspect.landscape16x9:
          targetAspect = 16 / 9;
          break;
        case VideoCropAspect.original:
          break;
      }

      final double originalAspect = videoW / videoH;

      if (originalAspect > targetAspect) {
        // Video is wider than target aspect -> crop width
        final double normalizedW = targetAspect / originalAspect;
        final double left = (1.0 - normalizedW) / 2.0;
        _cropRect = Rect.fromLTWH(left, 0.0, normalizedW, 1.0);
      } else {
        // Video is taller than target aspect -> crop height
        final double normalizedH = originalAspect / targetAspect;
        final double top = (1.0 - normalizedH) / 2.0;
        _cropRect = Rect.fromLTWH(0.0, top, 1.0, normalizedH);
      }
    });
  }

  // --- FORMAT DURATION HELPER ---
  String _formatTime(double sec) {
    final int totalMs = (sec * 1000).toInt();
    final int minutes = totalMs ~/ 60000;
    final int seconds = (totalMs % 60000) ~/ 1000;
    final int tenths = (totalMs % 1000) ~/ 100;
    return '${minutes.toString().padLeft(2, '0')}:${seconds.toString().padLeft(2, '0')}.$tenths';
  }

  // --- EXECUTE FFMPEG EDIT ---
  Future<void> _executeVideoEdit() async {
    if (_isProcessing) return;
    _controller.pause();
    setState(() => _isProcessing = true);

    try {
      final File? savedFile = await PercentageLoadingDialog.show<File>(
        context: context,
        task: (progressNotifier) async {
          progressNotifier.value = 0.05;

          final Directory targetDir = await WatermarkService.getHdlCameraDirectory();
          final now = DateTime.now();
          final String filename = 'HDL_TRIM_${DateFormat('yyyyMMdd_HHmmss').format(now)}_${now.millisecond}.mp4';
          final String outputPath = p.join(targetDir.path, filename);

          final double vidW = _controller.value.size.width;
          final double vidH = _controller.value.size.height;

          // 1. Calculate Crop Pixels if cropped
          final bool isCropped = _selectedAspect != VideoCropAspect.original;
          int cropW = vidW.toInt();
          int cropH = vidH.toInt();
          int cropX = 0;
          int cropY = 0;

          if (isCropped) {
            cropW = (_cropRect.width * vidW).toInt();
            cropH = (_cropRect.height * vidH).toInt();
            cropX = (_cropRect.left * vidW).toInt();
            cropY = (_cropRect.top * vidH).toInt();

            // Ensure even dimensions required by h264 encoder
            if (cropW % 2 != 0) cropW -= 1;
            if (cropH % 2 != 0) cropH -= 1;
            if (cropX % 2 != 0) cropX -= 1;
            if (cropY % 2 != 0) cropY -= 1;
          }

          // 2. Prepare FFmpeg Arguments
          final List<String> args = [];

          // Time Slice
          args.addAll([
            '-ss',
            _trimStartSec.toStringAsFixed(3),
            '-to',
            _trimEndSec.toStringAsFixed(3),
            '-i',
            widget.photo.path,
          ]);

          // Video Crop Filter if applicable
          if (isCropped) {
            args.addAll([
              '-vf',
              'crop=$cropW:$cropH:$cropX:$cropY',
            ]);
          }

          // Video/Audio Encoders
          args.addAll([
            '-c:v',
            'libx264',
            '-preset',
            'ultrafast',
            '-crf',
            '23',
            '-c:a',
            'aac',
            '-b:a',
            '128k',
            '-pix_fmt',
            'yuv420p',
            '-y',
            outputPath,
          ]);

          debugPrint('Executing Video Trim & Crop: ${args.join(" ")}');

          final double targetDuration = (_trimEndSec - _trimStartSec).clamp(0.1, _totalDurationSec);
          double highestP = 0.0;
          FFmpegKitConfig.enableStatisticsCallback((stats) {
            final timeMs = stats.getTime();
            if (timeMs > 0 && targetDuration > 0) {
              final double p = (timeMs / (targetDuration * 1000.0)).clamp(0.0, 1.0);
              if (p > highestP) {
                highestP = p;
                progressNotifier.value = 0.15 + (highestP * 0.75);
              }
            }
          });

          final session = await FFmpegKit.executeWithArguments(args);
          FFmpegKitConfig.enableStatisticsCallback(null);
          final returnCode = await session.getReturnCode();

          if (ReturnCode.isSuccess(returnCode)) {
            final file = File(outputPath);
            if (file.existsSync() && file.lengthSync() > 1000) {
              debugPrint('FFmpeg edit success: ${file.path} (${file.lengthSync()} bytes)');

              // Register to gallery via Gal
              try {
                final hasAccess = await Gal.hasAccess();
                if (!hasAccess) await Gal.requestAccess();
                await Gal.putVideo(file.path, album: 'HDL-CAM');
              } catch (galErr) {
                debugPrint('Gal save notification: $galErr');
              }

              // Generate companion thumbnail
              await VideoWatermarkService.getVideoThumbnail(file.path);
              progressNotifier.value = 1.0;
              return file;
            }
          }

          final logs = await session.getAllLogsAsString();
          throw Exception('FFmpeg process failed (code $returnCode): $logs');
        },
      );

      if (mounted) {
        setState(() => _isProcessing = false);
        if (savedFile != null) {
          AppTheme.showCustomAlert(
            context,
            message: 'edit.video_saved_success'.tr(),
            icon: Icons.check_circle_rounded,
          );
          Navigator.pop(context, savedFile);
        }
      }
    } catch (e) {
      debugPrint('Error editing video: $e');
      if (mounted) {
        setState(() => _isProcessing = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppTheme.primaryRed,
            content: Text('edit.video_process_failed'.tr(namedArgs: {'error': '$e'}), style: GoogleFonts.outfit(color: Colors.white)),
          ),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final double trimmedDuration = (_trimEndSec - _trimStartSec).clamp(0.0, _totalDurationSec);

    return Scaffold(
      backgroundColor: const Color(0xFF0F0F12),
      // --- APPBAR ---
      appBar: AppBar(
        backgroundColor: const Color(0xFF141418),
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.close_rounded, color: Colors.white, size: 22),
          onPressed: () => Navigator.pop(context),
          tooltip: 'common.cancel'.tr(),
        ),
        title: Text(
          'edit.video_title'.tr(),
          style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 15, letterSpacing: 0.5),
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 10),
            child: ElevatedButton.icon(
              style: ElevatedButton.styleFrom(
                backgroundColor: AppTheme.hdlGold,
                foregroundColor: Colors.black,
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
              ),
              icon: _isProcessing
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(color: Colors.black, strokeWidth: 2),
                    )
                  : const Icon(Icons.content_cut_rounded, size: 16),
              label: Text(
                _isProcessing ? 'edit.cutting'.tr() : 'common.save'.tr(),
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              onPressed: (_isInitialized && !_isProcessing) ? _executeVideoEdit : null,
            ),
          ),
        ],
      ),

      // --- BODY ---
      body: Column(
        children: [
          // 1. Video Player Area with Crop Frame Overlay
          Expanded(
            child: Center(
              child: _isInitialized
                  ? Padding(
                      padding: const EdgeInsets.all(16),
                      child: AspectRatio(
                        aspectRatio: _controller.value.aspectRatio,
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(12),
                          child: Stack(
                            fit: StackFit.expand,
                            alignment: Alignment.center,
                            children: [
                              // The Video Player (fitted & micro-overscanned to eliminate sub-pixel edge lines)
                              FittedBox(
                                fit: BoxFit.cover,
                                clipBehavior: Clip.hardEdge,
                                child: SizedBox(
                                  width: _controller.value.size.width > 0 ? _controller.value.size.width : 1080,
                                  height: _controller.value.size.height > 0 ? _controller.value.size.height : 1920,
                                  child: Transform.scale(
                                    scale: 1.006,
                                    child: VideoPlayer(_controller),
                                  ),
                                ),
                              ),

                              // Play/Pause Center Overlay Button
                              GestureDetector(
                                onTap: _togglePlayPause,
                                behavior: HitTestBehavior.opaque,
                                child: Container(
                                  color: Colors.transparent,
                                  child: Center(
                                    child: AnimatedOpacity(
                                      opacity: _isPlaying ? 0.0 : 1.0,
                                      duration: const Duration(milliseconds: 200),
                                      child: Container(
                                        padding: const EdgeInsets.all(16),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withOpacity(0.65),
                                          shape: BoxShape.circle,
                                          border: Border.all(color: AppTheme.hdlGold, width: 2),
                                        ),
                                        child: const Icon(
                                          Icons.play_arrow_rounded,
                                          color: Colors.white,
                                          size: 44,
                                        ),
                                      ),
                                    ),
                                  ),
                                ),
                              ),

                              // Crop Overlay (Active when Tab == Crop)
                              if (_activeTab == VideoEditTab.cropSize &&
                                  _selectedAspect != VideoCropAspect.original)
                                _buildCropOverlay(),
                            ],
                          ),
                        ),
                      ),
                    )
                  : const Center(
                      child: CircularProgressIndicator(color: AppTheme.hdlGold),
                    ),
            ),
          ),

          // 2. Bottom Controls Card
          _buildBottomCard(trimmedDuration),
        ],
      ),
    );
  }

  // --- CROP OVERLAY WIDGET ---
  Widget _buildCropOverlay() {
    return LayoutBuilder(
      builder: (context, constraints) {
        final double w = constraints.maxWidth;
        final double h = constraints.maxHeight;

        final double cropL = _cropRect.left * w;
        final double cropT = _cropRect.top * h;
        final double cropW = _cropRect.width * w;
        final double cropH = _cropRect.height * h;

        return Stack(
          children: [
            // Darkened Outer Mask
            ColorFiltered(
              colorFilter: ColorFilter.mode(Colors.black.withOpacity(0.55), BlendMode.srcOut),
              child: Stack(
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      color: Colors.transparent,
                    ),
                    child: Align(
                      alignment: Alignment.topLeft,
                      child: Container(
                        margin: EdgeInsets.only(left: cropL, top: cropT),
                        width: cropW,
                        height: cropH,
                        decoration: BoxDecoration(
                          color: Colors.black,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),

            // Crop Border & Grid Lines
            Positioned(
              left: cropL,
              top: cropT,
              width: cropW,
              height: cropH,
              child: Container(
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.hdlGold, width: 2.0),
                  borderRadius: BorderRadius.circular(6),
                ),
                child: Stack(
                  children: [
                    // Rule-of-Thirds Grid Lines
                    Row(
                      children: [
                        const Spacer(),
                        Container(width: 1, color: Colors.white24),
                        const Spacer(),
                        Container(width: 1, color: Colors.white24),
                        const Spacer(),
                      ],
                    ),
                    Column(
                      children: [
                        const Spacer(),
                        Container(height: 1, color: Colors.white24),
                        const Spacer(),
                        Container(height: 1, color: Colors.white24),
                        const Spacer(),
                      ],
                    ),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }

  // --- BOTTOM CONTROLS CARD ---
  Widget _buildBottomCard(double trimmedDuration) {
    return Container(
      decoration: const BoxDecoration(
        color: Color(0xFF141418),
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
        boxShadow: [
          BoxShadow(color: Colors.black54, blurRadius: 10, offset: Offset(0, -3)),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Mode Tab Selector (Trim Durasi vs Potong Ukuran)
            Padding(
              padding: const EdgeInsets.only(top: 14, left: 16, right: 16, bottom: 8),
              child: Row(
                children: [
                  Expanded(
                    child: _buildModeTabButton(
                      tab: VideoEditTab.trimDuration,
                      icon: Icons.timeline_rounded,
                      label: 'edit.tab_trim'.tr(),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: _buildModeTabButton(
                      tab: VideoEditTab.cropSize,
                      icon: Icons.crop_rounded,
                      label: 'edit.tab_crop'.tr(),
                    ),
                  ),
                ],
              ),
            ),

            const Divider(color: Colors.white12, height: 16),

            // Tab Content
            if (_activeTab == VideoEditTab.trimDuration)
              _buildTrimTabContent(trimmedDuration)
            else
              _buildCropTabContent(),

            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }

  Widget _buildModeTabButton({
    required VideoEditTab tab,
    required IconData icon,
    required String label,
  }) {
    final bool isSelected = _activeTab == tab;
    return InkWell(
      onTap: () => setState(() => _activeTab = tab),
      borderRadius: BorderRadius.circular(10),
      child: Container(
        padding: const EdgeInsets.symmetric(vertical: 10),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.hdlGold : const Color(0xFF222228),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(
            color: isSelected ? AppTheme.hdlGold : Colors.white12,
          ),
        ),
        child: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, size: 16, color: isSelected ? Colors.black : Colors.white70),
            const SizedBox(width: 6),
            Text(
              label,
              style: GoogleFonts.outfit(
                color: isSelected ? Colors.black : Colors.white70,
                fontSize: 12,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      ),
    );
  }

  // --- CONTENT: POTONG DURASI ---
  Widget _buildTrimTabContent(double trimmedDuration) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        children: [
          // Time Details Row
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _buildTimeBadge('edit.start'.tr(), _formatTime(_trimStartSec), Colors.white70),
              _buildTimeBadge(
                'edit.selected_duration'.tr(),
                '${trimmedDuration.toStringAsFixed(1)}s',
                AppTheme.hdlGold,
              ),
              _buildTimeBadge('edit.end'.tr(), _formatTime(_trimEndSec), Colors.white70),
            ],
          ),

          const SizedBox(height: 10),

          // Dual Scrubber RangeSlider
          if (_totalDurationSec > 0)
            RangeSlider(
              values: RangeValues(_trimStartSec, _trimEndSec),
              min: 0.0,
              max: _totalDurationSec,
              divisions: (_totalDurationSec * 10).toInt().clamp(10, 500),
              activeColor: AppTheme.hdlGold,
              inactiveColor: Colors.white24,
              labels: RangeLabels(
                _formatTime(_trimStartSec),
                _formatTime(_trimEndSec),
              ),
              onChanged: (values) {
                setState(() {
                  _trimStartSec = values.start;
                  _trimEndSec = values.end;
                });
                _controller.seekTo(Duration(milliseconds: (_trimStartSec * 1000).toInt()));
              },
            ),

          const SizedBox(height: 4),

          // Play Preview Button
          OutlinedButton.icon(
            style: OutlinedButton.styleFrom(
              foregroundColor: AppTheme.hdlGold,
              side: const BorderSide(color: AppTheme.hdlGold, width: 1.2),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            icon: Icon(
              _isPlaying && _isPreviewingTrim ? Icons.pause_rounded : Icons.play_arrow_rounded,
              size: 18,
            ),
            label: Text(
              _isPlaying && _isPreviewingTrim ? 'edit.pause_preview'.tr() : 'edit.play_preview'.tr(),
              style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 12),
            ),
            onPressed: _playTrimPreview,
          ),
        ],
      ),
    );
  }

  Widget _buildTimeBadge(String title, String value, Color color) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(title, style: GoogleFonts.inter(color: Colors.white38, fontSize: 10)),
        const SizedBox(height: 2),
        Text(
          value,
          style: GoogleFonts.outfit(color: color, fontSize: 14, fontWeight: FontWeight.bold),
        ),
      ],
    );
  }

  // --- CONTENT: POTONG UKURAN (CROP) ---
  Widget _buildCropTabContent() {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'edit.choose_aspect'.tr(),
            style: GoogleFonts.outfit(color: Colors.white54, fontSize: 11, fontWeight: FontWeight.bold),
          ),
          const SizedBox(height: 10),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _buildAspectChip('edit.aspect_original'.tr(), VideoCropAspect.original),
                _buildAspectChip('edit.aspect_1x1'.tr(), VideoCropAspect.square1x1),
                _buildAspectChip('edit.aspect_3x4'.tr(), VideoCropAspect.portrait3x4),
                _buildAspectChip('edit.aspect_9x16'.tr(), VideoCropAspect.portrait9x16),
                _buildAspectChip('edit.aspect_16x9'.tr(), VideoCropAspect.landscape16x9),
              ],
            ),
          ),
          const SizedBox(height: 10),
        ],
      ),
    );
  }

  Widget _buildAspectChip(String label, VideoCropAspect aspect) {
    final bool isSelected = _selectedAspect == aspect;
    return GestureDetector(
      onTap: () => _setCropAspect(aspect),
      child: Container(
        margin: const EdgeInsets.only(right: 8),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(
          color: isSelected ? AppTheme.hdlGold : const Color(0xFF222228),
          borderRadius: BorderRadius.circular(8),
          border: Border.all(
            color: isSelected ? AppTheme.hdlGold : Colors.white12,
          ),
        ),
        child: Text(
          label,
          style: GoogleFonts.inter(
            color: isSelected ? Colors.black : Colors.white70,
            fontSize: 11,
            fontWeight: isSelected ? FontWeight.bold : FontWeight.w500,
          ),
        ),
      ),
    );
  }
}
