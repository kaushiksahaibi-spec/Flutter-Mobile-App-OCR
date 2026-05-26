import 'package:flutter/material.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';

class PoweredByFooter extends StatelessWidget {
  const PoweredByFooter({super.key, this.light = false});

  /// When true, renders as semi-transparent dark text (on gold bg).
  /// When false, renders as muted grey (on white/scaffold bg).
  final bool light;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 18, top: 8),
      child: Text(
        'Powered By Risers-X',
        style: TextStyle(
          fontSize: 12,
          letterSpacing: 0.3,
          color: light
              ? AppColors.textDark.withValues(alpha: 0.45)
              : AppColors.textMuted.withValues(alpha: 0.60),
        ),
      ),
    );
  }
}
