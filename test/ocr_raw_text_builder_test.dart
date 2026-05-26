import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:label_scanner/services/ocr_raw_text_builder.dart';

void main() {
  test('returns short text as-is (no repetition)', () {
    final recognized = RecognizedText(
      text: 'MAN ENGAGE ON NO GAS',
      blocks: const [],
    );
    final result = OcrRawTextBuilder.build(recognized);
    expect(result, 'MAN ENGAGE ON NO GAS');
    expect(result.length, lessThanOrEqualTo(OcrRawTextBuilder.maxLength));
  });

  test('truncates text longer than 150 characters to exactly 150', () {
    final long = 'A' * 200;
    final recognized = RecognizedText(text: long, blocks: const []);
    final result = OcrRawTextBuilder.build(recognized);
    expect(result.length, OcrRawTextBuilder.maxLength);
    expect(result, 'A' * OcrRawTextBuilder.maxLength);
  });

  test('text at exactly 150 characters is returned unchanged', () {
    final exact = 'B' * 150;
    final recognized = RecognizedText(text: exact, blocks: const []);
    expect(OcrRawTextBuilder.build(recognized), exact);
  });

  test('fallback stitches lines in reading order when recognized.text is empty', () {
    final recognized = RecognizedText(
      text: '',
      blocks: [
        TextBlock(
          text: 'Cola',
          lines: [
            TextLine(
              text: 'Cola Classic 330ml',
              elements: const [],
              boundingBox: const Rect.fromLTWH(10, 20, 200, 40),
              recognizedLanguages: const [],
              cornerPoints: const [],
              confidence: null,
              angle: null,
            ),
            TextLine(
              text: 'The Coca-Cola Company',
              elements: const [],
              boundingBox: const Rect.fromLTWH(10, 80, 220, 40),
              recognizedLanguages: const [],
              cornerPoints: const [],
              confidence: null,
              angle: null,
            ),
          ],
          boundingBox: const Rect.fromLTWH(10, 20, 220, 100),
          recognizedLanguages: const [],
          cornerPoints: const [],
        ),
      ],
    );
    final result = OcrRawTextBuilder.build(recognized);
    expect(result, contains('Cola Classic 330ml'));
    expect(result, contains('The Coca-Cola Company'));
    expect(result.length, lessThanOrEqualTo(OcrRawTextBuilder.maxLength));
  });
}
