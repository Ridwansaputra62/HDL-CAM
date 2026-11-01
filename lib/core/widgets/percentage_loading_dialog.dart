import 'dart:async';
import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import 'package:hdl_cam/core/theme/app_theme.dart';

/// Clean and focused loading dialog that displays an animated circular progress
/// and its percentage only.
class PercentageLoadingDialog extends StatefulWidget {
  final ValueNotifier<double> progressNotifier;

  const PercentageLoadingDialog({
    super.key,
    required this.progressNotifier,
  });

  /// Displays the percentage dialog, executes [task], smoothly drives progress,
  /// and automatically closes when complete.
  static Future<T?> show<T>({
    required BuildContext context,
    required Future<T?> Function(ValueNotifier<double> progressNotifier) task,
  }) async {
    final safeNotifier = ValueNotifier<double>(0.0);
    double highestProgress = 0.0;

    void updateProgress(double value) {
      if (value > highestProgress) {
        highestProgress = value.clamp(0.0, 1.0);
        safeNotifier.value = highestProgress;
      }
    }

    // Task notifier received by the caller
    final taskNotifier = ValueNotifier<double>(0.0);
    taskNotifier.addListener(() {
      updateProgress(taskNotifier.value);
    });

    // Initial soft crawl while waiting for preliminary tasks (e.g. boundary render),
    // strictly capped at 20% so it never outpaces the actual process
    final softCrawlTimer = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (highestProgress < 0.20) {
        updateProgress(highestProgress + 0.003);
      }
    });

    // Display non-dismissible dialog
    showDialog(
      context: context,
      barrierDismissible: false,
      barrierColor: Colors.black54,
      builder: (dialogCtx) => PopScope(
        canPop: false,
        child: PercentageLoadingDialog(progressNotifier: safeNotifier),
      ),
    );

    try {
      final T? result = await task(taskNotifier);

      softCrawlTimer.cancel();
      updateProgress(1.0);
      await Future.delayed(const Duration(milliseconds: 280));

      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      return result;
    } catch (e) {
      softCrawlTimer.cancel();
      if (context.mounted) {
        Navigator.of(context, rootNavigator: true).pop();
      }
      rethrow;
    }
  }

  @override
  State<PercentageLoadingDialog> createState() => _PercentageLoadingDialogState();
}

class _PercentageLoadingDialogState extends State<PercentageLoadingDialog> with SingleTickerProviderStateMixin {
  late AnimationController _animController;
  late Animation<double> _animation;
  double _currentValue = 0.0;

  @override
  void initState() {
    super.initState();
    _animController = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 160),
    );
    _animation = Tween<double>(begin: 0.0, end: 0.0).animate(_animController);

    widget.progressNotifier.addListener(_onProgressChanged);
    _updateProgress(widget.progressNotifier.value);
  }

  void _onProgressChanged() {
    _updateProgress(widget.progressNotifier.value);
  }

  void _updateProgress(double target) {
    if (!mounted) return;
    // Strict safeguard: NEVER allow percentage to animate backward
    if (target <= _currentValue && _currentValue > 0.0) return;

    _animController.stop();
    final double start = _currentValue;
    final double end = target.clamp(start, 1.0);

    _animation = Tween<double>(
      begin: start,
      end: end,
    ).animate(CurvedAnimation(
      parent: _animController,
      curve: Curves.easeOutCubic,
    ))..addListener(() {
      if (mounted) {
        setState(() {
          if (_animation.value > _currentValue) {
            _currentValue = _animation.value;
          }
        });
      }
    });

    _animController.forward(from: 0.0);
  }

  @override
  void dispose() {
    widget.progressNotifier.removeListener(_onProgressChanged);
    _animController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final int pct = (_currentValue * 100).clamp(0, 100).toInt();

    return Center(
      child: Material(
        color: Colors.transparent,
        child: Container(
          width: 130,
          height: 130,
          decoration: BoxDecoration(
            color: const Color(0xFF1E1E22).withOpacity(0.95),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: Colors.white.withOpacity(0.12),
              width: 1.5,
            ),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withOpacity(0.55),
                blurRadius: 24,
                spreadRadius: 2,
                offset: const Offset(0, 6),
              ),
            ],
          ),
          child: Stack(
            alignment: Alignment.center,
            children: [
              // Circular Track (Light background ring)
              SizedBox(
                width: 76,
                height: 76,
                child: CircularProgressIndicator(
                  value: 1.0,
                  strokeWidth: 5.5,
                  valueColor: AlwaysStoppedAnimation<Color>(Colors.white.withOpacity(0.08)),
                ),
              ),
              // Circular Progress Indicator (Active animated ring)
              SizedBox(
                width: 76,
                height: 76,
                child: CircularProgressIndicator(
                  value: _currentValue,
                  strokeWidth: 5.5,
                  strokeCap: StrokeCap.round,
                  valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primaryRed),
                ),
              ),
              // Percentage text only in the center
              Row(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.baseline,
                textBaseline: TextBaseline.alphabetic,
                children: [
                  Text(
                    '$pct',
                    style: GoogleFonts.outfit(
                      color: Colors.white,
                      fontSize: 24,
                      fontWeight: FontWeight.bold,
                      letterSpacing: -0.5,
                    ),
                  ),
                  Text(
                    '%',
                    style: GoogleFonts.outfit(
                      color: AppTheme.primaryRed,
                      fontSize: 14,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
