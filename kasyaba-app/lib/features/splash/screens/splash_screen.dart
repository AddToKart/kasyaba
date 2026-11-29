import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// The splash is the same in light and dark mode, and Android's own launch
/// screen uses the same navy, so the app opens without a flash.
const Color kSplashBackground = Color(0xFF010715);
const Color _glow = Color(0xFF071427);

const String kSplashLogoAsset = 'assets/images/brand/splash_logo.png';
const String _nameAsset = 'assets/images/brand/splash_name.png';

/// Shown while the stored session is being restored so authenticated users
/// never see a flash of the login screen on cold start (Figma node 22:15100).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: kSplashBackground,
        body: DecoratedBox(
          decoration: const BoxDecoration(
            gradient: RadialGradient(
              radius: 0.75,
              colors: [_glow, kSplashBackground],
            ),
          ),
          child: Center(
            child: Semantics(
              label: 'Kasyaba, loading',
              image: true,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Image.asset(kSplashLogoAsset, width: 128, height: 132),
                  const SizedBox(height: 6),
                  Image.asset(_nameAsset, width: 128, height: 10),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
