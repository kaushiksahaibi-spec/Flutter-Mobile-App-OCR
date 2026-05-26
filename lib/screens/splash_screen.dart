import 'dart:async';

import 'package:flutter/material.dart';
import 'package:label_scanner/screens/menu_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';
import 'package:label_scanner/widgets/my_trade_branding.dart';
import 'package:label_scanner/widgets/powered_by_footer.dart';

/// Opening splash — warm-gold background, navy icon badge,
/// dark "GET STARTED" CTA.  Auto-advances after 4 s.
class SplashScreen extends StatefulWidget {
  const SplashScreen({super.key, required this.autoCaptureConfig});

  final AutoCaptureConfig autoCaptureConfig;

  @override
  State<SplashScreen> createState() => _SplashScreenState();
}

class _SplashScreenState extends State<SplashScreen> {
  Timer? _autoTimer;

  @override
  void initState() {
    super.initState();
    _autoTimer = Timer(const Duration(seconds: 4), _goToMenu);
  }

  @override
  void dispose() {
    _autoTimer?.cancel();
    super.dispose();
  }

  void _goToMenu() {
    _autoTimer?.cancel();
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      PageRouteBuilder<void>(
        transitionDuration: const Duration(milliseconds: 500),
        pageBuilder: (_, anim, __) => FadeTransition(
          opacity: anim,
          child: MenuScreen(autoCaptureConfig: widget.autoCaptureConfig),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.gold,
      body: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // ── Branding (center) ──────────────────────────────────────────
            const Expanded(
              child: Center(child: MyTradeSplashTitle()),
            ),
            // ── GET STARTED button ─────────────────────────────────────────
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 44),
              child: ElevatedButton(
                onPressed: _goToMenu,
                style: ElevatedButton.styleFrom(
                  backgroundColor: AppColors.cta,
                  foregroundColor: Colors.white,
                  elevation: 4,
                  shadowColor: AppColors.cta.withValues(alpha: 0.30),
                  shape: RoundedRectangleBorder(
                    borderRadius:
                        BorderRadius.circular(AppRadius.button),
                  ),
                  minimumSize: const Size.fromHeight(56),
                ),
                child: const Text(
                  'GET STARTED',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 1.5,
                  ),
                ),
              ),
            ),
            const SizedBox(height: 20),
            // ── Sub-label ──────────────────────────────────────────────────
            Text(
              'Manage your trade, anywhere.',
              textAlign: TextAlign.center,
              style: TextStyle(
                fontSize: 13,
                color: AppColors.textDark.withValues(alpha: 0.55),
              ),
            ),
            const Center(child: PoweredByFooter(light: true)),
          ],
        ),
      ),
    );
  }
}
