import 'dart:async';
import 'dart:io';
import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';
import 'package:image_picker/image_picker.dart';
import 'package:path/path.dart' as p;
import 'package:google_fonts/google_fonts.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:hdl_cam/core/utils/share_origin.dart';
import 'package:hdl_cam/core/models/watermarked_photo.dart';
import 'package:hdl_cam/core/services/locale_service.dart';
import 'package:hdl_cam/core/services/photo_storage_service.dart';
import 'package:hdl_cam/core/services/watermark_queue_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';
import 'package:hdl_cam/screens/collage_screen.dart';
import 'package:hdl_cam/screens/photo_view_screen.dart';
import 'package:hdl_cam/screens/photo_edit_screen.dart';
import 'package:hdl_cam/screens/video_edit_screen.dart';
import 'package:hdl_cam/core/services/video_watermark_service.dart';

enum ImportMediaType { all, photos, videos }

class GalleryScreen extends StatefulWidget {
  final List<WatermarkedPhoto>? initialSelectedPhotos;
  final bool isPickerMode;

  const GalleryScreen({
    super.key,
    this.initialSelectedPhotos,
    this.isPickerMode = false,
  });

  @override
  State<GalleryScreen> createState() => _GalleryScreenState();
}

class _GalleryScreenState extends State<GalleryScreen> {
  List<WatermarkedPhoto> _allPhotos = [];
  List<WatermarkedPhoto> _filteredPhotos = [];
  PhotoFilter _selectedFilter = PhotoFilter.all;

  // Selection mode & checkmark set
  bool _isSelectionMode = false;
  final Set<String> _selectedPhotoIds = {};

  bool _isLoading = true;
  StreamSubscription? _taskCompletedSubscription;

  @override
  void initState() {
    super.initState();
    if (widget.isPickerMode) {
      _isSelectionMode = true;
    }
    if (widget.initialSelectedPhotos != null && widget.initialSelectedPhotos!.isNotEmpty) {
      _selectedPhotoIds.addAll(widget.initialSelectedPhotos!.map((p) => p.id));
      _isSelectionMode = true;
    }
    _loadGallery();

    // Auto-update gallery seamlessly when background watermarks finish processing
    _taskCompletedSubscription = WatermarkQueueService.onTaskCompleted.stream.listen((_) {
      if (mounted) {
        _loadGallery(silent: true);
      }
    });
  }

  @override
  void dispose() {
    _taskCompletedSubscription?.cancel();
    super.dispose();
  }

  static final Set<String> _checkedThumbnails = {};
  static final Map<String, String> _videoDurationsCache = {};

  Future<void> _loadGallery({bool silent = false}) async {
    if (!silent) setState(() => _isLoading = true);
    final photos = await PhotoStorageService.loadPhotos();
    if (mounted) {
      setState(() {
        _allPhotos = photos;
        _applyFilter(_selectedFilter);
        _isLoading = false;
      });
      _refreshCollageVideoThumbnails();
      _loadVideoDurations();
    }
  }

  /// Automatically fetches and caches durations for all video items in the gallery
  Future<void> _loadVideoDurations() async {
    bool hasUpdates = false;
    for (final photo in _allPhotos) {
      if (photo.isVideo && !_videoDurationsCache.containsKey(photo.path)) {
        final durationMs = await VideoWatermarkService.getVideoDurationMs(photo.path);
        if (durationMs != null && durationMs > 0) {
          _videoDurationsCache[photo.path] = VideoWatermarkService.formatDurationMs(durationMs);
          hasUpdates = true;
        }
      }
    }
    if (hasUpdates && mounted) {
      setState(() {});
    }
  }

  /// Automatically ensures all collage videos have real, vivid thumbnails extracted at 0.5s instead of white frames
  Future<void> _refreshCollageVideoThumbnails() async {
    bool needRebuild = false;
    for (final photo in _allPhotos) {
      if (photo.isVideo) {
        final String lower = photo.path.toLowerCase();
        final bool isCollage = lower.contains('kolase') || lower.contains('collage');
        if (isCollage && !_checkedThumbnails.contains(photo.path)) {
          _checkedThumbnails.add(photo.path);
          final dotIndex = photo.path.lastIndexOf('.');
          if (dotIndex != -1) {
            final thumbCandidate = '${photo.path.substring(0, dotIndex)}_thumb.jpg';
            final thumbFile = File(thumbCandidate);

            // If thumbnail does not exist or was small/old white frame (< 30KB)
            final bool shouldRegenerate = !thumbFile.existsSync() || thumbFile.lengthSync() < 30000;
            if (shouldRegenerate) {
              final newThumb = await VideoWatermarkService.getVideoThumbnail(
                photo.path,
                forceRegenerate: true,
              );
              if (newThumb != null && File(newThumb).existsSync()) {
                imageCache.evict(FileImage(File(newThumb)));
                needRebuild = true;
              }
            }
          }
        }
      }
    }
    if (needRebuild && mounted) {
      setState(() {});
    }
  }

  void _applyFilter(PhotoFilter filter) {
    setState(() {
      _selectedFilter = filter;
      _filteredPhotos = PhotoStorageService.filterPhotos(_allPhotos, filter);
      // Clean up selection when changing filter tab
      _selectedPhotoIds.removeWhere((id) => !_filteredPhotos.any((p) => p.id == id));
    });
  }

  void _toggleSelectPhoto(String id) {
    setState(() {
      if (_selectedPhotoIds.contains(id)) {
        _selectedPhotoIds.remove(id);
      } else {
        _selectedPhotoIds.add(id);
      }
      if (_selectedPhotoIds.isNotEmpty) {
        _isSelectionMode = true;
      }
    });
  }

  void _selectAllInFilter() {
    setState(() {
      _selectedPhotoIds.addAll(_filteredPhotos.map((p) => p.id));
      _isSelectionMode = true;
    });
  }

  void _deselectAll() {
    setState(() {
      _selectedPhotoIds.clear();
      _isSelectionMode = widget.isPickerMode;
    });
  }

  /// Displays the deletion preview modal with checklist so user can review and uncheck items before deleting.
    void _shareSelectedPhotos() async {
    final selectedPhotos = _filteredPhotos
        .where((p) => _selectedPhotoIds.contains(p.id))
        .toList();
    if (selectedPhotos.isEmpty) return;

    final List<XFile> xFiles = selectedPhotos.map((p) => XFile(p.path)).toList();
    try {
      await Share.shareXFiles(
        xFiles,
        sharePositionOrigin: shareOriginOf(context),
        text: 'Foto dari HDL-CAM 📸',
      );
    } catch (e) {
      debugPrint('Error sharing photos: $e');
    }
  }

  ButtonStyle _build3DRedButtonStyle() {
    return ElevatedButton.styleFrom(
      backgroundColor: const Color(0xFFC62828),
      foregroundColor: Colors.white,
      elevation: 5,
      shadowColor: const Color(0xFF5D0000),
      padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 4),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: Colors.white.withOpacity(0.35), width: 1.2),
      ),
    );
  }

  void _showDeletePreviewDialog() {
    final List<WatermarkedPhoto> targetPhotos =
        _filteredPhotos.where((p) => _selectedPhotoIds.contains(p.id)).toList();

    if (targetPhotos.isEmpty) return;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppTheme.getSurfaceColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return StatefulBuilder(
          builder: (BuildContext context, StateSetter setModalState) {
            final List<WatermarkedPhoto> activeSelected =
                targetPhotos.where((p) => _selectedPhotoIds.contains(p.id)).toList();
            final Color textPrim = AppTheme.getTextPrimary(context);
            final Color textSec = AppTheme.getTextSecondary(context);

            return Container(
              padding: EdgeInsets.only(
                top: 20,
                left: 20,
                right: 20,
                bottom: MediaQuery.of(context).viewInsets.bottom + 20,
              ),
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(context).size.height * 0.75,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Header
                  Row(
                    children: [
                      const Icon(Icons.delete_sweep, color: AppTheme.primaryRed, size: 28),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Text(
                          'gallery.delete_preview_title'.tr(),
                          style: GoogleFonts.outfit(
                            fontSize: 20,
                            fontWeight: FontWeight.bold,
                            color: textPrim,
                          ),
                        ),
                      ),
                      IconButton(
                        icon: Icon(Icons.close, color: textSec),
                        onPressed: () => Navigator.pop(context),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    'gallery.delete_preview_desc'.tr(),
                    style: GoogleFonts.inter(color: textSec, fontSize: 13),
                  ),
                  const SizedBox(height: 16),

                  // Horizontal / Grid Checklist Preview
                  Expanded(
                    child: activeSelected.isEmpty
                        ? Center(
                            child: Text(
                              'gallery.all_deselected'.tr(),
                              style: GoogleFonts.inter(color: Colors.white54),
                            ),
                          )
                        : GridView.builder(
                            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 3,
                              crossAxisSpacing: 10,
                              mainAxisSpacing: 10,
                              childAspectRatio: 1,
                            ),
                            itemCount: targetPhotos.length,
                            itemBuilder: (context, index) {
                              final photo = targetPhotos[index];
                              final isChecked = _selectedPhotoIds.contains(photo.id);

                              return GestureDetector(
                                onTap: () {
                                  _toggleSelectPhoto(photo.id);
                                  setModalState(() {});
                                },
                                child: Stack(
                                  children: [
                                    Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        border: Border.all(
                                          color: isChecked ? AppTheme.primaryRed : Colors.grey.shade800,
                                          width: 2,
                                        ),
                                        image: DecorationImage(
                                          image: FileImage(photo.thumbnailFile),
                                          fit: BoxFit.cover,
                                          colorFilter: isChecked
                                              ? null
                                              : ColorFilter.mode(
                                                  Colors.black.withOpacity(0.6),
                                                  BlendMode.darken,
                                                ),
                                        ),
                                      ),
                                    ),

                                    // Checkbox Overlay Badge
                                    Positioned(
                                      top: 6,
                                      right: 6,
                                      child: Container(
                                        padding: const EdgeInsets.all(2),
                                        decoration: BoxDecoration(
                                          color: isChecked ? AppTheme.primaryRed : Colors.black54,
                                          shape: BoxShape.circle,
                                        ),
                                        child: Icon(
                                          isChecked ? Icons.check : Icons.close,
                                          color: Colors.white,
                                          size: 16,
                                        ),
                                      ),
                                    ),

                                    // Date Stamp & Duration Label
                                    Positioned(
                                      bottom: 4,
                                      left: 4,
                                      right: 4,
                                      child: Container(
                                        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
                                        decoration: BoxDecoration(
                                          color: Colors.black.withOpacity(0.85),
                                          borderRadius: BorderRadius.circular(4),
                                        ),
                                        child: Text(
                                          (photo.isVideo && _videoDurationsCache[photo.path] != null)
                                              ? '${LocaleService.time(photo.dateTaken)} • ${_videoDurationsCache[photo.path]}'
                                              : LocaleService.time(photo.dateTaken),
                                          style: GoogleFonts.inter(
                                            color: Colors.white,
                                            fontSize: 10,
                                          ),
                                          textAlign: TextAlign.center,
                                        ),
                                      ),
                                    ),
                                  ],
                                ),
                              );
                            },
                          ),
                  ),

                  const SizedBox(height: 16),

                  // Bottom Action Buttons (Cancel / Confirm Delete)
                  Row(
                    children: [
                      Expanded(
                        child: OutlinedButton(
                          style: OutlinedButton.styleFrom(
                            foregroundColor: Colors.white,
                            side: const BorderSide(color: Colors.white30),
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: () => Navigator.pop(context),
                          child: Text('common.cancel'.tr()),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: ElevatedButton(
                          style: ElevatedButton.styleFrom(
                            backgroundColor: AppTheme.primaryRed,
                            padding: const EdgeInsets.symmetric(vertical: 14),
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          ),
                          onPressed: activeSelected.isEmpty
                              ? null
                              : () async {
                                  Navigator.pop(context);
                                  await _confirmDeletePhotos(activeSelected);
                                },
                          child: Text('gallery.delete_btn'.tr(namedArgs: {'count': '${activeSelected.length}'})),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
          },
        );
      },
    );
  }

  Future<void> _confirmDeletePhotos(List<WatermarkedPhoto> photosToDelete) async {
    final count = await PhotoStorageService.deletePhotos(photosToDelete);
    if (mounted) {
      _selectedPhotoIds.clear();
      _isSelectionMode = false;
      await _loadGallery();

      if (!mounted) return;
      AppTheme.showCustomAlert(
        context,
        message: 'gallery.delete_success'.tr(namedArgs: {'count': '$count'}),
        icon: Icons.delete_outline_rounded,
      );
    }
  }

  void _showImportMediaDialog() {
    final Color surfaceColor = AppTheme.getSurfaceColor(context);
    final Color cardColor = AppTheme.getCardColor(context);
    final Color textPrimary = AppTheme.getTextPrimary(context);
    final Color textSecondary = AppTheme.getTextSecondary(context);
    final Color goldColor = AppTheme.getGoldColor(context);

    showModalBottomSheet(
      context: context,
      backgroundColor: surfaceColor,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (ctx) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Drag handle
                Center(
                  child: Container(
                    width: 40,
                    height: 4,
                    margin: const EdgeInsets.only(bottom: 16),
                    decoration: BoxDecoration(
                      color: Colors.white24,
                      borderRadius: BorderRadius.circular(2),
                    ),
                  ),
                ),
                // Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: goldColor.withOpacity(0.18),
                        shape: BoxShape.circle,
                      ),
                      child: Icon(Icons.add_photo_alternate_rounded, color: goldColor, size: 24),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'gallery.import_dialog_title'.trSafe(),
                            style: GoogleFonts.outfit(
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                              color: textPrimary,
                            ),
                          ),
                          Text(
                            'gallery.import_dialog_desc'.trSafe(),
                            style: GoogleFonts.inter(
                              fontSize: 12,
                              color: textSecondary,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close, color: textSecondary),
                      onPressed: () => Navigator.pop(ctx),
                    ),
                  ],
                ),
                const SizedBox(height: 18),

                // Option 1: Foto & Video Sekaligus
                _buildImportOptionTile(
                  icon: Icons.perm_media_rounded,
                  iconColor: goldColor,
                  title: 'gallery.import_media_all'.trSafe(),
                  subtitle: 'gallery.import_media_all_desc'.trSafe(),
                  cardColor: cardColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  onTap: () => _importMedia(ImportMediaType.all),
                ),
                const SizedBox(height: 10),

                // Option 2: Foto Saja
                _buildImportOptionTile(
                  icon: Icons.photo_library_rounded,
                  iconColor: Colors.lightBlueAccent,
                  title: 'gallery.import_photos_only'.trSafe(),
                  subtitle: 'gallery.import_photos_only_desc'.trSafe(),
                  cardColor: cardColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  onTap: () => _importMedia(ImportMediaType.photos),
                ),
                const SizedBox(height: 10),

                // Option 3: Video Saja
                _buildImportOptionTile(
                  icon: Icons.video_library_rounded,
                  iconColor: Colors.redAccent,
                  title: 'gallery.import_videos_only'.trSafe(),
                  subtitle: 'gallery.import_videos_only_desc'.trSafe(),
                  cardColor: cardColor,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  onTap: () => _importMedia(ImportMediaType.videos),
                ),
                const SizedBox(height: 14),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _buildImportOptionTile({
    required IconData icon,
    required Color iconColor,
    required String title,
    required String subtitle,
    required Color cardColor,
    required Color textPrimary,
    required Color textSecondary,
    required VoidCallback onTap,
  }) {
    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(14),
        child: Container(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          decoration: BoxDecoration(
            color: cardColor,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white.withOpacity(0.08)),
          ),
          child: Row(
            children: [
              Container(
                padding: const EdgeInsets.all(10),
                decoration: BoxDecoration(
                  color: iconColor.withOpacity(0.16),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: iconColor, size: 22),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: GoogleFonts.outfit(
                        fontSize: 15,
                        fontWeight: FontWeight.bold,
                        color: textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      subtitle,
                      style: GoogleFonts.inter(
                        fontSize: 11,
                        color: textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(Icons.chevron_right_rounded, color: textSecondary, size: 20),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _importMedia(ImportMediaType type) async {
    Navigator.pop(context); // close modal sheet
    try {
      final ImagePicker picker = ImagePicker();
      List<XFile> picked = [];

      if (type == ImportMediaType.all) {
        picked = await picker.pickMultipleMedia();
      } else if (type == ImportMediaType.photos) {
        picked = await picker.pickMultiImage();
      } else if (type == ImportMediaType.videos) {
        try {
          final all = await picker.pickMultipleMedia();
          picked = all.where((f) {
            final ext = p.extension(f.path).toLowerCase();
            return ext == '.mp4' || ext == '.mov' || ext == '.m4v' || ext == '.mkv';
          }).toList();
          if (picked.isEmpty && all.isEmpty) {
            final single = await picker.pickVideo(source: ImageSource.gallery);
            if (single != null) picked = [single];
          }
        } catch (_) {
          final single = await picker.pickVideo(source: ImageSource.gallery);
          if (single != null) picked = [single];
        }
      }

      if (picked.isEmpty) return;

      if (!mounted) return;
      _showImportLoadingDialog();

      final List<WatermarkedPhoto> imported = await PhotoStorageService.importMediaFiles(picked);

      if (mounted) {
        // Dismiss loading dialog safely
        Navigator.of(context, rootNavigator: true).pop();

        if (imported.isNotEmpty) {
          await _loadGallery();
          if (!mounted) return;

          setState(() {
            _isSelectionMode = true;
            for (final p in imported) {
              _selectedPhotoIds.add(p.id);
            }
          });

          AppTheme.showCustomAlert(
            context,
            message: 'gallery.import_success'.trSafe(namedArgs: {'count': '${imported.length}'}),
            icon: Icons.check_circle_rounded,
          );
        }
      }
    } catch (e) {
      debugPrint('Error importing media: $e');
      if (mounted) {
        try {
          Navigator.of(context, rootNavigator: true).pop();
        } catch (_) {}
        AppTheme.showCustomAlert(
          context,
          message: 'gallery.import_failed'.trSafe(namedArgs: {'error': e.toString()}),
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  void _showImportLoadingDialog() {
    showDialog(
      context: context,
      barrierDismissible: false,
      builder: (ctx) {
        return PopScope(
          canPop: false,
          child: Dialog(
            backgroundColor: AppTheme.getSurfaceColor(context),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Row(
                children: [
                  const SizedBox(
                    width: 28,
                    height: 28,
                    child: CircularProgressIndicator(color: AppTheme.primaryRed, strokeWidth: 2.6),
                  ),
                  const SizedBox(width: 18),
                  Expanded(
                    child: Text(
                      'gallery.importing_media'.trSafe(),
                      style: GoogleFonts.inter(
                        color: AppTheme.getTextPrimary(context),
                        fontSize: 13,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final int selectedCount = _selectedPhotoIds.length;
    final Color bgColor = AppTheme.getBackgroundColor(context);
    final Color surfaceColor = AppTheme.getSurfaceColor(context);
    final Color cardColor = AppTheme.getCardColor(context);
    final Color textSecondary = AppTheme.getTextSecondary(context);
    final Color goldColor = AppTheme.getGoldColor(context);

    LocaleService.update(context.locale);

    return Scaffold(
      backgroundColor: bgColor,
      appBar: AppBar(
        title: Text(_isSelectionMode
            ? 'gallery.n_selected'.tr(namedArgs: {'count': '$selectedCount'})
            : 'gallery.title'.tr()),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => Navigator.pop(context),
        ),
        actions: [
          // Button to import photo/video from device gallery
          IconButton(
            tooltip: 'gallery.import_dialog_title'.trSafe(),
            icon: Container(
              padding: const EdgeInsets.all(5),
              decoration: BoxDecoration(
                color: goldColor.withOpacity(0.18),
                borderRadius: BorderRadius.circular(8),
                border: Border.all(color: goldColor.withOpacity(0.6), width: 1.2),
              ),
              child: Icon(Icons.add_photo_alternate_rounded, color: goldColor, size: 20),
            ),
            onPressed: _showImportMediaDialog,
          ),
          if (_filteredPhotos.isNotEmpty) ...[
            TextButton(
              onPressed: () {
                setState(() {
                  _isSelectionMode = !_isSelectionMode;
                  if (!_isSelectionMode) {
                    _selectedPhotoIds.clear();
                  }
                });
              },
              child: Text(
                _isSelectionMode ? 'common.done'.tr() : 'common.select'.tr(),
                style: TextStyle(color: goldColor, fontWeight: FontWeight.bold),
              ),
            ),
          ],
        ],
      ),
      body: Column(
        children: [
          // 1. Filter Chips Header (Hari Ini, Minggu Ini, Bulan Ini, Semua Foto)
          Container(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 12),
            color: surfaceColor,
            child: SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(
                children: PhotoFilter.values.map((filter) {
                  final bool isSelected = _selectedFilter == filter;
                  final List<WatermarkedPhoto> countInFilter =
                      PhotoStorageService.filterPhotos(_allPhotos, filter);

                  return Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: FilterChip(
                      selected: isSelected,
                      label: Text('${filter.label} (${countInFilter.length})'),
                      selectedColor: AppTheme.primaryRed,
                      checkmarkColor: Colors.white,
                      backgroundColor: cardColor,
                      labelStyle: GoogleFonts.outfit(
                        color: isSelected ? Colors.white : textSecondary,
                        fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                      ),
                      onSelected: (bool selected) {
                        if (selected) {
                          _applyFilter(filter);
                        }
                      },
                    ),
                  );
                }).toList(),
              ),
            ),
          ),

          // 2. Selection Mode Controls Bar (Select All / Deselect All)
          if (_isSelectionMode && _filteredPhotos.isNotEmpty)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              color: cardColor,
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'gallery.n_marked'.tr(namedArgs: {
                        'count': '$selectedCount',
                        'filter': _selectedFilter.label,
                      }),
                      style: GoogleFonts.inter(color: textSecondary, fontSize: 12),
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  const SizedBox(width: 8),
                  TextButton.icon(
                    icon: Icon(
                      selectedCount == _filteredPhotos.length ? Icons.deselect : Icons.select_all,
                      size: 16,
                      color: goldColor,
                    ),
                    label: Text(
                      selectedCount == _filteredPhotos.length ? 'common.deselect_all'.tr() : 'common.select_all'.tr(),
                      style: GoogleFonts.outfit(color: goldColor, fontSize: 13),
                    ),
                    onPressed: () {
                      if (selectedCount == _filteredPhotos.length) {
                        _deselectAll();
                      } else {
                        _selectAllInFilter();
                      }
                    },
                  ),
                ],
              ),
            ),

          // 3. Photos Grid View
          Expanded(
            child: _isLoading
                ? const Center(child: CircularProgressIndicator(color: AppTheme.primaryRed))
                : _filteredPhotos.isEmpty
                    ? _buildEmptyState()
                    : GridView.builder(
                        padding: const EdgeInsets.all(12),
                        gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                          crossAxisCount: 3,
                          crossAxisSpacing: 8,
                          mainAxisSpacing: 8,
                          childAspectRatio: 1,
                        ),
                        itemCount: _filteredPhotos.length,
                        itemBuilder: (context, index) {
                          final photo = _filteredPhotos[index];
                          final isSelected = _selectedPhotoIds.contains(photo.id);
                          final String? durationStr = photo.isVideo ? _videoDurationsCache[photo.path] : null;
                          final bool isLongImage = photo.path.toLowerCase().contains('kolase') ||
                              photo.path.toLowerCase().contains('collage') ||
                              photo.path.toLowerCase().contains('long');

                          return GestureDetector(
                            onTap: () {
                              if (_isSelectionMode) {
                                if (!photo.isProcessing) {
                                  _toggleSelectPhoto(photo.id);
                                }
                              } else {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => PhotoViewScreen(
                                      photos: _filteredPhotos,
                                      initialIndex: index,
                                      onDelete: () {
                                        _loadGallery();
                                      },
                                    ),
                                  ),
                                );
                              }
                            },
                            onLongPress: () {
                              if (!photo.isProcessing) {
                                _toggleSelectPhoto(photo.id);
                              }
                            },
                            child: Stack(
                              children: [
                                // Photo Thumbnail
                                Container(
                                  decoration: BoxDecoration(
                                    borderRadius: BorderRadius.circular(10),
                                    color: Colors.black26,
                                    border: isSelected
                                        ? Border.all(color: AppTheme.hdlGold, width: 3)
                                        : null,
                                    image: (photo.hasThumbnail || !photo.isVideo)
                                        ? DecorationImage(
                                            image: ResizeImage(FileImage(photo.thumbnailFile), width: 300),
                                            fit: BoxFit.cover,
                                          )
                                        : null,
                                  ),
                                  child: (photo.isVideo && !photo.hasThumbnail)
                                      ? const Center(
                                          child: Icon(Icons.videocam_rounded, color: Colors.white54, size: 36),
                                        )
                                      : null,
                                ),

                                // Video Play Icon Overlay in center
                                if (photo.isVideo)
                                  const Center(
                                    child: Icon(
                                      Icons.play_circle_fill_rounded,
                                      color: Colors.white70,
                                      size: 34,
                                    ),
                                  ),

                                // Gradient Overlay for timestamp & video duration
                                Positioned(
                                  bottom: 0,
                                  left: 0,
                                  right: 0,
                                  child: Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 4),
                                    decoration: BoxDecoration(
                                      borderRadius: const BorderRadius.vertical(bottom: Radius.circular(10)),
                                      gradient: LinearGradient(
                                        begin: Alignment.bottomCenter,
                                        end: Alignment.topCenter,
                                        colors: [
                                          Colors.black.withOpacity(0.85),
                                          Colors.transparent,
                                        ],
                                      ),
                                    ),
                                    child: Row(
                                      mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                      children: [
                                        Expanded(
                                          child: Text(
                                            LocaleService.galleryDateTime(photo.dateTaken),
                                            style: GoogleFonts.inter(
                                              color: Colors.white,
                                              fontSize: 9.5,
                                              fontWeight: FontWeight.w500,
                                            ),
                                            maxLines: 1,
                                            overflow: TextOverflow.clip,
                                          ),
                                        ),
                                        if (photo.isVideo && durationStr != null) ...[
                                          const SizedBox(width: 4),
                                          Row(
                                            mainAxisSize: MainAxisSize.min,
                                            children: [
                                              const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 12),
                                              Text(
                                                durationStr,
                                                style: GoogleFonts.outfit(
                                                  color: Colors.white,
                                                  fontSize: 9.5,
                                                  fontWeight: FontWeight.bold,
                                                ),
                                              ),
                                            ],
                                          ),
                                        ],
                                      ],
                                    ),
                                  ),
                                ),

                                // Video Badge or Long Image Badge Indicator
                                if (photo.isVideo)
                                  Positioned(
                                    top: 6,
                                    left: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.8),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: Colors.redAccent, width: 1),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.videocam_rounded, color: Colors.redAccent, size: 12),
                                          const SizedBox(width: 3),
                                          Text(
                                            'VIDEO',
                                            style: GoogleFonts.outfit(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  )
                                else if (isLongImage)
                                  Positioned(
                                    top: 6,
                                    left: 6,
                                    child: Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                                      decoration: BoxDecoration(
                                        color: Colors.black.withOpacity(0.8),
                                        borderRadius: BorderRadius.circular(6),
                                        border: Border.all(color: AppTheme.hdlGold, width: 1),
                                      ),
                                      child: Row(
                                        mainAxisSize: MainAxisSize.min,
                                        children: [
                                          const Icon(Icons.swap_vert_rounded, color: AppTheme.hdlGold, size: 12),
                                          const SizedBox(width: 3),
                                          Text(
                                            'common.long_image'.tr(),
                                            style: GoogleFonts.outfit(
                                              color: Colors.white,
                                              fontSize: 9,
                                              fontWeight: FontWeight.bold,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),
                                // Background processing overlay (blocked/loading indicator)
                                if (photo.isProcessing)
                                  Positioned.fill(
                                    child: Container(
                                      decoration: BoxDecoration(
                                        borderRadius: BorderRadius.circular(10),
                                        color: Colors.black.withOpacity(0.60),
                                      ),
                                      child: Column(
                                        mainAxisAlignment: MainAxisAlignment.center,
                                        children: [
                                          const SizedBox(
                                            width: 22,
                                            height: 22,
                                            child: CircularProgressIndicator(
                                              color: AppTheme.hdlGold,
                                              strokeWidth: 2.2,
                                            ),
                                          ),
                                          const SizedBox(height: 6),
                                          Container(
                                            padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                            decoration: BoxDecoration(
                                              color: Colors.black.withOpacity(0.75),
                                              borderRadius: BorderRadius.circular(6),
                                              border: Border.all(color: AppTheme.hdlGold.withOpacity(0.8), width: 0.8),
                                            ),
                                            child: Row(
                                              mainAxisSize: MainAxisSize.min,
                                              children: [
                                                const Icon(Icons.hourglass_top_rounded, color: AppTheme.hdlGold, size: 10),
                                                const SizedBox(width: 3),
                                                Text(
                                                  'gallery.processing'.tr(),
                                                  style: GoogleFonts.outfit(
                                                    color: AppTheme.hdlGold,
                                                    fontSize: 9,
                                                    fontWeight: FontWeight.bold,
                                                  ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ),

                                // Checkbox Indicator
                                if (_isSelectionMode)
                                  Positioned(
                                    top: 0,
                                    right: 0,
                                    child: GestureDetector(
                                      onTap: () => _toggleSelectPhoto(photo.id),
                                      behavior: HitTestBehavior.opaque,
                                      child: Padding(
                                        padding: const EdgeInsets.all(6.0),
                                        child: Container(
                                          decoration: BoxDecoration(
                                            shape: BoxShape.circle,
                                            color: isSelected ? AppTheme.primaryRed : Colors.black45,
                                            border: Border.all(color: Colors.white, width: 1.5),
                                          ),
                                          child: Padding(
                                            padding: const EdgeInsets.all(2),
                                            child: Icon(
                                              isSelected ? Icons.check : null,
                                              size: 16,
                                              color: Colors.white,
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),
                                  ),
                              ],
                            ),
                          );
                        },
                      ),
          ),
        ],
      ),

      // 4. Selection Mode Bottom Action Bar (Buat Kolase & Hapus)
      bottomNavigationBar: _selectedPhotoIds.isNotEmpty
          ? SafeArea(
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                decoration: BoxDecoration(
                  color: AppTheme.getSurfaceColor(context),
                  border: Border(top: BorderSide(color: AppTheme.getBorderColor(context))),
                ),
                child: Row(
                  children: [
                    // Button 1: KOLASE
                    Expanded(
                      child: Container(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(12),
                          boxShadow: [
                            BoxShadow(
                              color: const Color(0xFF5D0000).withOpacity(0.6),
                              offset: const Offset(0, 3),
                              blurRadius: 0,
                            ),
                          ],
                        ),
                        child: ElevatedButton(
                          style: _build3DRedButtonStyle(),
                          onPressed: () {
                            final selectedPhotos = _filteredPhotos
                                .where((p) => _selectedPhotoIds.contains(p.id))
                                .toList();
                            if (selectedPhotos.isNotEmpty) {
                              if (widget.isPickerMode) {
                                Navigator.pop(context, selectedPhotos);
                              } else {
                                Navigator.push(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => CollageScreen(photos: selectedPhotos),
                                  ),
                                ).then((updated) {
                                  if (updated == true) {
                                    _deselectAll();
                                    _loadGallery();
                                  }
                                });
                              }
                            }
                          },
                          child: Column(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              const Icon(Icons.auto_awesome_mosaic_rounded, color: Colors.white, size: 18),
                              const SizedBox(height: 2),
                              FittedBox(
                                child: Text(
                                  widget.isPickerMode
                                      ? 'gallery.save_btn'.tr(namedArgs: {'count': '$selectedCount'})
                                      : 'gallery.collage_btn'.tr(namedArgs: {'count': '$selectedCount'}),
                                  style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 0.3),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),

                    // Button 2: EDIT (When single item selected)
                    if (!widget.isPickerMode && selectedCount == 1) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF5D0000).withOpacity(0.6),
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            style: _build3DRedButtonStyle(),
                            onPressed: () async {
                              final selected = _filteredPhotos
                                  .firstWhere((p) => _selectedPhotoIds.contains(p.id));
                              File? edited;
                              if (selected.isVideo) {
                                edited = await Navigator.push<File>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => VideoEditScreen(photo: selected),
                                  ),
                                );
                              } else {
                                edited = await Navigator.push<File>(
                                  context,
                                  MaterialPageRoute(
                                    builder: (context) => PhotoEditScreen(photo: selected),
                                  ),
                                );
                              }
                              if (edited != null && mounted) {
                                _deselectAll();
                                _loadGallery();
                              }
                            },
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.auto_fix_high_rounded, color: Colors.white, size: 18),
                                const SizedBox(height: 2),
                                FittedBox(
                                  child: Text(
                                    'gallery.edit_btn'.tr(),
                                    style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 0.3),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],

                    // Button 3: BAGIKAN (SHARE)
                    if (!widget.isPickerMode) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF5D0000).withOpacity(0.6),
                                offset: const Offset(0, 3),
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            style: _build3DRedButtonStyle(),
                            onPressed: _shareSelectedPhotos,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.share_rounded, color: Colors.white, size: 18),
                                const SizedBox(height: 2),
                                FittedBox(
                                  child: Text(
                                    'gallery.share_btn'.tr(namedArgs: {'count': '$selectedCount'}),
                                    style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 0.3),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),

                      // Button 3: HAPUS
                      Expanded(
                        child: Container(
                          decoration: BoxDecoration(
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: [
                              BoxShadow(
                                color: const Color(0xFF5D0000).withOpacity(0.6),
                                offset: const Offset(0, 3),
                                blurRadius: 0,
                              ),
                            ],
                          ),
                          child: ElevatedButton(
                            style: _build3DRedButtonStyle(),
                            onPressed: _showDeletePreviewDialog,
                            child: Column(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.delete_outline_rounded, color: Colors.white, size: 18),
                                const SizedBox(height: 2),
                                FittedBox(
                                  child: Text(
                                    'gallery.delete_btn'.tr(namedArgs: {'count': '$selectedCount'}),
                                    style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 11, letterSpacing: 0.3),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            )
          : null,
      floatingActionButton: (!_isSelectionMode && _filteredPhotos.isNotEmpty)
          ? FloatingActionButton.extended(
              backgroundColor: AppTheme.primaryRed,
              foregroundColor: Colors.white,
              elevation: 4,
              icon: const Icon(Icons.add_photo_alternate_rounded, color: Colors.white, size: 20),
              label: Text(
                'gallery.import_media_short'.trSafe(),
                style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 13),
              ),
              onPressed: _showImportMediaDialog,
            )
          : null,
    );
  }

  Widget _buildEmptyState() {
    final Color textPrimary = AppTheme.getTextPrimary(context);
    final Color textSecondary = AppTheme.getTextSecondary(context);

    return Center(
      child: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.all(22),
            decoration: BoxDecoration(
              color: AppTheme.getCardColor(context),
              shape: BoxShape.circle,
            ),
            child: Icon(Icons.photo_library_outlined, size: 54, color: textSecondary.withOpacity(0.5)),
          ),
          const SizedBox(height: 18),
          Text(
            'common.no_data'.tr(),
            style: GoogleFonts.outfit(
              color: textPrimary,
              fontSize: 18,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            'gallery.no_photo_in_filter'.tr(namedArgs: {'filter': _selectedFilter.label}),
            style: GoogleFonts.inter(color: textSecondary, fontSize: 13),
          ),
          const SizedBox(height: 20),
          ElevatedButton.icon(
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primaryRed,
              foregroundColor: Colors.white,
              padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 12),
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
              elevation: 4,
            ),
            icon: const Icon(Icons.add_photo_alternate_rounded, size: 20),
            label: Text(
              'gallery.import_dialog_title'.trSafe(),
              style: GoogleFonts.outfit(fontWeight: FontWeight.bold, fontSize: 14),
            ),
            onPressed: _showImportMediaDialog,
          ),
        ],
      ),
    );
  }
}
