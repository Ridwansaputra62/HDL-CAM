import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';

class StoreActivationDialog extends StatefulWidget {
  const StoreActivationDialog({super.key});

  static Future<bool?> show(BuildContext context) {
    return showDialog<bool>(
      context: context,
      barrierDismissible: true,
      builder: (context) => const StoreActivationDialog(),
    );
  }

  @override
  State<StoreActivationDialog> createState() => _StoreActivationDialogState();
}

class _StoreActivationDialogState extends State<StoreActivationDialog> {
  final TextEditingController _codeController = TextEditingController();
  bool _isLoading = false;
  double _progress = 0.0;
  String _statusText = '';
  String? _errorMessage;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _handleActivate() async {
    final code = _codeController.text.trim();
    if (code.isEmpty) {
      setState(() {
        _errorMessage = 'Silakan masukkan kode toko terlebih dahulu';
      });
      return;
    }

    setState(() {
      _isLoading = true;
      _errorMessage = null;
      _progress = 0.0;
      _statusText = 'Memverifikasi otorisasi...';
    });

    bool success = false;
    if (BrandAssetService.verifyStorePassword(code)) {
      success = await BrandAssetService.activateStoreWithPassword(
        code,
        onProgress: (prog, status) {
          if (mounted) {
            setState(() {
              _progress = prog;
              _statusText = status;
            });
          }
        },
      );
    } else if (code.toUpperCase() == BrandAssetService.validActivationCode) {
      success = await BrandAssetService.activateStore(
        code,
        onProgress: (prog, status) {
          if (mounted) {
            setState(() {
              _progress = prog;
              _statusText = status;
            });
          }
        },
      );
    }

    if (!mounted) return;

    if (success) {
      setState(() {
        _isLoading = false;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle_rounded, color: Colors.greenAccent),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Aset toko resmi berhasil diunduh dan diaktifkan!',
                  style: GoogleFonts.inter(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          backgroundColor: Colors.black87,
          behavior: SnackBarBehavior.floating,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        ),
      );
      Navigator.of(context).pop(true);
    } else {
      setState(() {
        _isLoading = false;
        _errorMessage = 'Kata sandi atau kode otorisasi tidak valid.';
      });
    }
  }

  Future<void> _handleDeactivate() async {
    await BrandAssetService.deactivateStore();
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'Mode toko resmi dinonaktifkan (kembali ke default)',
            style: GoogleFonts.inter(),
          ),
          backgroundColor: Colors.black87,
        ),
      );
      Navigator.of(context).pop(false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final surfaceColor = AppTheme.getSurfaceColor(context);
    final textPrimary = AppTheme.getTextPrimary(context);
    final textSecondary = AppTheme.getTextSecondary(context);
    final goldColor = AppTheme.getGoldColor(context);
    final isActivated = BrandAssetService.isActivated;

    return Dialog(
      backgroundColor: surfaceColor,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 24, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.all(22),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Header
            Row(
              children: [
                Container(
                  padding: const EdgeInsets.all(10),
                  decoration: BoxDecoration(
                    color: goldColor.withOpacity(0.15),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    isActivated ? Icons.verified_rounded : Icons.cloud_download_rounded,
                    color: goldColor,
                    size: 26,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        isActivated ? 'Aset Toko HDL Aktif' : 'Aktivasi Kode Toko',
                        style: GoogleFonts.outfit(
                          fontSize: 18,
                          fontWeight: FontWeight.bold,
                          color: textPrimary,
                        ),
                      ),
                      Text(
                        isActivated ? 'Aset resmi telah terpasang' : 'Unduh logo & template resmi HDL',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: textSecondary,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: Icon(Icons.close_rounded, color: textSecondary, size: 20),
                ),
              ],
            ),
            const SizedBox(height: 16),

            if (isActivated) ...[
              // Already activated banner
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: Colors.green.withOpacity(0.12),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: Colors.green.withOpacity(0.3)),
                ),
                child: Row(
                  children: [
                    const Icon(Icons.check_circle_rounded, color: Colors.greenAccent, size: 24),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        'Aplikasi terhubung dengan paket logo & template HDL resmi.',
                        style: GoogleFonts.inter(
                          fontSize: 12,
                          color: textPrimary,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              // Option to re-sync or reset
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: Colors.redAccent,
                        side: const BorderSide(color: Colors.redAccent, width: 1),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: _handleDeactivate,
                      child: Text(
                        'Reset ke Default',
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.w600),
                      ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: ElevatedButton(
                      style: ElevatedButton.styleFrom(
                        backgroundColor: AppTheme.primaryRed,
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                        padding: const EdgeInsets.symmetric(vertical: 12),
                      ),
                      onPressed: () {
                        _codeController.text = BrandAssetService.validActivationCode;
                        _handleActivate();
                      },
                      child: Text(
                        'Sinkron Ulang',
                        style: GoogleFonts.inter(fontSize: 12, fontWeight: FontWeight.bold, color: Colors.white),
                      ),
                    ),
                  ),
                ],
              ),
            ] else ...[
              Text(
                'Masukkan kode otorisasi toko untuk mengunduh semua logo resmi, maskot panda, dan template kolase langsung dari server cloud.',
                style: GoogleFonts.inter(
                  fontSize: 12,
                  color: textSecondary,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 14),

              // TextField
              TextField(
                controller: _codeController,
                textCapitalization: TextCapitalization.characters,
                enabled: !_isLoading,
                style: GoogleFonts.outfit(
                  fontSize: 16,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 1.5,
                  color: textPrimary,
                ),
                decoration: InputDecoration(
                  hintText: 'Contoh: HDL-STORE',
                  hintStyle: GoogleFonts.outfit(
                    color: textSecondary.withOpacity(0.5),
                    letterSpacing: 1.0,
                  ),
                  filled: true,
                  fillColor: isDark ? Colors.black26 : Colors.grey.shade100,
                  prefixIcon: Icon(Icons.key_rounded, color: goldColor, size: 20),
                  suffixIcon: _codeController.text.isNotEmpty
                      ? IconButton(
                          icon: const Icon(Icons.clear, size: 18),
                          onPressed: () => setState(() => _codeController.clear()),
                        )
                      : null,
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: Colors.white.withOpacity(0.1)),
                  ),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: goldColor, width: 1.5),
                  ),
                ),
                onChanged: (_) => setState(() => _errorMessage = null),
                onSubmitted: (_) => _handleActivate(),
              ),

              if (_errorMessage != null) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    const Icon(Icons.error_outline_rounded, color: Colors.redAccent, size: 16),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: GoogleFonts.inter(color: Colors.redAccent, fontSize: 11),
                      ),
                    ),
                  ],
                ),
              ],

              if (_isLoading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: _progress > 0 ? _progress : null,
                  backgroundColor: goldColor.withOpacity(0.15),
                  valueColor: AlwaysStoppedAnimation<Color>(goldColor),
                  borderRadius: BorderRadius.circular(4),
                ),
                const SizedBox(height: 8),
                Text(
                  _statusText,
                  style: GoogleFonts.inter(fontSize: 11, color: textSecondary),
                  textAlign: TextAlign.center,
                ),
              ],

              const SizedBox(height: 18),

              // Activate Button
              ElevatedButton(
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppTheme.primaryRed,
                  padding: const EdgeInsets.symmetric(vertical: 14),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  elevation: 2,
                ),
                onPressed: _isLoading ? null : _handleActivate,
                child: _isLoading
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          const Icon(Icons.cloud_download_rounded, color: Colors.white, size: 18),
                          const SizedBox(width: 8),
                          Text(
                            'Aktivasi & Unduh Logo Toko',
                            style: GoogleFonts.outfit(
                              fontWeight: FontWeight.bold,
                              fontSize: 14,
                              color: Colors.white,
                              letterSpacing: 0.5,
                            ),
                          ),
                        ],
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
