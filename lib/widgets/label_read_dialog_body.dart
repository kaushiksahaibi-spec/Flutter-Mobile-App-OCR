import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:label_scanner/models/product_match_result.dart';
import 'package:label_scanner/widgets/product_match_panel.dart';

/// Scrollable body for the post-capture label dialog: optional preview + full text.
///
/// Avoids [LayoutBuilder] because [AlertDialog] wraps content in [IntrinsicWidth].
class LabelReadDialogBody extends StatelessWidget {
  const LabelReadDialogBody({
    super.key,
    required this.imagePath,
    required this.imageWidth,
    required this.imageHeight,
    required this.rawOcrText,
    this.productRect,
    this.showCapturedPreview = true,
    this.productMatch,
    this.productMatchLoading = false,
    this.productMatchError,
  });

  final String imagePath;
  final int imageWidth;
  final int imageHeight;
  final String rawOcrText;
  final ui.Rect? productRect;

  /// When `false`, skips the camera preview block (e.g. Whisper voice transcript).
  final bool showCapturedPreview;

  final ProductMatchResult? productMatch;
  final bool productMatchLoading;
  final String? productMatchError;

  @override
  Widget build(BuildContext context) {
    final raw = rawOcrText.trim();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      mainAxisSize: MainAxisSize.min,
      children: [
        if (showCapturedPreview) ...[
          Text(
            'Captured image',
            style: Theme.of(context).textTheme.titleSmall,
          ),
          const SizedBox(height: 8),
          _CapturedLabelPreview(
            imagePath: imagePath,
            imageWidth: imageWidth,
            imageHeight: imageHeight,
            productRect: productRect,
          ),
          const SizedBox(height: 20),
        ],
        Text(
          'Extracted label text',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        Card(
          elevation: 0,
          color: Theme.of(context).colorScheme.surfaceContainerHighest,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: SelectableText(
              raw.isEmpty ? '(no text detected)' : raw,
              style: Theme.of(context).textTheme.bodyLarge,
            ),
          ),
        ),
        if (productMatchLoading || productMatch != null || productMatchError != null)
          ProductMatchPanel(
            match: productMatch,
            isLoading: productMatchLoading,
            errorMessage: productMatchError,
          ),
      ],
    );
  }
}

class _CapturedLabelPreview extends StatelessWidget {
  const _CapturedLabelPreview({
    required this.imagePath,
    required this.imageWidth,
    required this.imageHeight,
    this.productRect,
  });

  final String imagePath;
  final int imageWidth;
  final int imageHeight;
  final ui.Rect? productRect;

  @override
  Widget build(BuildContext context) {
    if (imageWidth <= 0 || imageHeight <= 0) {
      return const SizedBox.shrink();
    }

    final screenW = MediaQuery.sizeOf(context).width;
    final screenH = MediaQuery.sizeOf(context).height;
    final maxW = (screenW - 72).clamp(120.0, 560.0);
    final maxH = screenH * 0.34;
    final scale = min(maxW / imageWidth, maxH / imageHeight);
    final dispW = imageWidth * scale;
    final dispH = imageHeight * scale;
    final rect = productRect;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Detected product region',
          style: Theme.of(context).textTheme.labelLarge?.copyWith(
                color: Theme.of(context).colorScheme.primary,
              ),
        ),
        const SizedBox(height: 8),
        ClipRRect(
          borderRadius: BorderRadius.circular(8),
          child: SizedBox(
            width: dispW,
            height: dispH,
            child: Stack(
              fit: StackFit.expand,
              children: [
                Image.file(
                  File(imagePath),
                  fit: BoxFit.fill,
                  filterQuality: FilterQuality.medium,
                ),
                if (rect != null && rect.width > 4 && rect.height > 4)
                  Positioned(
                    left: rect.left * scale,
                    top: rect.top * scale,
                    width: rect.width * scale,
                    height: rect.height * scale,
                    child: IgnorePointer(
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          border: Border.all(color: Colors.lightGreenAccent, width: 3),
                          borderRadius: BorderRadius.circular(4),
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
        if (rect == null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              'No line box from OCR for this capture (plain-text fallback). '
              'Keep text inside the green guide on the preview when scanning.',
              style: Theme.of(context).textTheme.bodySmall,
            ),
          ),
      ],
    );
  }
}
