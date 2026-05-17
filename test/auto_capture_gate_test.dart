import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/auto_capture_gate.dart';

TextLine _line(Rect box, [String text = 'Hello']) {
  return TextLine(
    text: text,
    elements: const [],
    boundingBox: box,
    recognizedLanguages: const [],
    cornerPoints: const [],
    confidence: null,
    angle: null,
  );
}

TextBlock _block(List<TextLine> lines, String text) {
  return TextBlock(
    text: text,
    lines: lines,
    boundingBox: lines.isEmpty ? Rect.zero : lines.first.boundingBox,
    recognizedLanguages: const [],
    cornerPoints: const [],
  );
}

RecognizedText _largeCenteredLabel() {
  return RecognizedText(
    text: 'Organic Tomato Sauce NET WT',
    blocks: [
      _block(
        [_line(const Rect.fromLTWH(40, 80, 320, 320))],
        'Organic Tomato Sauce NET WT',
      ),
    ],
  );
}

void main() {
  group('autoCaptureLiveTextGateOk', () {
    final t0 = DateTime.utc(2026, 1, 1, 12);
    final cfg = AutoCaptureConfig.defaults();

    test('false when recognized is null', () {
      expect(
        autoCaptureLiveTextGateOk(
          recognized: null,
          recognizedAt: t0,
          now: t0.add(const Duration(milliseconds: 100)),
          frameWidth: 400,
          frameHeight: 400,
          config: cfg,
        ),
        isFalse,
      );
    });

    test('false when timestamp is null', () {
      expect(
        autoCaptureLiveTextGateOk(
          recognized: _largeCenteredLabel(),
          recognizedAt: null,
          now: t0,
          frameWidth: 400,
          frameHeight: 400,
          config: cfg,
        ),
        isFalse,
      );
    });

    test('false when OCR result is stale vs maxAgeMs', () {
      final r = _largeCenteredLabel();
      expect(
        autoCaptureLiveTextGateOk(
          recognized: r,
          recognizedAt: t0,
          now: t0.add(const Duration(milliseconds: 3100)),
          frameWidth: 400,
          frameHeight: 400,
          config: cfg,
        ),
        isFalse,
      );
    });

    test('true when fresh and passes StreamTextGate.passesAll', () {
      final r = _largeCenteredLabel();
      expect(
        autoCaptureLiveTextGateOk(
          recognized: r,
          recognizedAt: t0,
          now: t0.add(const Duration(milliseconds: 500)),
          frameWidth: 400,
          frameHeight: 400,
          config: cfg,
        ),
        isTrue,
      );
    });

    test('ocrFresh disabled skips staleness', () {
      final relaxed = cfg.copyWith(
        ocrFresh: const OcrFreshGate(enabled: false, maxAgeMs: 3000),
      );
      final r = _largeCenteredLabel();
      expect(
        autoCaptureLiveTextGateOk(
          recognized: r,
          recognizedAt: t0,
          now: t0.add(const Duration(days: 1)),
          frameWidth: 400,
          frameHeight: 400,
          config: relaxed,
        ),
        isTrue,
      );
    });
  });
}
