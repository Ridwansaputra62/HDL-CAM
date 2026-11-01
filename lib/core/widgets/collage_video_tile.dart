import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:video_player/video_player.dart';
import 'package:hdl_cam/core/models/photo_crop_data.dart';

/// Interactive video tile that plays and loops video smoothly inside collage slots
class CollageVideoTile extends StatefulWidget {
  final String videoPath;
  final String? thumbnailPath;
  final PhotoSizeMode photoSizeMode;
  final PhotoCropData crop;
  final double columnWidth;
  final bool isTransparentForExport;
  final bool hideOverlayBadges;
  final VoidCallback? onTap;
  final VoidCallback? onDoubleTap;

  const CollageVideoTile({
    super.key,
    required this.videoPath,
    this.thumbnailPath,
    required this.photoSizeMode,
    required this.crop,
    required this.columnWidth,
    this.isTransparentForExport = false,
    this.hideOverlayBadges = false,
    this.onTap,
    this.onDoubleTap,
  });

  @override
  State<CollageVideoTile> createState() => _CollageVideoTileState();
}

class _CollageVideoTileState extends State<CollageVideoTile> with WidgetsBindingObserver {
  VideoPlayerController? _controller;
  bool _isInitialized = false;
  bool _hasError = false;
  bool _isMuted = true;
  bool _isPlaying = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _initPlayer();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (_controller == null || !_isInitialized) return;
    if (state == AppLifecycleState.resumed) {
      _controller!.play();
    } else if (state == AppLifecycleState.paused) {
      _controller!.pause();
    }
  }

  @override
  void didUpdateWidget(covariant CollageVideoTile oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.videoPath != widget.videoPath) {
      _disposeController();
      _initPlayer();
    } else if (_isInitialized && _controller != null) {
      if (!_controller!.value.isPlaying) {
        _controller!.play();
      }
    }
  }

  Future<void> _initPlayer() async {
    final file = File(widget.videoPath);
    if (!file.existsSync()) return;

    try {
      final ctrl = VideoPlayerController.file(
        file,
        videoPlayerOptions: VideoPlayerOptions(mixWithOthers: true),
      );
      await ctrl.initialize();
      await ctrl.setLooping(true);
      await ctrl.setVolume(0.0);
      await ctrl.play();

      ctrl.addListener(_playerListener);

      if (mounted) {
        setState(() {
          _controller = ctrl;
          _isInitialized = true;
          _hasError = false;
          _isPlaying = ctrl.value.isPlaying;
          _isMuted = true;
        });

        if (!ctrl.value.isPlaying) {
          await ctrl.play();
        }
      }
    } catch (e) {
      debugPrint('Error initializing CollageVideoTile: $e');
      if (mounted) {
        setState(() {
          _hasError = true;
        });
      }
    }
  }

  void _playerListener() {
    if (!mounted || _controller == null) return;
    final bool isPlaying = _controller!.value.isPlaying;
    if (isPlaying != _isPlaying) {
      setState(() {
        _isPlaying = isPlaying;
      });
    }
    if (_controller!.value.hasError && !_hasError) {
      setState(() {
        _hasError = true;
      });
    }
  }

  void _togglePlayPause() {
    if (_controller == null || !_isInitialized) return;
    if (_controller!.value.isPlaying) {
      _controller!.pause();
    } else {
      _controller!.play();
    }
  }

  void _toggleMute() {
    if (_controller == null || !_isInitialized) return;
    setState(() {
      if (_isMuted) {
        _controller!.setVolume(1.0);
        _isMuted = false;
      } else {
        _controller!.setVolume(0.0);
        _isMuted = true;
      }
    });
  }

  void _disposeController() {
    _controller?.removeListener(_playerListener);
    _controller?.dispose();
    _controller = null;
    _isInitialized = false;
    _hasError = false;
    _isPlaying = false;
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _disposeController();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (widget.isTransparentForExport) {
      // Slot becomes transparent window so underlying video shines through
      final double aspect = widget.photoSizeMode == PhotoSizeMode.square
          ? 1.0
          : (_isInitialized && _controller != null && _controller!.value.aspectRatio > 0
              ? _controller!.value.aspectRatio
              : (3.0 / 4.0));
      return SizedBox(
        width: widget.columnWidth,
        height: widget.photoSizeMode == PhotoSizeMode.square
            ? widget.columnWidth
            : widget.columnWidth / aspect,
        child: const ColoredBox(color: Colors.transparent),
      );
    }

    final bool canPlay = _isInitialized &&
        _controller != null &&
        !_hasError &&
        _controller!.value.isInitialized;

    final double aspect = widget.photoSizeMode == PhotoSizeMode.square
        ? 1.0
        : (canPlay && _controller!.value.aspectRatio > 0
            ? _controller!.value.aspectRatio
            : (3.0 / 4.0));

    final double boxHeight = widget.photoSizeMode == PhotoSizeMode.square
        ? widget.columnWidth
        : widget.columnWidth / aspect;

    if (widget.isTransparentForExport) {
      return SizedBox(
        width: widget.columnWidth,
        height: boxHeight,
        child: const ColoredBox(color: Colors.transparent),
      );
    }

    return SizedBox(
      width: widget.columnWidth,
      height: boxHeight,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(6),
        child: Stack(
          fit: StackFit.expand,
          children: [
            // Video Player or Fallback Thumbnail
            if (canPlay)
              GestureDetector(
                onTap: widget.onTap ?? _togglePlayPause,
                onDoubleTap: widget.onDoubleTap,
                child: _buildCroppedVideoPlayer(widget.columnWidth, boxHeight),
              )
            else if (widget.thumbnailPath != null && File(widget.thumbnailPath!).existsSync())
              _buildCroppedThumbnail(widget.columnWidth, boxHeight)
            else
              Container(
                color: Colors.black87,
                child: const Center(
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                ),
              ),

            // Video Running Badge (Bottom-Left)
            if (!widget.hideOverlayBadges)
              Positioned(
                bottom: 6,
                left: 6,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  decoration: BoxDecoration(
                    color: Colors.black.withOpacity(0.8),
                    borderRadius: BorderRadius.circular(6),
                    border: Border.all(color: Colors.white24, width: 0.8),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        _isPlaying ? Icons.play_arrow_rounded : Icons.pause_rounded,
                        color: Colors.redAccent,
                        size: 13,
                      ),
                      const SizedBox(width: 3),
                      Text(
                        'VIDEO',
                        style: GoogleFonts.outfit(
                          color: Colors.white,
                          fontSize: 9,
                          fontWeight: FontWeight.bold,
                          letterSpacing: 0.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ),

            // Sound Toggle Button (Bottom-Right)
            if (_isInitialized && !widget.hideOverlayBadges)
              Positioned(
                bottom: 6,
                right: 6,
                child: GestureDetector(
                  onTap: _toggleMute,
                  child: Container(
                    padding: const EdgeInsets.all(4),
                    decoration: BoxDecoration(
                      color: Colors.black.withOpacity(0.8),
                      shape: BoxShape.circle,
                      border: Border.all(color: Colors.white24, width: 0.8),
                    ),
                    child: Icon(
                      _isMuted ? Icons.volume_off_rounded : Icons.volume_up_rounded,
                      color: _isMuted ? Colors.white70 : Colors.amberAccent,
                      size: 14,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }

  Widget _buildCroppedVideoPlayer(double boxWidth, double boxHeight) {
    final Size vidSize = _controller!.value.size;
    final double vw = vidSize.width > 0 ? vidSize.width : boxWidth;
    final double vh = vidSize.height > 0 ? vidSize.height : boxHeight;
    final crop = widget.crop;

    final Widget playerWidget = FittedBox(
      fit: widget.photoSizeMode == PhotoSizeMode.square ? BoxFit.cover : BoxFit.contain,
      clipBehavior: Clip.hardEdge,
      child: SizedBox(
        width: vw,
        height: vh,
        child: VideoPlayer(_controller!),
      ),
    );

    if (crop.isDefault) {
      return playerWidget;
    }

    final double cropW = (crop.right - crop.left).clamp(0.05, 1.0);
    final double scale = 1.0 / cropW;

    final double cx = (crop.left + crop.right) / 2.0;
    final double cy = (crop.top + crop.bottom) / 2.0;

    final double dx = (0.5 - cx) * boxWidth * scale;
    final double dy = (0.5 - cy) * boxHeight * scale;

    return ClipRect(
      child: Transform.translate(
        offset: Offset(dx, dy),
        child: Transform.scale(
          scale: scale,
          child: playerWidget,
        ),
      ),
    );
  }

  Widget _buildCroppedThumbnail(double boxWidth, double boxHeight) {
    final crop = widget.crop;
    final Widget imageWidget = Image.file(
      File(widget.thumbnailPath!),
      fit: widget.photoSizeMode == PhotoSizeMode.square ? BoxFit.cover : BoxFit.fitWidth,
    );

    if (crop.isDefault) {
      return imageWidget;
    }

    final double cropW = (crop.right - crop.left).clamp(0.05, 1.0);
    final double scale = 1.0 / cropW;
    final double cx = (crop.left + crop.right) / 2.0;
    final double cy = (crop.top + crop.bottom) / 2.0;

    final double dx = (0.5 - cx) * boxWidth * scale;
    final double dy = (0.5 - cy) * boxHeight * scale;

    return ClipRect(
      child: Transform.translate(
        offset: Offset(dx, dy),
        child: Transform.scale(
          scale: scale,
          child: imageWidget,
        ),
      ),
    );
  }
}
