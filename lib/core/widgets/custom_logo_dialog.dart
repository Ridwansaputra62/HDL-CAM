import 'dart:io';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:image_picker/image_picker.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';

class CustomLogoDialog extends StatefulWidget {
  final VoidCallback onLogoUpdated;

  const CustomLogoDialog({
    super.key,
    required this.onLogoUpdated,
  });

  static Future<bool?> show(BuildContext context, {required VoidCallback onLogoUpdated}) {
    return showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => CustomLogoDialog(onLogoUpdated: onLogoUpdated),
    );
  }

  @override
  State<CustomLogoDialog> createState() => _CustomLogoDialogState();
}

class _CustomLogoDialogState extends State<CustomLogoDialog> {
  String _currentPath = AppSettingsService.customLogoPath;
  double _scale = AppSettingsService.customLogoScale;
  double _offsetX = AppSettingsService.customLogoOffsetX;
  double _offsetY = AppSettingsService.customLogoOffsetY;

  final ImagePicker _picker = ImagePicker();

  Future<void> _pickImage() async {
    try {
      final XFile? image = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1200,
        maxHeight: 1200,
      );
      if (image != null) {
        setState(() {
          _currentPath = image.path;
        });
      }
    } catch (e) {
      debugPrint('Error picking custom logo: $e');
      if (mounted) {
        AppTheme.showCustomAlert(
          context,
          message: 'custom_logo.pick_failed'.tr(),
          icon: Icons.error_outline_rounded,
        );
      }
    }
  }

  void _resetPosition() {
    setState(() {
      _scale = 1.0;
      _offsetX = 0.0;
      _offsetY = 0.0;
    });
  }

  Future<void> _applyAndClose() async {
    if (_currentPath.isEmpty) {
      AppTheme.showCustomAlert(
        context,
        message: 'custom_logo.empty_warning'.tr(),
        icon: Icons.info_outline_rounded,
      );
      return;
    }

    await AppSettingsService.setCustomLogoSettings(
      path: _currentPath,
      scale: _scale,
      offsetX: _offsetX,
      offsetY: _offsetY,
    );

    widget.onLogoUpdated();
    if (mounted) {
      Navigator.pop(context, true);
    }
  }

  @override
  Widget build(BuildContext context) {
    final bool isDark = Theme.of(context).brightness == Brightness.dark;
    final Color surfaceColor = isDark ? const Color(0xFF1E1E24) : Colors.white;
    final Color cardColor = isDark ? const Color(0xFF282832) : const Color(0xFFF4F6F9);
    final Color borderColor = isDark ? const Color(0xFF383844) : const Color(0xFFE2E5EA);
    final Color textPrimary = isDark ? Colors.white : const Color(0xFF1E2022);
    final Color textSecondary = isDark ? Colors.white70 : const Color(0xFF6C727A);
    final Color goldColor = isDark ? AppTheme.hdlGold : AppTheme.hdlGoldDark;

    final bool hasLogo = _currentPath.isNotEmpty && File(_currentPath).existsSync();

    return Container(
      decoration: BoxDecoration(
        color: surfaceColor,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(28)),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withOpacity(0.3),
            blurRadius: 20,
            offset: const Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.only(
            left: 20,
            right: 20,
            top: 16,
            bottom: MediaQuery.of(context).viewInsets.bottom + 18,
          ),
          child: SingleChildScrollView(
            physics: const BouncingScrollPhysics(),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Drag handle bar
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
                const SizedBox(height: 14),

                // Dialog Header
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryRed.withOpacity(0.12),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: const Icon(Icons.tune_rounded, color: AppTheme.primaryRed, size: 20),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'custom_logo.title'.tr(),
                            style: GoogleFonts.outfit(
                              color: textPrimary,
                              fontSize: 18,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                          Text(
                            'custom_logo.subtitle'.tr(),
                            style: GoogleFonts.inter(
                              color: textSecondary,
                              fontSize: 12,
                            ),
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      icon: Icon(Icons.close_rounded, color: textSecondary),
                      onPressed: () => Navigator.pop(context),
                    ),
                  ],
                ),
                Divider(color: borderColor, height: 24),

                // 1. Upload / Preview Card
                InkWell(
                  onTap: _pickImage,
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    width: double.infinity,
                    padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                    decoration: BoxDecoration(
                      color: cardColor,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: hasLogo ? AppTheme.primaryRed : borderColor,
                        width: hasLogo ? 1.5 : 1,
                      ),
                    ),
                    child: hasLogo
                        ? Row(
                            children: [
                              Container(
                                width: 56,
                                height: 56,
                                padding: const EdgeInsets.all(4),
                                decoration: BoxDecoration(
                                  color: isDark ? Colors.black45 : Colors.white,
                                  borderRadius: BorderRadius.circular(12),
                                  border: Border.all(color: borderColor),
                                ),
                                child: Image.file(
                                  File(_currentPath),
                                  fit: BoxFit.contain,
                                ),
                              ),
                              const SizedBox(width: 14),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      'custom_logo.selected_logo'.tr(),
                                      style: GoogleFonts.outfit(
                                        color: textPrimary,
                                        fontSize: 14,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      _currentPath.split(Platform.pathSeparator).last,
                                      style: GoogleFonts.inter(
                                        color: textSecondary,
                                        fontSize: 11,
                                      ),
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                    ),
                                  ],
                                ),
                              ),
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                                decoration: BoxDecoration(
                                  color: AppTheme.primaryRed.withOpacity(0.1),
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.refresh_rounded, color: AppTheme.primaryRed, size: 16),
                                    const SizedBox(width: 4),
                                    Text(
                                      'custom_logo.change_btn'.tr(),
                                      style: GoogleFonts.outfit(
                                        color: AppTheme.primaryRed,
                                        fontSize: 12,
                                        fontWeight: FontWeight.bold,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          )
                        : Center(
                            child: Column(
                              children: [
                                Icon(Icons.cloud_upload_rounded, color: goldColor, size: 36),
                                const SizedBox(height: 8),
                                Text(
                                  'custom_logo.pick_from_gallery'.tr(),
                                  style: GoogleFonts.outfit(
                                    color: textPrimary,
                                    fontSize: 14,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  'custom_logo.transparent_hint'.tr(),
                                  style: GoogleFonts.inter(
                                    color: textSecondary,
                                    fontSize: 11,
                                  ),
                                ),
                              ],
                            ),
                          ),
                  ),
                ),
                const SizedBox(height: 18),

                // 2. Setting Sliders (Hanya aktif jika logo sudah ada)
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      'custom_logo.settings_header'.tr(),
                      style: GoogleFonts.outfit(
                        color: goldColor,
                        fontSize: 12,
                        fontWeight: FontWeight.bold,
                        letterSpacing: 0.5,
                      ),
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.restore_rounded, size: 14),
                      label: Text('custom_logo.reset_btn'.tr(), style: GoogleFonts.inter(fontSize: 12)),
                      style: TextButton.styleFrom(
                        foregroundColor: textSecondary,
                        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                        minimumSize: Size.zero,
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      ),
                      onPressed: _resetPosition,
                    ),
                  ],
                ),
                const SizedBox(height: 8),

                // Slider A: Ukuran Logo (Scale: 0.6x s/d 1.6x)
                _buildSliderTile(
                  label: 'custom_logo.scale_label'.tr(),
                  valueLabel: '${(_scale * 100).toInt()}%',
                  value: _scale,
                  min: 0.6,
                  max: 1.6,
                  icon: Icons.photo_size_select_small_rounded,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  onChanged: (val) => setState(() => _scale = val),
                ),
                const SizedBox(height: 10),

                // Slider B: Jarak Horizontal (Kiri / Kanan: -35px s/d +35px)
                _buildSliderTile(
                  label: 'custom_logo.horizontal_label'.tr(),
                  valueLabel: '${_offsetX >= 0 ? '+' : ''}${_offsetX.toInt()} px',
                  value: _offsetX,
                  min: -35.0,
                  max: 35.0,
                  icon: Icons.swap_horiz_rounded,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  onChanged: (val) => setState(() => _offsetX = val),
                ),
                const SizedBox(height: 10),

                // Slider C: Jarak Vertikal (Atas / Bawah: -25px s/d +25px)
                _buildSliderTile(
                  label: 'custom_logo.vertical_label'.tr(),
                  valueLabel: '${_offsetY >= 0 ? '+' : ''}${_offsetY.toInt()} px',
                  value: _offsetY,
                  min: -25.0,
                  max: 25.0,
                  icon: Icons.swap_vert_rounded,
                  textPrimary: textPrimary,
                  textSecondary: textSecondary,
                  cardColor: cardColor,
                  borderColor: borderColor,
                  onChanged: (val) => setState(() => _offsetY = val),
                ),
                const SizedBox(height: 22),

                // 3. Tombol Terapkan
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primaryRed,
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      elevation: 2,
                    ),
                    onPressed: _applyAndClose,
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        const Icon(Icons.check_circle_rounded, color: Colors.white, size: 20),
                        const SizedBox(width: 8),
                        Text(
                          'custom_logo.apply_btn'.tr(),
                          style: GoogleFonts.outfit(
                            color: Colors.white,
                            fontSize: 15,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildSliderTile({
    required String label,
    required String valueLabel,
    required double value,
    required double min,
    required double max,
    required IconData icon,
    required Color textPrimary,
    required Color textSecondary,
    required Color cardColor,
    required Color borderColor,
    required ValueChanged<double> onChanged,
  }) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
      decoration: BoxDecoration(
        color: cardColor,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: borderColor),
      ),
      child: Column(
        children: [
          Row(
            children: [
              Icon(icon, size: 16, color: AppTheme.primaryRed),
              const SizedBox(width: 8),
              Text(
                label,
                style: GoogleFonts.inter(
                  color: textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                decoration: BoxDecoration(
                  color: AppTheme.primaryRed.withOpacity(0.1),
                  borderRadius: BorderRadius.circular(8),
                ),
                child: Text(
                  valueLabel,
                  style: GoogleFonts.outfit(
                    color: AppTheme.primaryRed,
                    fontSize: 12,
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          SliderTheme(
            data: SliderTheme.of(context).copyWith(
              activeTrackColor: AppTheme.primaryRed,
              inactiveTrackColor: textSecondary.withOpacity(0.2),
              thumbColor: AppTheme.primaryRed,
              overlayColor: AppTheme.primaryRed.withOpacity(0.15),
              trackHeight: 3,
              thumbShape: const RoundSliderThumbShape(enabledThumbRadius: 7),
            ),
            child: Slider(
              value: value.clamp(min, max),
              min: min,
              max: max,
              onChanged: onChanged,
            ),
          ),
        ],
      ),
    );
  }
}
