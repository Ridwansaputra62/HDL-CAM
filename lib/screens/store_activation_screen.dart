import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:easy_localization/easy_localization.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';
import 'package:hdl_cam/core/services/app_settings_service.dart';
import 'package:hdl_cam/core/services/locale_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';
import 'package:hdl_cam/screens/camera_screen.dart';

class StoreActivationScreen extends StatefulWidget {
  final bool fromSettings;
  const StoreActivationScreen({super.key, this.fromSettings = false});

  @override
  State<StoreActivationScreen> createState() => _StoreActivationScreenState();
}

class _StoreActivationScreenState extends State<StoreActivationScreen> {
  late String _selectedMode;
  final TextEditingController _passwordController = TextEditingController();
  bool _obscurePassword = true;

  bool _isProcessing = false;
  double _downloadProgress = 0.0;
  String _statusMessage = '';
  bool _isSuccess = false;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    // When opened from settings while already activated, allow switching back to GENERAL easily;
    // otherwise default to HDL-STORE so user can activate store mode right away.
    _selectedMode = (widget.fromSettings && BrandAssetService.isActivated) ? 'GENERAL' : 'HDL-STORE';
  }

  @override
  void dispose() {
    _passwordController.dispose();
    super.dispose();
  }

  void _showLanguageSelector() {
    showDialog(
      context: context,
      builder: (ctx) {
        final Color surfaceColor = AppTheme.getSurfaceColor(context);
        final Color textPrimary = AppTheme.getTextPrimary(context);
        final Color goldColor = AppTheme.getGoldColor(context);
        return AlertDialog(
          backgroundColor: surfaceColor,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          title: Row(
            children: [
              Icon(Icons.language_rounded, color: goldColor, size: 26),
              const SizedBox(width: 10),
              Text(
                'language.title'.trSafe(),
                style: GoogleFonts.outfit(color: textPrimary, fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ],
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                title: Text('Bahasa Indonesia', style: GoogleFonts.outfit(color: textPrimary)),
                trailing: context.locale.languageCode == 'id'
                    ? const Icon(Icons.check_circle_rounded, color: AppTheme.primaryRed)
                    : null,
                onTap: () {
                  context.setLocale(const Locale('id'));
                  LocaleService.update(const Locale('id'));
                  Navigator.pop(ctx);
                  setState(() {});
                },
              ),
              ListTile(
                title: Text('English', style: GoogleFonts.outfit(color: textPrimary)),
                trailing: context.locale.languageCode == 'en'
                    ? const Icon(Icons.check_circle_rounded, color: AppTheme.primaryRed)
                    : null,
                onTap: () {
                  context.setLocale(const Locale('en'));
                  LocaleService.update(const Locale('en'));
                  Navigator.pop(ctx);
                  setState(() {});
                },
              ),
              ListTile(
                title: Text('简体中文', style: GoogleFonts.outfit(color: textPrimary)),
                trailing: context.locale.languageCode == 'zh'
                    ? const Icon(Icons.check_circle_rounded, color: AppTheme.primaryRed)
                    : null,
                onTap: () {
                  context.setLocale(const Locale('zh'));
                  LocaleService.update(const Locale('zh'));
                  Navigator.pop(ctx);
                  setState(() {});
                },
              ),
            ],
          ),
        );
      },
    );
  }

  Future<void> _handleGeneralMode() async {
    setState(() {
      _isProcessing = true;
      _errorMessage = null;
    });

    try {
      await BrandAssetService.selectGeneralMode();
      if (!mounted) return;

      if (widget.fromSettings && Navigator.canPop(context)) {
        Navigator.pop(context, true);
      } else {
        Navigator.of(context).pushReplacement(
          PageRouteBuilder(
            transitionDuration: const Duration(milliseconds: 500),
            pageBuilder: (_, __, ___) => const CameraScreen(),
            transitionsBuilder: (_, animation, __, child) =>
                FadeTransition(opacity: animation, child: child),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  Future<void> _handleStoreActivation() async {
    final password = _passwordController.text.trim();
    if (password.isEmpty) {
      setState(() {
        _errorMessage = 'store_activation.enter_password_first'.trSafe();
      });
      return;
    }

    // Verify password against store codes and cryptographic hash
    if (!BrandAssetService.verifyStorePassword(password)) {
      setState(() {
        _errorMessage = 'store_activation.invalid_password'.trSafe();
      });
      return;
    }

    setState(() {
      _isProcessing = true;
      _downloadProgress = 0.05;
      _statusMessage = 'store_activation.verifying'.trSafe();
      _errorMessage = null;
      _isSuccess = false;
    });

    try {
      final success = await BrandAssetService.activateStoreWithPassword(
        password,
        onProgress: (progress, status) {
          if (mounted) {
            setState(() {
              _downloadProgress = progress;
              _statusMessage = status;
            });
          }
        },
      );

      if (!mounted) return;

      if (success) {
        setState(() {
          _isProcessing = false;
          _downloadProgress = 1.0;
          _isSuccess = true;
          _statusMessage = 'store_activation.success_applied'.trSafe();
        });

        final serverLogo = BrandAssetService.activeWatermarkLogo;
        if (serverLogo != AppSettingsService.defaultWatermarkLogo) {
          await AppSettingsService.setWatermarkLogo(serverLogo);
        }

        await Future.delayed(const Duration(milliseconds: 900));
        if (mounted) {
          if (widget.fromSettings && Navigator.canPop(context)) {
            Navigator.pop(context, true);
          } else {
            Navigator.of(context).pushReplacement(
              PageRouteBuilder(
                transitionDuration: const Duration(milliseconds: 500),
                pageBuilder: (_, __, ___) => const CameraScreen(),
                transitionsBuilder: (_, animation, __, child) =>
                    FadeTransition(opacity: animation, child: child),
              ),
            );
          }
        }
      } else {
        setState(() {
          _isProcessing = false;
          _errorMessage = 'store_activation.download_failed'.trSafe();
        });
      }
    } catch (e) {
      if (mounted) {
        setState(() {
          _isProcessing = false;
          _errorMessage = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    LocaleService.update(context.locale);
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final goldColor = AppTheme.getGoldColor(context);
    final canPop = widget.fromSettings || Navigator.canPop(context);

    return Scaffold(
      backgroundColor: isDark ? const Color(0xFF121212) : const Color(0xFFFBFBFB),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 16),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                // Top Header Row with Navigation & Language Selector
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    if (canPop)
                      IconButton(
                        icon: const Icon(Icons.arrow_back_ios_new_rounded, size: 20),
                        color: textPrimary,
                        onPressed: () => Navigator.pop(context),
                      )
                    else
                      const SizedBox(width: 44),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
                      decoration: BoxDecoration(
                        color: AppTheme.primaryRed.withOpacity(0.08),
                        borderRadius: BorderRadius.circular(16),
                        border: Border.all(color: AppTheme.primaryRed.withOpacity(0.2)),
                      ),
                      child: Text(
                        'HDL-CAM',
                        style: GoogleFonts.outfit(
                          fontSize: 13,
                          fontWeight: FontWeight.bold,
                          color: AppTheme.primaryRed,
                          letterSpacing: 1.2,
                        ),
                      ),
                    ),
                    IconButton(
                      icon: const Icon(
                        Icons.language_rounded,
                        color: AppTheme.primaryRed,
                        size: 26,
                      ),
                      onPressed: _showLanguageSelector,
                      tooltip: 'language.title'.trSafe(),
                    ),
                  ],
                ),
                const SizedBox(height: 12),

                // Hero Icon Badge
                Center(
                  child: Container(
                    width: 80,
                    height: 80,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      gradient: const LinearGradient(
                        colors: [Color(0xFFE5252A), Color(0xFFB71C1C)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: const Color(0xFFE5252A).withOpacity(0.35),
                          blurRadius: 18,
                          offset: const Offset(0, 8),
                        ),
                      ],
                    ),
                    child: const Icon(
                      Icons.photo_camera_rounded,
                      color: Colors.white,
                      size: 40,
                    ),
                  ),
                ),
                const SizedBox(height: 16),

                // Title & Subtitle
                Text(
                  'store_activation.config_title'.trSafe(),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.outfit(
                    fontSize: 22,
                    fontWeight: FontWeight.bold,
                    color: textPrimary,
                    letterSpacing: -0.5,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  'store_activation.config_desc'.trSafe(),
                  textAlign: TextAlign.center,
                  style: GoogleFonts.inter(
                    fontSize: 13,
                    color: textSecondary,
                    height: 1.4,
                  ),
                ),
                const SizedBox(height: 20),

                // Section Label: Pilih Mode Penggunaan
                Padding(
                  padding: const EdgeInsets.only(left: 4, bottom: 10),
                  child: Text(
                    'store_activation.select_mode'.trSafe(),
                    style: GoogleFonts.inter(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 1.1,
                      color: const Color(0xFFE5252A),
                    ),
                  ),
                ),

                // Card 1: Mode Umum (General)
                InkWell(
                  onTap: (_isProcessing || _isSuccess)
                      ? null
                      : () {
                          setState(() {
                            _selectedMode = 'GENERAL';
                            _errorMessage = null;
                            _passwordController.clear();
                          });
                        },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _selectedMode == 'GENERAL'
                          ? (isDark ? const Color(0xFF2C2C2C) : const Color(0xFFFFF5F5))
                          : (isDark ? const Color(0xFF1E1E1E) : Colors.white),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _selectedMode == 'GENERAL'
                            ? const Color(0xFFE5252A)
                            : Colors.grey.withOpacity(0.25),
                        width: _selectedMode == 'GENERAL' ? 2.0 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Radio<String>(
                          value: 'GENERAL',
                          groupValue: _selectedMode,
                          activeColor: const Color(0xFFE5252A),
                          onChanged: (_isProcessing || _isSuccess)
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setState(() {
                                      _selectedMode = val;
                                      _errorMessage = null;
                                    });
                                  }
                                },
                        ),
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: Colors.grey.withOpacity(0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.camera_alt_outlined,
                            size: 22,
                            color: Colors.blueGrey,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'store_activation.mode_general'.trSafe(),
                                    style: GoogleFonts.outfit(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: Colors.grey.withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'store_activation.badge_standard'.trSafe(),
                                      style: GoogleFonts.inter(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: textSecondary,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'store_activation.general_desc'.trSafe(),
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),

                // Card 2: Mode HDL-Store (Resmi)
                InkWell(
                  onTap: (_isProcessing || _isSuccess)
                      ? null
                      : () {
                          setState(() {
                            _selectedMode = 'HDL-STORE';
                            _errorMessage = null;
                          });
                        },
                  borderRadius: BorderRadius.circular(16),
                  child: Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: _selectedMode == 'HDL-STORE'
                          ? (isDark ? const Color(0xFF2C2C2C) : const Color(0xFFFFF5F5))
                          : (isDark ? const Color(0xFF1E1E1E) : Colors.white),
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(
                        color: _selectedMode == 'HDL-STORE'
                            ? const Color(0xFFE5252A)
                            : Colors.grey.withOpacity(0.25),
                        width: _selectedMode == 'HDL-STORE' ? 2.0 : 1.0,
                      ),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
                          blurRadius: 8,
                          offset: const Offset(0, 3),
                        ),
                      ],
                    ),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Radio<String>(
                          value: 'HDL-STORE',
                          groupValue: _selectedMode,
                          activeColor: const Color(0xFFE5252A),
                          onChanged: (_isProcessing || _isSuccess)
                              ? null
                              : (val) {
                                  if (val != null) {
                                    setState(() {
                                      _selectedMode = val;
                                      _errorMessage = null;
                                    });
                                  }
                                },
                        ),
                        Container(
                          margin: const EdgeInsets.only(top: 8),
                          padding: const EdgeInsets.all(10),
                          decoration: BoxDecoration(
                            color: const Color(0xFFE5252A).withOpacity(0.12),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(
                            Icons.store_mall_directory_rounded,
                            size: 22,
                            color: Color(0xFFE5252A),
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text(
                                    'store_activation.mode_hdl_store'.trSafe(),
                                    style: GoogleFonts.outfit(
                                      fontWeight: FontWeight.bold,
                                      fontSize: 16,
                                      color: textPrimary,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: const Color(0xFFE5252A).withOpacity(0.15),
                                      borderRadius: BorderRadius.circular(6),
                                    ),
                                    child: Text(
                                      'store_activation.badge_store'.trSafe(),
                                      style: const TextStyle(
                                        fontSize: 10,
                                        fontWeight: FontWeight.bold,
                                        color: Color(0xFFE5252A),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 4),
                              Text(
                                'store_activation.hdl_desc'.trSafe(),
                                style: GoogleFonts.inter(
                                  fontSize: 12,
                                  color: textSecondary,
                                  height: 1.35,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 20),

                // Dynamic Action Area based on Selected Mode
                if (_selectedMode == 'GENERAL') ...[
                  // Button Continue with General Mode
                  SizedBox(
                    width: double.infinity,
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryRed,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
                        elevation: 2,
                      ),
                      onPressed: _isProcessing ? null : _handleGeneralMode,
                      child: _isProcessing
                          ? const SizedBox(
                              height: 22,
                              width: 22,
                              child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                            )
                          : Row(
                              mainAxisAlignment: MainAxisAlignment.center,
                              children: [
                                Text(
                                  'store_activation.btn_enter_general'.trSafe(),
                                  style: GoogleFonts.outfit(
                                    fontWeight: FontWeight.bold,
                                    fontSize: 15,
                                    color: Colors.white,
                                  ),
                                ),
                                const SizedBox(width: 8),
                                const Icon(Icons.arrow_forward_rounded, color: Colors.white, size: 18),
                              ],
                            ),
                    ),
                  ),
                ] else ...[
                  // Mode HDL-STORE requires password and downloads official company assets
                  Container(
                    padding: const EdgeInsets.all(18),
                    decoration: BoxDecoration(
                      color: isDark ? const Color(0xFF1E1E1E) : Colors.white,
                      borderRadius: BorderRadius.circular(16),
                      border: Border.all(color: const Color(0xFFE5252A).withOpacity(0.2)),
                      boxShadow: [
                        BoxShadow(
                          color: Colors.black.withOpacity(isDark ? 0.25 : 0.04),
                          blurRadius: 10,
                          offset: const Offset(0, 4),
                        ),
                      ],
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'store_activation.password_label'.trSafe(),
                          style: GoogleFonts.inter(
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                            letterSpacing: 0.8,
                            color: goldColor,
                          ),
                        ),
                        const SizedBox(height: 8),

                        // Password Input Field
                        TextField(
                          controller: _passwordController,
                          obscureText: _obscurePassword,
                          enabled: !_isProcessing && !_isSuccess,
                          style: GoogleFonts.outfit(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                            letterSpacing: 1.2,
                            color: textPrimary,
                          ),
                          decoration: InputDecoration(
                            hintText: 'store_activation.password_hint'.trSafe(),
                            hintStyle: GoogleFonts.inter(
                              color: textSecondary.withOpacity(0.5),
                              fontSize: 13,
                              letterSpacing: 0,
                            ),
                            filled: true,
                            fillColor: isDark ? const Color(0xFF2A2A2A) : const Color(0xFFF7F7F7),
                            prefixIcon: Icon(Icons.lock_outline_rounded, color: goldColor, size: 20),
                            suffixIcon: IconButton(
                              icon: Icon(
                                _obscurePassword
                                    ? Icons.visibility_off_rounded
                                    : Icons.visibility_rounded,
                                color: textSecondary,
                                size: 20,
                              ),
                              onPressed: () => setState(() => _obscurePassword = !_obscurePassword),
                            ),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: Colors.grey.withOpacity(0.25)),
                            ),
                            focusedBorder: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(12),
                              borderSide: BorderSide(color: goldColor, width: 1.6),
                            ),
                          ),
                          onChanged: (_) => setState(() => _errorMessage = null),
                          onSubmitted: (_) => _handleStoreActivation(),
                        ),

                        // Error Banner
                        if (_errorMessage != null) ...[
                          const SizedBox(height: 10),
                          Container(
                            padding: const EdgeInsets.all(10),
                            decoration: BoxDecoration(
                              color: Colors.red.withOpacity(0.08),
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(color: Colors.red.withOpacity(0.3)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 16),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    _errorMessage!,
                                    style: GoogleFonts.inter(color: Colors.redAccent, fontSize: 12),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        // Progress Indicator during download
                        if (_isProcessing) ...[
                          const SizedBox(height: 16),
                          ClipRRect(
                            borderRadius: BorderRadius.circular(8),
                            child: LinearProgressIndicator(
                              value: _downloadProgress > 0 ? _downloadProgress : null,
                              minHeight: 8,
                              backgroundColor: Colors.grey.withOpacity(0.2),
                              valueColor: const AlwaysStoppedAnimation<Color>(Color(0xFFE5252A)),
                            ),
                          ),
                          const SizedBox(height: 10),
                          Row(
                            children: [
                              const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  valueColor: AlwaysStoppedAnimation<Color>(Color(0xFFE5252A)),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Text(
                                  _statusMessage,
                                  style: GoogleFonts.inter(fontSize: 12, color: textSecondary),
                                ),
                              ),
                              Text(
                                '${(_downloadProgress * 100).toInt()}%',
                                style: GoogleFonts.outfit(
                                  fontSize: 12,
                                  fontWeight: FontWeight.bold,
                                  color: const Color(0xFFE5252A),
                                ),
                              ),
                            ],
                          ),
                        ],

                        // Success Banner
                        if (_isSuccess) ...[
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.all(12),
                            decoration: BoxDecoration(
                              color: Colors.green.withOpacity(0.12),
                              borderRadius: BorderRadius.circular(12),
                              border: Border.all(color: Colors.green.withOpacity(0.3)),
                            ),
                            child: Row(
                              children: [
                                const Icon(Icons.check_circle_rounded, color: Colors.green, size: 22),
                                const SizedBox(width: 10),
                                Expanded(
                                  child: Text(
                                    _statusMessage,
                                    style: GoogleFonts.inter(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w600,
                                      color: Colors.green.shade700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],

                        const SizedBox(height: 16),

                        // Action Button: Verifikasi & Unduh Aset
                        SizedBox(
                          width: double.infinity,
                          child: ElevatedButton(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: AppTheme.primaryRed,
                              padding: const EdgeInsets.symmetric(vertical: 15),
                              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                              elevation: 2,
                            ),
                            onPressed: (_isProcessing || _isSuccess) ? null : _handleStoreActivation,
                            child: _isProcessing
                                ? const SizedBox(
                                    height: 22,
                                    width: 22,
                                    child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                                  )
                                : Row(
                                    mainAxisAlignment: MainAxisAlignment.center,
                                    children: [
                                      const Icon(Icons.cloud_download_rounded, color: Colors.white, size: 20),
                                      const SizedBox(width: 8),
                                      Text(
                                        'store_activation.btn_verify_download'.trSafe(),
                                        style: GoogleFonts.outfit(
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                          color: Colors.white,
                                        ),
                                      ),
                                    ],
                                  ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],

                if (!widget.fromSettings) ...[
                  const SizedBox(height: 24),

                  // Note footer: Hanya muncul sekali saat pertama install
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 14,
                        color: Colors.grey.shade400,
                      ),
                      const SizedBox(width: 6),
                      Text(
                        'store_activation.once_notice'.trSafe(),
                        style: GoogleFonts.inter(
                          fontSize: 11,
                          color: Colors.grey.shade500,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
