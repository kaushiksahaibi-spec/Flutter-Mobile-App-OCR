import 'package:flutter/material.dart';

import 'package:label_scanner/screens/sale_screen.dart';
import 'package:label_scanner/screens/speak_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';
import 'package:label_scanner/widgets/powered_by_footer.dart';

/// Screen-New — sale session overview / landing page.
///
/// Displayed when the user taps "Sale" on the Menu screen.
/// Shows the sale table, totals, and Scan / Speak entry points.
/// Tapping Scan navigates to [SaleScreen] (Screen-02) which handles
/// the full camera → OCR → product-match → quantity → billing pipeline.
class SaleEntryScreen extends StatelessWidget {
  const SaleEntryScreen({super.key, required this.autoCaptureConfig});

  final AutoCaptureConfig autoCaptureConfig;

  void _openScan(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SaleScreen(autoCaptureConfig: autoCaptureConfig),
      ),
    );
  }

  void _openSpeak(BuildContext context) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const SpeakScreen()),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildHeader(context),
          Expanded(child: _buildBody(context)),
          const Center(child: PoweredByFooter()),
          const SizedBox(height: 8),
        ],
      ),
    );
  }

  // ── Header ─────────────────────────────────────────────────────────────────

  Widget _buildHeader(BuildContext context) {
    return Container(
      color: AppColors.gold,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 20, 14),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: AppColors.textDark, size: 20),
                onPressed: () => Navigator.of(context).pop(),
              ),
              const Spacer(),
              RichText(
                text: const TextSpan(
                  children: [
                    TextSpan(
                      text: 'My ',
                      style: TextStyle(
                        color: AppColors.textDark,
                        fontSize: 22,
                        fontStyle: FontStyle.italic,
                        fontWeight: FontWeight.w400,
                      ),
                    ),
                    TextSpan(
                      text: 'Trade',
                      style: TextStyle(
                        color: AppColors.textDark,
                        fontSize: 22,
                        fontWeight: FontWeight.w900,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Body ───────────────────────────────────────────────────────────────────

  Widget _buildBody(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Table header ──────────────────────────────────────────────────
        _buildTableHeader(),
        // ── Scan / Speak row ──────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _SaleEntryBtn(
                icon: Icons.qr_code_scanner_rounded,
                label: 'Scan',
                onPressed: () => _openScan(context),
              ),
              const SizedBox(width: 10),
              _SaleEntryBtn(
                icon: Icons.mic_rounded,
                label: 'Speak',
                onPressed: () => _openSpeak(context),
              ),
            ],
          ),
        ),
        // ── Empty product list area ───────────────────────────────────────
        const Expanded(child: _EmptyListArea()),
        // ── Gold divider before totals ────────────────────────────────────
        const Divider(color: AppColors.gold, thickness: 1.5),
        // ── Totals ────────────────────────────────────────────────────────
        const Padding(
          padding: EdgeInsets.fromLTRB(16, 10, 16, 0),
          child: Column(
            children: [
              _TotalLine(label: 'Total Price', value: 0.0),
              SizedBox(height: 4),
              _TotalLine(label: 'GST', value: 0.0),
              SizedBox(height: 4),
              _TotalLine(label: 'Amount To Pay', value: 0.0, bold: true),
            ],
          ),
        ),
        const SizedBox(height: 12),
        // ── Submit / Cancel ───────────────────────────────────────────────
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Row(
            children: [
              Expanded(
                child: ElevatedButton(
                  onPressed: () {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(
                        content: Text(
                            'Scan products first before submitting.'),
                      ),
                    );
                  },
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.cta,
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(50),
                    shape: RoundedRectangleBorder(
                      borderRadius:
                          BorderRadius.circular(AppRadius.button),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                      letterSpacing: 0.5,
                    ),
                  ),
                  child: const Text('Submit'),
                ),
              ),
              const SizedBox(width: 14),
              TextButton(
                onPressed: () => Navigator.of(context).pop(),
                style: TextButton.styleFrom(
                    foregroundColor: AppColors.cancel),
                child: const Text(
                  'Cancel',
                  style: TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 15,
                    decoration: TextDecoration.underline,
                    decorationColor: AppColors.cancel,
                  ),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 10),
      ],
    );
  }

  // ── Table header row ───────────────────────────────────────────────────────

  Widget _buildTableHeader() {
    const cols = ['Product Name', 'Quantity', 'Unit Price', 'Price'];
    return Container(
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(color: AppColors.navy.withValues(alpha: 0.25)),
        ),
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < cols.length; i++) ...[
              if (i > 0)
                VerticalDivider(
                  width: 1,
                  thickness: 1,
                  color: AppColors.navy.withValues(alpha: 0.25),
                ),
              Expanded(
                flex: i == 0 ? 3 : 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 14, vertical: 13),
                  child: Text(
                    cols[i],
                    style: const TextStyle(
                      color: AppColors.navy,
                      fontWeight: FontWeight.w800,
                      fontSize: 13,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

// ── Private widgets ────────────────────────────────────────────────────────────

class _SaleEntryBtn extends StatelessWidget {
  const _SaleEntryBtn({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.cta,
        foregroundColor: Colors.white,
        minimumSize: const Size(0, 40),
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
        textStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _EmptyListArea extends StatelessWidget {
  const _EmptyListArea();

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 68,
            height: 68,
            decoration: BoxDecoration(
              color: AppColors.gold.withValues(alpha: 0.18),
              shape: BoxShape.circle,
            ),
            child: const Icon(
              Icons.qr_code_scanner_rounded,
              size: 34,
              color: AppColors.textMuted,
            ),
          ),
          const SizedBox(height: 14),
          const Text(
            'No items yet',
            style: TextStyle(
              fontSize: 15,
              fontWeight: FontWeight.w700,
              color: AppColors.textDark,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Tap Scan to start scanning products',
            style: TextStyle(
              fontSize: 12,
              color: AppColors.textMuted,
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({
    required this.label,
    required this.value,
    this.bold = false,
  });
  final String label;
  final double value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          '$label - ',
          style: TextStyle(
            fontSize: bold ? 14 : 13,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: bold ? AppColors.navy : AppColors.textMuted,
          ),
        ),
        Text(
          value.toStringAsFixed(2),
          style: TextStyle(
            fontSize: bold ? 16 : 13,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            color: bold ? AppColors.navy : AppColors.textDark,
          ),
        ),
      ],
    );
  }
}
