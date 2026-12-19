import 'package:flutter/material.dart';
import 'package:hdl_cam/core/services/brand_asset_service.dart';
import 'package:hdl_cam/screens/camera_screen.dart';

class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key});

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  @override
  void initState() {
    super.initState();

    // Always enter CameraScreen directly in General mode on first launch
    Future.delayed(const Duration(milliseconds: 2000), () {
      if (!mounted) return;

      Navigator.of(context).pushReplacement(
        PageRouteBuilder(
          transitionDuration: const Duration(milliseconds: 400),
          pageBuilder: (_, __, ___) => const CameraScreen(),
          transitionsBuilder: (_, animation, __, child) {
            return FadeTransition(opacity: animation, child: child);
          },
        ),
      );
    });
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Pre-cache key brand assets for zero latency UI
    precacheImage(BrandAssetService.getSplashImageProvider(), context);
    precacheImage(BrandAssetService.getImageProvider(BrandAssetService.activeWatermarkLogo), context);
    precacheImage(BrandAssetService.getImageProvider(BrandAssetService.activeHiLogo), context);
    precacheImage(BrandAssetService.getImageProvider(BrandAssetService.activeCollageLogo), context);
    precacheImage(BrandAssetService.getImageProvider(BrandAssetService.activeTemplateLogo), context);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: SizedBox.expand(
        child: ValueListenableBuilder<int>(
          valueListenable: BrandAssetService.assetsVersionNotifier,
          builder: (context, _, __) {
            return Image(
              image: BrandAssetService.getSplashImageProvider(),
              fit: BoxFit.cover,
            );
          },
        ),
      ),
    );
  }
}
