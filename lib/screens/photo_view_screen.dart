import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:share_plus/share_plus.dart';
import 'package:video_player/video_player.dart';
import 'package:hdl_cam/core/utils/share_origin.dart';
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/locale_service.dart';
import 'package:hdl_cam/core/services/photo_storage_service.dart';
import 'package:hdl_cam/core/services/theme_service.dart';
import 'package:hdl_cam/core/services/video_watermark_service.dart';
import 'package:hdl_cam/core/services/watermark_queue_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';
import 'package:hdl_cam/screens/photo_edit_screen.dart';
import 'package:hdl_cam/screens/video_edit_screen.dart';

class PhotoViewScreen extends StatefulWidget {
  final List<WatermarkedPhoto>? photos;
  final int initialIndex;
  final WatermarkedPhoto? photo;
  final VoidCallback onDelete;

  const PhotoViewScreen({
    super.key,
    this.photos,
    this.initialIndex = 0,
    this.photo,
    required this.onDelete,
  });

  @override
  State<PhotoViewScreen> createState() => _PhotoViewScreenState();
}

class _PhotoViewScreenState extends State<PhotoViewScreen> with SingleTickerProviderStateMixin {
  late List<WatermarkedPhoto> _photos;
  late int _currentIndex;
  late PageController _pageController;

  // Video State
  VideoPlayerController? _videoController;
  bool _isVideoInitialized = false;
  bool _showControls = true;
  Timer? _hideControlsTimer;

  // Photo Zoom State
  bool _canScrollPage = true;
  int _activePointers = 0;
  double _currentZoomScale = 1.0;
  Offset _doubleTapPosition = Offset.zero;
  late AnimationController _zoomAnimController;
  Animation<Matrix4>? _zoomAnimation;
  TransformationController? _animTargetController;
  final Map<int, TransformationController> _transformControllers = {};
  StreamSubscription? _taskCompletedSubscription;

  @override
  void initState() {
    super.initState();
    if (widget.photos != null && widget.photos!.isNotEmpty) {
      _photos = List<WatermarkedPhoto>.from(widget.photos!);
    } else if (widget.photo != null) {
      _photos = [widget.photo!];
    } else {
      _photos = [];
    }
    _currentIndex = widget.initialIndex.clamp(0, _photos.isNotEmpty ? _photos.length - 1 : 0);
    _pageController = PageController(initialPage: _currentIndex);
    _zoomAnimController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 220),
    )..addListener(() {
        if (_zoomAnimation != null && _animTargetController != null) {
          _animTargetController!.value = _zoomAnimation!.value;
        }
      });

    if (_photos.isNotEmpty && _photos[_currentIndex].isVideo && !_photos[_currentIndex].isProcessing) {
      _initVideoPlayer(_photos[_currentIndex].path);
    }

    _taskCompletedSubscription = WatermarkQueueService.onTaskCompleted.stream.listen((data) {
      if (!mounted) return;
      final String? id = data['id'];
      final String? finalPath = data['finalPath'];
      final String? tempPath = data['tempPath'];

      if (finalPath != null) {
        bool changed = false;
        for (int i = 0; i < _photos.length; i++) {
          final p = _photos[i];
          if (p.id == id || p.path == tempPath || (p.previewPath != null && p.previewPath == tempPath)) {
            final File finalFile = File(finalPath);
            _photos[i] = WatermarkedPhoto(
              id: p.id,
              path: finalPath,
              previewPath: null,
              dateTaken: p.dateTaken,
              locationText: p.locationText,
              latitude: p.latitude,
              longitude: p.longitude,
              branchName: p.branchName,
              fileSize: finalFile.existsSync() ? finalFile.lengthSync() : p.fileSize,
              isProcessing: false,
            );
            changed = true;
            if (i == _currentIndex && _photos[i].isVideo) {
              _initVideoPlayer(finalPath);
            }
          }
        }
        if (changed && mounted) {
          setState(() {});
        }
      }
    });
  }

  void _startHideControlsTimer() {
    _hideControlsTimer?.cancel();
    if (_videoController != null && _videoController!.value.isPlaying) {
      _hideControlsTimer = Timer(const Duration(milliseconds: 3200), () {
        if (mounted && _videoController != null && _videoController!.value.isPlaying) {
          setState(() => _showControls = false);
        }
      });
    }
  }

  void _toggleControls() {
    setState(() => _showControls = !_showControls);
    if (_showControls && _videoController != null && _videoController!.value.isPlaying) {
      _startHideControlsTimer();
    }
  }

  Future<void> _initVideoPlayer(String videoPath) async {
    _hideControlsTimer?.cancel();
    _videoController?.dispose();
    _videoController = null;
    _isVideoInitialized = false;

    try {
      final controller = VideoPlayerController.file(File(videoPath));
      await controller.initialize();
      controller.setLooping(true);
      controller.addListener(() {
        if (mounted) setState(() {});
      });
      if (mounted) {
        setState(() {
          _videoController = controller;
          _isVideoInitialized = true;
        });
        controller.play();
        _startHideControlsTimer();
      }
    } catch (e) {
      debugPrint('Error initializing video player: $e');
    }
  }

  TransformationController _getTransformController(int index) {
    return _transformControllers.putIfAbsent(index, () {
      final controller = TransformationController();
      controller.addListener(() {
        if (index != _currentIndex || !mounted) return;
        final double scale = controller.value.storage[0].abs();
        final bool canScroll = scale <= 1.02 && _activePointers < 2;
        if ((scale - _currentZoomScale).abs() > 0.01 || canScroll != _canScrollPage) {
          setState(() {
            _currentZoomScale = scale;
            _canScrollPage = canScroll;
          });
        }
      });
      return controller;
    });
  }

  void _animateZoomTo(TransformationController controller, Matrix4 target) {
    _zoomAnimController.stop();
    _animTargetController = controller;
    _zoomAnimation = Matrix4Tween(
      begin: controller.value,
      end: target,
    ).animate(CurvedAnimation(parent: _zoomAnimController, curve: Curves.easeOutCubic));
    _zoomAnimController.forward(from: 0.0);
  }

  void _resetCurrentZoom({bool animate = true}) {
    final controller = _transformControllers[_currentIndex];
    if (controller == null) return;
    if (animate) {
      _animateZoomTo(controller, Matrix4.identity());
    } else {
      controller.value = Matrix4.identity();
    }
    if (mounted) {
      setState(() {
        _currentZoomScale = 1.0;
        _canScrollPage = _activePointers < 2;
      });
    }
  }

  void _stepZoom(double delta) {
    final controller = _getTransformController(_currentIndex);
    final Size screenSize = MediaQuery.of(context).size;
    final Offset center = Offset(screenSize.width / 2.0, screenSize.height / 2.0);
    final double currentScale = controller.value.storage[0].abs().clamp(0.5, 10.0);
    final double nextScale = (currentScale + delta).clamp(1.0, 6.0);
    if ((nextScale - 1.0).abs() < 0.05) {
      _animateZoomTo(controller, Matrix4.identity());
      return;
    }
    final double factor = nextScale / currentScale;
    final Matrix4 nextMatrix = controller.value.clone()
      ..translate(center.dx, center.dy)
      ..scale(factor, factor, 1.0)
      ..translate(-center.dx, -center.dy);
    _animateZoomTo(controller, nextMatrix);
  }

  void _handleDoubleTapZoom(int index) {
    final controller = _getTransformController(index);
    final double currentScale = controller.value.storage[0].abs();
    if (currentScale > 1.08) {
      _animateZoomTo(controller, Matrix4.identity());
    } else {
      const double targetScale = 2.6;
      final Offset pos = _doubleTapPosition;
      final Matrix4 zoomed = Matrix4.identity()
        ..translate(-pos.dx * (targetScale - 1.0), -pos.dy * (targetScale - 1.0))
        ..scale(targetScale, targetScale, 1.0);
      _animateZoomTo(controller, zoomed);
    }
  }

  void _onPageChanged(int index) {
    final prevController = _transformControllers[_currentIndex];
    if (prevController != null) {
      prevController.value = Matrix4.identity();
    }
    setState(() {
      _currentIndex = index;
      _currentZoomScale = _transformControllers[index]?.value.storage[0].abs() ?? 1.0;
      _canScrollPage = _currentZoomScale <= 1.02 && _activePointers < 2;
    });

    if (_photos.isNotEmpty && _photos[index].isVideo && !_photos[index].isProcessing) {
      _initVideoPlayer(_photos[index].path);
    } else {
      _hideControlsTimer?.cancel();
      _videoController?.pause();
      _videoController?.dispose();
      _videoController = null;
      _isVideoInitialized = false;
      if (mounted) setState(() {});
    }
  }

  @override
  void dispose() {
    _taskCompletedSubscription?.cancel();
    _hideControlsTimer?.cancel();
    _zoomAnimController.dispose();
    _pageController.dispose();
    _videoController?.dispose();
    for (var controller in _transformControllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  WatermarkedPhoto? get _currentPhoto =>
      _photos.isNotEmpty && _currentIndex < _photos.length ? _photos[_currentIndex] : null;

  Future<void> _shareMedia() async {
    final photo = _currentPhoto;
    if (photo == null) return;
    try {
      final xFile = XFile(photo.path);
      await Share.shareXFiles(
        [xFile],
        sharePositionOrigin: shareOriginOf(context),
        text: photo.isVideo ? 'photo_view.share_video_title'.tr() : 'photo_view.share_photo_title'.tr(),
      );
    } catch (e) {
      debugPrint('Error sharing media: $e');
      if (mounted) {
        AppTheme.showCustomAlert(
          context,
          message: 'photo_view.share_failed'.tr(namedArgs: {'error': '$e'}),
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  void _confirmDelete() {
    final photo = _currentPhoto;
    if (photo == null) return;

    final bool isDark = ThemeService.isDarkMode;
    final Color surfaceColor = isDark ? const Color(0xFF1E1E24) : Colors.white;
    final Color textPrimary = isDark ? Colors.white : const Color(0xFF1E2022);
    final Color textSecondary = isDark ? Colors.white70 : const Color(0xFF6C727A);

    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        backgroundColor: surfaceColor,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: AppTheme.primaryRed.withOpacity(0.3), width: 1.5),
        ),
        title: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(8),
              decoration: BoxDecoration(
                color: AppTheme.primaryRed.withOpacity(0.12),
                shape: BoxShape.circle,
              ),
              child: const Icon(Icons.delete_outline_rounded, color: AppTheme.primaryRed, size: 22),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                'photo_view.delete_title'.tr(),
                style: GoogleFonts.outfit(color: textPrimary, fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ),
        content: Text(
          'photo_view.delete_confirm'.tr(),
          style: GoogleFonts.inter(color: textSecondary, fontSize: 14),
        ),
        actions: [
          TextButton(
            child: Text(
              'common.cancel'.tr(),
              style: GoogleFonts.inter(color: textSecondary, fontWeight: FontWeight.w600),
            ),
            onPressed: () => Navigator.pop(ctx),
          ),
          ElevatedButton(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryRed,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
            ),
            child: Text(
              'common.delete'.tr(),
              style: GoogleFonts.outfit(color: Colors.white, fontWeight: FontWeight.bold),
            ),
            onPressed: () async {
              Navigator.pop(ctx);
              await _deleteCurrentPhoto();
            },
          ),
        ],
      ),
    );
  }

  Future<void> _deleteCurrentPhoto() async {
    final photo = _currentPhoto;
    if (photo == null) return;

    await PhotoStorageService.deletePhotos([photo]);
    widget.onDelete();

    if (!mounted) return;

    setState(() {
      _photos.removeAt(_currentIndex);
      if (_photos.isEmpty) {
        Navigator.pop(context);
        return;
      }
      if (_currentIndex >= _photos.length) {
        _currentIndex = _photos.length - 1;
      }
    });

    if (_photos.isNotEmpty) {
      _pageController.jumpToPage(_currentIndex);
      if (_photos[_currentIndex].isVideo) {
        _initVideoPlayer(_photos[_currentIndex].path);
      } else {
        _videoController?.dispose();
        _videoController = null;
        _isVideoInitialized = false;
      }
    }

    AppTheme.showCustomAlert(
      context,
      message: 'photo_view.delete_success'.tr(),
      icon: Icons.delete_outline_rounded,
      duration: const Duration(seconds: 1),
    );
  }

  Future<void> _openEditor() async {
    final photo = _currentPhoto;
    if (photo == null || photo.isProcessing) return;

    File? editedFile;
    if (photo.isVideo) {
      _videoController?.pause();
      editedFile = await Navigator.push<File>(
        context,
        MaterialPageRoute(
          builder: (context) => VideoEditScreen(photo: photo),
        ),
      );
    } else {
      editedFile = await Navigator.push<File>(
        context,
        MaterialPageRoute(
          builder: (context) => PhotoEditScreen(photo: photo),
        ),
      );
    }

    if (editedFile != null && mounted) {
      final newPhoto = WatermarkedPhoto(
        id: editedFile.path,
        path: editedFile.path,
        dateTaken: DateTime.now(),
        locationText: photo.locationText,
        branchName: photo.branchName,
        fileSize: editedFile.lengthSync(),
      );

      setState(() {
        _photos.insert(_currentIndex + 1, newPhoto);
        _currentIndex += 1;
      });

      _pageController.jumpToPage(_currentIndex);

      if (newPhoto.isVideo) {
        _initVideoPlayer(newPhoto.path);
      }

      widget.onDelete(); // Refresh gallery grid
    }
  }

  String _formatDuration(Duration duration) {
    final mins = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final secs = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$mins:$secs';
  }

  void _showInfoModal(BuildContext context) {
    final photo = _currentPhoto;
    if (photo == null) return;

    final String filename = photo.path.split(Platform.pathSeparator).last;
    final String dtLabel = '${LocaleService.dayName(photo.dateTaken)}, '
        '${LocaleService.shortDate(photo.dateTaken)} '
        '${LocaleService.time(photo.dateTaken)}';

    final bool isDark = ThemeService.isDarkMode;
    final Color surfaceColor = isDark ? const Color(0xFF1A1A1E) : Colors.white;
    final Color cardColor = isDark ? const Color(0xFF25252B) : const Color(0xFFF4F6F9);
    final Color borderColor = isDark ? const Color(0xFF33333D) : const Color(0xFFE2E5EA);
    final Color textPrimary = isDark ? Colors.white : const Color(0xFF1E2022);
    final Color textSecondary = isDark ? Colors.white70 : const Color(0xFF6C727A);
    final Color goldColor = isDark ? AppTheme.hdlGold : AppTheme.hdlGoldDark;

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(28)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Center(
                  child: Container(
                    width: 44,
                    height: 5,
                    decoration: BoxDecoration(
                      color: textSecondary.withOpacity(0.3),
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: goldColor.withOpacity(0.14),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Icon(Icons.info_outline_rounded, color: goldColor, size: 22),
                    ),
                    const SizedBox(width: 12),
                    Text(
                      'photo_view.info_title'.tr(),
                      style: GoogleFonts.outfit(
                        color: textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const Spacer(),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: textSecondary),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                Divider(color: borderColor, height: 24),
                _buildInfoCard(
                  cardColor: cardColor,
                  borderColor: borderColor,
                  icon: photo.isVideo ? Icons.videocam_rounded : Icons.image_rounded,
                  iconColor: photo.isVideo ? AppTheme.primaryRed : goldColor,
                  label: 'photo_view.file_name'.tr(),
                  value: filename,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(height: 10),
                _buildInfoCard(
                  cardColor: cardColor,
                  borderColor: borderColor,
                  icon: Icons.sd_storage_rounded,
                  iconColor: goldColor,
                  label: 'photo_view.file_size'.tr(),
                  value: photo.formattedSize,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(height: 10),
                _buildInfoCard(
                  cardColor: cardColor,
                  borderColor: borderColor,
                  icon: Icons.access_time_filled_rounded,
                  iconColor: goldColor,
                  label: 'photo_view.date_time'.tr(),
                  value: dtLabel,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                ),
                const SizedBox(height: 10),
                _buildInfoCard(
                  cardColor: cardColor,
                  borderColor: borderColor,
                  icon: Icons.location_on_rounded,
                  iconColor: AppTheme.primaryRed,
                  label: 'photo_view.location'.tr(),
                  value: photo.locationText,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  canCopy: true,
                ),
                const SizedBox(height: 10),
                _buildInfoCard(
                  cardColor: cardColor,
                  borderColor: borderColor,
                  icon: Icons.folder_open_rounded,
                  iconColor: goldColor,
                  label: 'photo_view.file_path'.tr(),
                  value: photo.path,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  canCopy: true,
                ),
                const SizedBox(height: 16),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildInfoCard({
    required Color cardColor,
    required Color borderColor,
    required IconData icon,
    required Color iconColor,
    required String label,
    required String value,
    required Color textPrimary,
    required Color textSecondary,
    bool canCopy = false,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(7),
            decoration: BoxDecoration(
              color: iconColor.withOpacity(0.12),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, color: iconColor, size: 18),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: GoogleFonts.inter(
                    color: textSecondary,
                    fontSize: 11,
                    fontWeight: FontWeight.w500,
                  ),
                ),
                const SizedBox(height: 2),
                SelectableText(
                  value,
                  style: GoogleFonts.inter(
                    color: textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
          if (canCopy)
            IconButton(
              icon: Icon(Icons.copy_rounded, size: 17, color: textSecondary),
              tooltip: 'photo_view.tooltip_copy'.tr(),
              onPressed: () {
                Clipboard.setData(ClipboardData(text: value));
                AppTheme.showCustomAlert(
                  context,
                  message: 'photo_view.copied_toast'.tr(),
                  icon: Icons.check_circle_rounded,
                  duration: const Duration(seconds: 1),
                );
              },
            ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    LocaleService.update(context.locale);

    final photo = _currentPhoto;
    final bool isDark = ThemeService.isDarkMode;

    final Color bgColor = isDark ? const Color(0xFF0F0F12) : const Color(0xFFF6F7F9);
    final Color surfaceColor = isDark ? const Color(0xFF18181C) : Colors.white;
    final Color textPrimary = isDark ? Colors.white : const Color(0xFF1E2022);
    final Color textSecondary = isDark ? Colors.white70 : const Color(0xFF6C727A);
    final Color borderColor = isDark ? const Color(0xFF28282E) : const Color(0xFFE5E7EB);
    final Color goldColor = isDark ? AppTheme.hdlGold : AppTheme.hdlGoldDark;

    if (photo == null) {
      return Scaffold(
        backgroundColor: bgColor,
        body: const Center(child: CircularProgressIndicator(color: AppTheme.primaryRed)),
      );
    }

    final String filename = photo.path.split(Platform.pathSeparator).last;
    final bool isLongImage = photo.path.toLowerCase().contains('kolase') ||
        photo.path.toLowerCase().contains('collage') ||
        photo.path.toLowerCase().contains('long');

    return Scaffold(
      backgroundColor: bgColor,
      extendBodyBehindAppBar: true,
      // 1. Top AppBar with Filename, Counter Badge, Share, Info & Delete Actions
      appBar: PreferredSize(
        preferredSize: const Size.fromHeight(60),
        child: AnimatedOpacity(
          opacity: _showControls ? 1.0 : 0.0,
          duration: const Duration(milliseconds: 250),
          child: IgnorePointer(
            ignoring: !_showControls,
            child: Container(
              decoration: BoxDecoration(
                color: surfaceColor.withOpacity(isDark ? 0.88 : 0.94),
                border: Border(bottom: BorderSide(color: borderColor)),
                boxShadow: [
                  BoxShadow(
                    color: Colors.black.withOpacity(isDark ? 0.25 : 0.06),
                    blurRadius: 12,
                    offset: const Offset(0, 2),
                  ),
                ],
              ),
              child: SafeArea(
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  child: Row(
                    children: [
                      // Back Button
                      IconButton(
                        icon: Icon(Icons.arrow_back_ios_new_rounded, color: textPrimary, size: 20),
                        onPressed: () => Navigator.pop(context),
                        tooltip: 'photo_view.tooltip_back'.tr(),
                      ),

                      // Title, Subtitle, & Badge
                      Expanded(
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Flexible(
                                  child: Text(
                                    filename,
                                    style: GoogleFonts.outfit(
                                      color: textPrimary,
                                      fontSize: 14,
                                      fontWeight: FontWeight.bold,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                _buildFormatBadge(photo: photo, isLongImage: isLongImage),
                              ],
                            ),
                            Text(
                              '${_currentIndex + 1} ${'photo_view.of'.tr()} ${_photos.length} • ${LocaleService.galleryDateTime(photo.dateTaken)}',
                              style: GoogleFonts.inter(
                                color: textSecondary,
                                fontSize: 11,
                                fontWeight: FontWeight.w500,
                              ),
                            ),
                          ],
                        ),
                      ),

                      if (photo.isProcessing)
                        Container(
                          margin: const EdgeInsets.symmetric(horizontal: 10),
                          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                          decoration: BoxDecoration(
                            color: AppTheme.hdlGold.withOpacity(0.15),
                            borderRadius: BorderRadius.circular(12),
                            border: Border.all(color: AppTheme.hdlGold, width: 1),
                          ),
                          child: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const SizedBox(
                                width: 12,
                                height: 12,
                                child: CircularProgressIndicator(color: AppTheme.hdlGold, strokeWidth: 2),
                              ),
                              const SizedBox(width: 6),
                              Text(
                                'Memproses...',
                                style: GoogleFonts.outfit(
                                  color: AppTheme.hdlGold,
                                  fontSize: 11,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                            ],
                          ),
                        )
                      else ...[
                        // Edit Icon Button (Photo Marker/Draw or Video Trim/Crop)
                        IconButton(
                          icon: Icon(
                            photo.isVideo ? Icons.content_cut_rounded : Icons.auto_fix_high_rounded,
                            color: goldColor,
                            size: 21,
                          ),
                          tooltip: photo.isVideo ? 'Edit Video' : 'Edit Foto',
                          onPressed: _openEditor,
                        ),

                        // Dedicated Share Icon Button
                        IconButton(
                          icon: const Icon(Icons.share_rounded, color: AppTheme.primaryRed, size: 22),
                          tooltip: 'photo_view.tooltip_share'.tr(),
                          onPressed: _shareMedia,
                        ),

                        // Information Icon Button
                        IconButton(
                          icon: Icon(Icons.info_outline_rounded, color: goldColor, size: 22),
                          tooltip: 'photo_view.tooltip_info'.tr(),
                          onPressed: () => _showInfoModal(context),
                        ),

                        // Delete Icon Button
                        IconButton(
                          icon: const Icon(Icons.delete_outline_rounded, color: Colors.redAccent, size: 22),
                          tooltip: 'photo_view.tooltip_delete'.tr(),
                          onPressed: _confirmDelete,
                        ),
                      ],
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),

      // 2. Body with Horizontal Swipe PageView, Multi-Touch Zoom Listener & Elegant Bottom Footer
      body: Stack(
        fit: StackFit.expand,
        children: [
          // Listener tracks active touch pointers so 2-finger pinch immediately locks PageView
          Listener(
            onPointerDown: (_) {
              _activePointers++;
              if (_activePointers >= 2 && _canScrollPage) {
                setState(() => _canScrollPage = false);
              }
            },
            onPointerUp: (_) {
              _activePointers = (_activePointers - 1).clamp(0, 10);
              final bool shouldScroll = _activePointers < 2 && _currentZoomScale <= 1.02;
              if (shouldScroll != _canScrollPage) {
                setState(() => _canScrollPage = shouldScroll);
              }
            },
            onPointerCancel: (_) {
              _activePointers = (_activePointers - 1).clamp(0, 10);
              final bool shouldScroll = _activePointers < 2 && _currentZoomScale <= 1.02;
              if (shouldScroll != _canScrollPage) {
                setState(() => _canScrollPage = shouldScroll);
              }
            },
            child: PageView.builder(
              controller: _pageController,
              physics: (_canScrollPage && _activePointers < 2)
                  ? const BouncingScrollPhysics()
                  : const NeverScrollableScrollPhysics(),
              itemCount: _photos.length,
              onPageChanged: _onPageChanged,
              itemBuilder: (context, index) {
                final item = _photos[index];
                if (item.isVideo && index == _currentIndex) {
                  return GestureDetector(
                    onTap: _toggleControls,
                    behavior: HitTestBehavior.opaque,
                    child: _buildVideoPlayerView(
                      isDark: isDark,
                      surfaceColor: surfaceColor,
                      borderColor: borderColor,
                    ),
                  );
                }
                return GestureDetector(
                  onTap: _toggleControls,
                  onDoubleTapDown: item.isVideo
                      ? null
                      : (details) {
                          _doubleTapPosition = details.localPosition;
                        },
                  onDoubleTap: (item.isVideo || item.isProcessing)
                      ? null
                      : () => _handleDoubleTapZoom(index),
                  behavior: HitTestBehavior.opaque,
                  child: _buildPhotoViewer(
                    item: item,
                    index: index,
                    isDark: isDark,
                  ),
                );
              },
            ),
          ),

          // Floating Zoom Level & Reset Pill when image is zoomed in
          if (!photo.isVideo && _currentZoomScale > 1.05)
            Positioned(
              bottom: MediaQuery.of(context).padding.bottom + (_showControls ? 86 : 24),
              left: 0,
              right: 0,
              child: Center(
                child: Material(
                  color: Colors.transparent,
                  child: InkWell(
                    onTap: () => _resetCurrentZoom(animate: true),
                    borderRadius: BorderRadius.circular(24),
                    child: Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 7),
                      decoration: BoxDecoration(
                        color: Colors.black.withOpacity(0.75),
                        borderRadius: BorderRadius.circular(24),
                        border: Border.all(color: goldColor.withOpacity(0.8), width: 1.2),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.3),
                            blurRadius: 10,
                            offset: const Offset(0, 3),
                          ),
                        ],
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(Icons.zoom_out_map_rounded, color: goldColor, size: 15),
                          const SizedBox(width: 6),
                          Text(
                            '${_currentZoomScale.toStringAsFixed(1)}x • ${'common.reset_zoom'.tr()}',
                            style: GoogleFonts.outfit(
                              color: Colors.white,
                              fontSize: 12,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),

          // 3. Clean Elegant Footer
          Positioned(
            bottom: 0,
            left: 0,
            right: 0,
            child: AnimatedOpacity(
              opacity: _showControls ? 1.0 : 0.0,
              duration: const Duration(milliseconds: 250),
              child: IgnorePointer(
                ignoring: !_showControls,
                child: photo.isVideo
                    ? _buildVideoFooter(
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                      )
                    : _buildPhotoFooter(
                        photo: photo,
                        isDark: isDark,
                        surfaceColor: surfaceColor,
                        borderColor: borderColor,
                        textPrimary: textPrimary,
                        textSecondary: textSecondary,
                        goldColor: goldColor,
                      ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildFormatBadge({required WatermarkedPhoto photo, required bool isLongImage}) {
    if (photo.isVideo) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.primaryRed.withOpacity(0.15),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.primaryRed, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.videocam_rounded, color: AppTheme.primaryRed, size: 12),
            const SizedBox(width: 3),
            Text(
              'VIDEO',
              style: GoogleFonts.outfit(
                color: AppTheme.primaryRed,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    } else if (isLongImage) {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: AppTheme.hdlGold.withOpacity(0.2),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: AppTheme.hdlGoldDark, width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.swap_vert_rounded, color: AppTheme.hdlGoldDark, size: 12),
            const SizedBox(width: 3),
            Text(
              'KOLASE',
              style: GoogleFonts.outfit(
                color: AppTheme.hdlGoldDark,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    } else {
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
        decoration: BoxDecoration(
          color: Colors.blueAccent.withOpacity(0.12),
          borderRadius: BorderRadius.circular(10),
          border: Border.all(color: Colors.blueAccent.withOpacity(0.7), width: 1),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.photo_camera_rounded, color: Colors.blueAccent, size: 11),
            const SizedBox(width: 3),
            Text(
              'FOTO',
              style: GoogleFonts.outfit(
                color: Colors.blueAccent,
                fontSize: 10,
                fontWeight: FontWeight.bold,
              ),
            ),
          ],
        ),
      );
    }
  }

  Widget _buildProcessingOverlay({required bool isVideo}) {
    return Center(
      child: Container(
        margin: const EdgeInsets.symmetric(horizontal: 32),
        padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 22),
        decoration: BoxDecoration(
          color: Colors.black.withOpacity(0.82),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppTheme.hdlGold.withOpacity(0.6), width: 1.5),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withOpacity(0.6),
              blurRadius: 24,
              spreadRadius: 4,
            ),
          ],
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const SizedBox(
              width: 36,
              height: 36,
              child: CircularProgressIndicator(
                color: AppTheme.hdlGold,
                strokeWidth: 3,
              ),
            ),
            const SizedBox(height: 16),
            Text(
              isVideo ? 'Menyimpan Watermark Video...' : 'Menyimpan Watermark Foto...',
              style: GoogleFonts.outfit(
                color: Colors.white,
                fontSize: 16,
                fontWeight: FontWeight.bold,
              ),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 6),
            Text(
              isVideo
                  ? 'Video sedang distempel watermark dan disimpan di latar belakang.'
                  : 'Foto sedang distempel watermark dan disimpan di latar belakang.',
              style: GoogleFonts.inter(
                color: Colors.white70,
                fontSize: 12,
              ),
              textAlign: TextAlign.center,
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildPhotoViewer({
    required WatermarkedPhoto item,
    required int index,
    required bool isDark,
  }) {
    final double topSafePad = MediaQuery.of(context).padding.top + 68.0;
    final double bottomSafePad = MediaQuery.of(context).padding.bottom + 88.0;

    if (item.isVideo) {
      if (!item.hasThumbnail) {
        VideoWatermarkService.getVideoThumbnail(item.path).then((thumb) {
          if (thumb != null && mounted) {
            setState(() {});
          }
        });
      }

      final String? thumbPath = item.previewPath ?? (item.hasThumbnail ? item.thumbnailPath : null);
      final File? thumbFile = (thumbPath != null && File(thumbPath).existsSync()) ? File(thumbPath) : null;

      return Center(
        child: Padding(
          padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: isDark
                      ? []
                      : [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.12),
                            blurRadius: 24,
                            offset: const Offset(0, 6),
                          ),
                        ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: thumbFile != null
                      ? Image.file(
                          thumbFile,
                          fit: BoxFit.contain,
                          errorBuilder: (context, error, stackTrace) => Container(
                            color: Colors.black87,
                            alignment: Alignment.center,
                            child: const Icon(Icons.videocam_rounded, color: Colors.white54, size: 48),
                          ),
                        )
                      : Container(
                          color: Colors.black87,
                          alignment: Alignment.center,
                          child: const Icon(Icons.videocam_rounded, color: Colors.white54, size: 48),
                        ),
                ),
              ),
              // Play button overlay
              Container(
                padding: const EdgeInsets.all(18),
                decoration: BoxDecoration(
                  color: Colors.black.withOpacity(0.65),
                  shape: BoxShape.circle,
                  border: Border.all(color: AppTheme.primaryRed, width: 2),
                ),
                child: const Icon(
                  Icons.play_arrow_rounded,
                  color: Colors.white,
                  size: 48,
                ),
              ),
            ],
          ),
        ),
      );
    }

    final bool isLong = item.path.toLowerCase().contains('kolase') ||
        item.path.toLowerCase().contains('collage') ||
        item.path.toLowerCase().contains('long');

    final imageWidget = Container(
      decoration: BoxDecoration(
        boxShadow: isDark
            ? []
            : [
                BoxShadow(
                  color: Colors.black.withOpacity(0.08),
                  blurRadius: 20,
                  offset: const Offset(0, 4),
                ),
              ],
      ),
      child: Image.file(
        File(item.previewPath ?? item.path),
        fit: isLong ? BoxFit.fitWidth : BoxFit.contain,
        errorBuilder: (context, error, stackTrace) => Container(
          color: Colors.black12,
          padding: const EdgeInsets.all(24),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.broken_image_rounded, color: Colors.white54, size: 44),
              const SizedBox(height: 8),
              Text(
                'Gagal memuat gambar',
                style: GoogleFonts.inter(color: Colors.white54, fontSize: 12),
              ),
            ],
          ),
        ),
      ),
    );

    if (item.isProcessing) {
      return Stack(
        alignment: Alignment.center,
        children: [
          Center(
            child: Padding(
              padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
              child: imageWidget,
            ),
          ),
          _buildProcessingOverlay(isVideo: false),
        ],
      );
    }

    final transformController = _getTransformController(index);
    final bool itemZoomed = transformController.value.storage[0].abs() > 1.02;

    if (isLong) {
      return SizedBox.expand(
        child: InteractiveViewer(
          transformationController: transformController,
          minScale: 1.0,
          maxScale: 6.0,
          panEnabled: true,
          scaleEnabled: true,
          clipBehavior: Clip.none,
          boundaryMargin: const EdgeInsets.all(80),
          child: SingleChildScrollView(
            physics: (_activePointers >= 2 || itemZoomed)
                ? const NeverScrollableScrollPhysics()
                : const BouncingScrollPhysics(),
            padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
            child: imageWidget,
          ),
        ),
      );
    }

    return SizedBox.expand(
      child: InteractiveViewer(
        transformationController: transformController,
        minScale: 1.0,
        maxScale: 6.0,
        panEnabled: true,
        scaleEnabled: true,
        clipBehavior: Clip.none,
        boundaryMargin: const EdgeInsets.all(80),
        child: Center(
          child: Padding(
            padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
            child: imageWidget,
          ),
        ),
      ),
    );
  }

  Widget _buildVideoPlayerView({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
  }) {
    final photo = _currentPhoto;
    final double topSafePad = MediaQuery.of(context).padding.top + 68.0;
    final double bottomSafePad = MediaQuery.of(context).padding.bottom + 96.0;

    if (photo != null && photo.isProcessing) {
      final String? thumbPath = photo.previewPath ?? (photo.hasThumbnail ? photo.thumbnailPath : null);
      final File? thumbFile = (thumbPath != null && File(thumbPath).existsSync()) ? File(thumbPath) : null;
      return Stack(
        alignment: Alignment.center,
        children: [
          if (thumbFile != null)
            Center(
              child: Padding(
                padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
                child: Image.file(
                  thumbFile,
                  fit: BoxFit.contain,
                  errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                ),
              ),
            ),
          _buildProcessingOverlay(isVideo: true),
        ],
      );
    }

    if (!_isVideoInitialized || _videoController == null) {
      final String? thumbPath = photo?.previewPath ?? (photo != null && photo.hasThumbnail ? photo.thumbnailPath : null);
      final File? thumbFile = (thumbPath != null && File(thumbPath).existsSync()) ? File(thumbPath) : null;
      return Stack(
        alignment: Alignment.center,
        children: [
          if (thumbFile != null)
            Center(
              child: Padding(
                padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: Image.file(
                    thumbFile,
                    fit: BoxFit.contain,
                    errorBuilder: (_, __, ___) => const SizedBox.shrink(),
                  ),
                ),
              ),
            ),
          Container(
            color: Colors.black54,
            child: const Center(
              child: CircularProgressIndicator(color: AppTheme.primaryRed),
            ),
          ),
        ],
      );
    }

    final isPlaying = _videoController!.value.isPlaying;
    final Size vidSize = _videoController!.value.size;
    final double vidW = vidSize.width > 0 ? vidSize.width : 1080.0;
    final double vidH = vidSize.height > 0 ? vidSize.height : 1920.0;
    final double aspect = _videoController!.value.aspectRatio > 0
        ? _videoController!.value.aspectRatio
        : (vidW / vidH);

    return Stack(
      alignment: Alignment.center,
      children: [
        // Center Video Canvas (No black backing container outside ClipRRect + micro-overscan to eliminate top black edge line)
        Center(
          child: Padding(
            padding: EdgeInsets.only(top: topSafePad, bottom: bottomSafePad, left: 8, right: 8),
            child: AspectRatio(
              aspectRatio: aspect,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: isDark
                      ? []
                      : [
                          BoxShadow(
                            color: Colors.black.withOpacity(0.12),
                            blurRadius: 24,
                            offset: const Offset(0, 6),
                          ),
                        ],
                ),
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(16),
                  child: FittedBox(
                    fit: BoxFit.cover,
                    clipBehavior: Clip.hardEdge,
                    child: SizedBox(
                      width: vidW,
                      height: vidH,
                      child: Transform.scale(
                        scale: 1.006,
                        child: VideoPlayer(_videoController!),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),

        // Big Center Play Button Overlay when paused
        if (!isPlaying)
          GestureDetector(
            onTap: () {
              _videoController!.play();
              _startHideControlsTimer();
            },
            child: Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: Colors.black.withOpacity(0.65),
                shape: BoxShape.circle,
                border: Border.all(color: AppTheme.primaryRed, width: 2),
                boxShadow: [
                  BoxShadow(
                    color: AppTheme.primaryRed.withOpacity(0.4),
                    blurRadius: 20,
                    offset: const Offset(0, 4),
                  ),
                ],
              ),
              child: const Icon(
                Icons.play_arrow_rounded,
                color: Colors.white,
                size: 52,
              ),
            ),
          ),
      ],
    );
  }

  // Elegant Photo Info Footer (Replacing previous bottom action buttons)
  Widget _buildPhotoFooter({
    required WatermarkedPhoto photo,
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
    required Color goldColor,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
      decoration: BoxDecoration(
        color: surfaceColor.withOpacity(isDark ? 0.90 : 0.95),
        border: Border(top: BorderSide(color: borderColor)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Row(
          children: [
            // Page Position Counter Pill (e.g. "3 / 15")
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              decoration: BoxDecoration(
                color: AppTheme.primaryRed.withOpacity(0.1),
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: AppTheme.primaryRed.withOpacity(0.3)),
              ),
              child: Text(
                '${_currentIndex + 1} / ${_photos.length}',
                style: GoogleFonts.outfit(
                  color: AppTheme.primaryRed,
                  fontSize: 12,
                  fontWeight: FontWeight.bold,
                ),
              ),
            ),
            const SizedBox(width: 14),

            // Metadata Detail (Location & Time)
            Expanded(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Icon(Icons.location_on_rounded, size: 13, color: AppTheme.primaryRed),
                      const SizedBox(width: 4),
                      Expanded(
                        child: Text(
                          photo.locationText,
                          style: GoogleFonts.outfit(
                            color: textPrimary,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 2),
                  Text(
                    photo.isProcessing
                        ? '${LocaleService.shortDate(photo.dateTaken)} • Sedang Memproses Watermark'
                        : '${LocaleService.shortDate(photo.dateTaken)} • ${photo.formattedSize}',
                    style: GoogleFonts.inter(
                      color: photo.isProcessing ? AppTheme.hdlGold : textSecondary,
                      fontSize: 11,
                      fontWeight: FontWeight.w500,
                    ),
                  ),
                ],
              ),
            ),

            // Quick Zoom Out / Zoom In Controls
            if (!photo.isProcessing)
              Container(
                decoration: BoxDecoration(
                  color: isDark ? Colors.white.withOpacity(0.07) : Colors.black.withOpacity(0.05),
                  borderRadius: BorderRadius.circular(20),
                  border: Border.all(color: borderColor),
                ),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _currentZoomScale > 1.02 ? () => _stepZoom(-0.8) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Icon(
                          Icons.zoom_out_rounded,
                          size: 18,
                          color: _currentZoomScale > 1.02 ? textPrimary : textSecondary.withOpacity(0.35),
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _currentZoomScale > 1.02
                          ? () => _resetCurrentZoom(animate: true)
                          : () => _stepZoom(1.0),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                        child: Text(
                          '${_currentZoomScale.toStringAsFixed(1)}x',
                          style: GoogleFonts.outfit(
                            color: _currentZoomScale > 1.05 ? goldColor : textSecondary,
                            fontSize: 11,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ),
                    GestureDetector(
                      behavior: HitTestBehavior.opaque,
                      onTap: _currentZoomScale < 5.95 ? () => _stepZoom(0.8) : null,
                      child: Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
                        child: Icon(
                          Icons.zoom_in_rounded,
                          size: 18,
                          color: _currentZoomScale < 5.95 ? textPrimary : textSecondary.withOpacity(0.35),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }

  // Elegant Video Scrubber & Playback Footer
  Widget _buildVideoFooter({
    required bool isDark,
    required Color surfaceColor,
    required Color borderColor,
    required Color textPrimary,
    required Color textSecondary,
  }) {
    final position = _videoController?.value.position ?? Duration.zero;
    final duration = _videoController?.value.duration ?? Duration.zero;
    final isPlaying = _videoController?.value.isPlaying ?? false;

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
      decoration: BoxDecoration(
        color: surfaceColor.withOpacity(isDark ? 0.90 : 0.95),
        border: Border(top: BorderSide(color: borderColor)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(isDark ? 0.35 : 0.08),
            blurRadius: 16,
            offset: const Offset(0, -3),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            // Video Scrubber Progress
            if (_videoController != null)
              VideoProgressIndicator(
                _videoController!,
                allowScrubbing: true,
                colors: const VideoProgressColors(
                  playedColor: AppTheme.primaryRed,
                  bufferedColor: Colors.white24,
                  backgroundColor: Colors.black12,
                ),
                padding: const EdgeInsets.symmetric(vertical: 4),
              ),
            const SizedBox(height: 6),

            // Control & Time Row
            Row(
              children: [
                // Play / Pause Toggle Button
                IconButton(
                  icon: Icon(
                    isPlaying ? Icons.pause_circle_filled_rounded : Icons.play_circle_fill_rounded,
                    color: AppTheme.primaryRed,
                    size: 32,
                  ),
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(),
                  onPressed: () {
                    setState(() {
                      if (isPlaying) {
                        _videoController?.pause();
                        _hideControlsTimer?.cancel();
                        _showControls = true;
                      } else {
                        _videoController?.play();
                        _startHideControlsTimer();
                      }
                    });
                  },
                ),
                const SizedBox(width: 10),

                // Time Duration
                Text(
                  '${_formatDuration(position)} / ${_formatDuration(duration)}',
                  style: GoogleFonts.outfit(
                    color: textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w600,
                  ),
                ),

                const Spacer(),

                // Page Position Pill
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(
                    color: AppTheme.primaryRed.withOpacity(0.1),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    '${_currentIndex + 1} / ${_photos.length}',
                    style: GoogleFonts.outfit(
                      color: AppTheme.primaryRed,
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ),
                const SizedBox(width: 8),

                // Replay Button
                IconButton(
                  icon: Icon(
                    Icons.replay_rounded,
                    color: textSecondary,
                    size: 20,
                  ),
                  tooltip: 'photo_view.tooltip_replay'.tr(),
                  onPressed: () {
                    _videoController?.seekTo(Duration.zero);
                    _videoController?.play();
                    _startHideControlsTimer();
                  },
                ),

                // Open In External Player Button
                if (_currentPhoto != null)
                  IconButton(
                    icon: Icon(
                      Icons.open_in_new_rounded,
                      color: textSecondary,
                      size: 19,
                    ),
                    tooltip: 'photo_view.tooltip_external'.tr(),
                    onPressed: () => VideoWatermarkService.openVideo(_currentPhoto!.path),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
