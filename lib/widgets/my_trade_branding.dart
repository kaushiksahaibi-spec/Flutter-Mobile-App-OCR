import 'package:flutter/material.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';

/// "My **Trade**" header logo — dark on gold background.
class MyTradeLogo extends StatelessWidget {
  const MyTradeLogo({
    super.key,
    this.alignment = Alignment.centerLeft,
    this.fontSize = 22,
    this.color = AppColors.textDark,
  });

  final Alignment alignment;
  final double fontSize;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: alignment,
      child: RichText(
        text: TextSpan(
          style: TextStyle(fontSize: fontSize, color: color),
          children: [
            TextSpan(
              text: 'My ',
              style: TextStyle(
                  fontWeight: FontWeight.w400, fontSize: fontSize),
            ),
            TextSpan(
              text: 'Trade',
              style: TextStyle(
                fontSize: fontSize + 5,
                fontWeight: FontWeight.w900,
                fontStyle: FontStyle.italic,
                letterSpacing: 0.4,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Large centred splash branding on gold background.
class MyTradeSplashTitle extends StatelessWidget {
  const MyTradeSplashTitle({super.key});

  @override
  Widget build(BuildContext context) {
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Icon badge
        Container(
          width: 110,
          height: 110,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: AppColors.navy,
            boxShadow: [
              BoxShadow(
                color: AppColors.navy.withValues(alpha: 0.35),
                blurRadius: 24,
                offset: const Offset(0, 8),
              ),
            ],
          ),
          child: const Icon(
            Icons.storefront_rounded,
            size: 56,
            color: Colors.white,
          ),
        ),
        const SizedBox(height: 36),
        RichText(
          textAlign: TextAlign.center,
          text: const TextSpan(
            style: TextStyle(
                fontSize: 42, color: AppColors.textDark),
            children: [
              TextSpan(
                text: 'My ',
                style: TextStyle(fontWeight: FontWeight.w300),
              ),
              TextSpan(
                text: 'Trade',
                style: TextStyle(
                  fontSize: 52,
                  fontWeight: FontWeight.w900,
                  fontStyle: FontStyle.italic,
                  letterSpacing: 0.5,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 12),
        Text(
          'Smartest way to do Trade',
          style: TextStyle(
            fontSize: 16,
            color: AppColors.textDark.withValues(alpha: 0.60),
            fontWeight: FontWeight.w400,
            letterSpacing: 0.3,
          ),
        ),
      ],
    );
  }
}
