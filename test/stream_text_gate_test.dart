import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/stream_text_gate.dart';

final AutoCaptureConfig _cfg = AutoCaptureConfig.defaults();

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

void main() {
  group('StreamTextGate', () {
    test('defaults leave center gate off', () {
      expect(_cfg.center.enabled, isFalse);
    });

    test('passesAll accepts centered Latin text (large bbox)', () {
      final recognized = RecognizedText(
        text: 'Organic Tomato Sauce NET WT',
        blocks: [
          _block(
            [_line(const Rect.fromLTWH(40, 80, 320, 320))],
            'Organic Tomato Sauce NET WT',
          ),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          config: _cfg,
        ),
        isTrue,
      );
    });

    test('passesAll accepts centered Latin when union ≥ configured %', () {
      final recognized = RecognizedText(
        text: 'Hi',
        blocks: [
          _block(
            [_line(const Rect.fromLTWH(122, 122, 156, 154), 'Hi')],
            'Hi',
          ),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          config: _cfg,
        ),
        isTrue,
      );
    });

    test('passesAll rejects union below configured % even if centered', () {
      final recognized = RecognizedText(
        text: 'Small',
        blocks: [
          _block(
            [_line(const Rect.fromLTWH(150, 180, 100, 40), 'Small')],
            'Small',
          ),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          config: _cfg,
        ),
        isFalse,
      );
    });

    test('passesAll accepts shifted Latin when union≥15% and center off', () {
      final recognized = RecognizedText(
        text: 'Shifted label block text',
        blocks: [
          _block(
            [_line(const Rect.fromLTWH(10, 60, 340, 300))],
            'Shifted label block text',
          ),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          config: _cfg,
        ),
        isTrue,
      );
    });

    test('passesCoverageAndCenter rejects when horizontal center stricter (enforceCenter on)', () {
      final recognized = RecognizedText(
        text: 'Shifted label block text',
        blocks: [
          _block(
            [_line(const Rect.fromLTWH(10, 60, 340, 300))],
            'Shifted label block text',
          ),
        ],
      );
      expect(
        StreamTextGate.passesCoverageAndCenter(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          enforceCenter: true,
          maxNormDeltaFromCenterX: 0.04,
        ),
        isFalse,
      );
      expect(
        StreamTextGate.passesCoverageAndCenter(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          enforceCenter: true,
          maxNormDeltaFromCenterX: 0.12,
        ),
        isTrue,
      );
    });

    test('passesAll rejects text without Latin letters', () {
      final recognized = RecognizedText(
        text: '12345',
        blocks: [
          _block(
            [_line(const Rect.fromLTWH(40, 80, 320, 320), '12345')],
            '12345',
          ),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 400,
          frameHeight: 400,
          config: _cfg,
        ),
        isFalse,
      );
    });

    test('hasEnglishLetters is true for mixed label', () {
      expect(StreamTextGate.hasEnglishLetters('12 OZ Sauce'), isTrue);
      expect(StreamTextGate.hasEnglishLetters(''), isFalse);
    });

    test('passesAll rejects zero-sized frame when geometry required', () {
      final recognized = RecognizedText(
        text: 'Hello World',
        blocks: [
          _block([_line(const Rect.fromLTWH(0, 0, 100, 100))], 'Hello World'),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 0,
          frameHeight: 400,
          config: _cfg,
        ),
        isFalse,
      );
    });

    test('passesAll with union disabled skips geometry', () {
      final cfg = _cfg.copyWith(
        union: const UnionGate(enabled: false, minCoverPercent: 15),
        center: CenterGate(
          enabled: false,
          maxDeltaNormX: _cfg.center.maxDeltaNormX,
          maxDeltaNormY: _cfg.center.maxDeltaNormY,
        ),
      );
      final recognized = RecognizedText(
        text: 'Hello World',
        blocks: [
          _block([_line(const Rect.fromLTWH(0, 0, 100, 100))], 'Hello World'),
        ],
      );
      expect(
        StreamTextGate.passesAll(
          recognized: recognized,
          frameWidth: 0,
          frameHeight: 400,
          config: cfg,
        ),
        isTrue,
      );
    });
  });
}
