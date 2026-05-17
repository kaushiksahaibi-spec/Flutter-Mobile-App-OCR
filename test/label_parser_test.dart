import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/services/label_parser.dart';

void main() {
  group('LabelParser.parseLines', () {
    const imageH = 1000.0;

    test('extracts size with NET WT and product from layout', () {
      final f = LabelParser.parseLines(
        const [
          ParsedOcrLine(text: 'Organic Tomato Sauce', centerY: 200, area: 50000),
          ParsedOcrLine(text: 'Distributed by Acme Foods Inc.', centerY: 800, area: 25000),
          ParsedOcrLine(text: 'NET WT 14 OZ (396g)', centerY: 600, area: 10000),
        ],
        imageHeight: imageH,
      );
      expect(f.sizeOnLabel, contains('14 OZ'));
      expect(f.companyName, contains('Acme Foods'));
      expect(f.productName, contains('Tomato Sauce'));
    });

    test('extracts fluid oz without NET prefix line', () {
      final f = LabelParser.parseLines(
        const [
          ParsedOcrLine(text: 'Sparkling Water', centerY: 180, area: 40000),
          ParsedOcrLine(text: '16.9 FL OZ', centerY: 700, area: 8000),
        ],
        imageHeight: imageH,
      );
      expect(f.sizeOnLabel, contains('FL OZ'));
      expect(f.productName, 'Sparkling Water');
    });

    test('prefers LLC line as company', () {
      final f = LabelParser.parseLines(
        const [
          ParsedOcrLine(text: 'Energy Bar', centerY: 220, area: 35000),
          ParsedOcrLine(text: 'CrunchCo LLC', centerY: 780, area: 20000),
        ],
        imageHeight: imageH,
      );
      expect(f.companyName, 'CrunchCo LLC');
      expect(f.productName, 'Energy Bar');
    });

    test('product line that also contains size is not fully excluded', () {
      final f = LabelParser.parseLines(
        const [
          ParsedOcrLine(text: 'Wild Honey 12 OZ', centerY: 300, area: 45000),
        ],
        imageHeight: imageH,
      );
      expect(f.sizeOnLabel, contains('OZ'));
      expect(f.productName, contains('Honey'));
    });

    test('empty lines yield empty fields', () {
      final f = LabelParser.parseLines([], imageHeight: imageH);
      expect(f.hasAny, isFalse);
    });

    test('filters very short noise', () {
      final f = LabelParser.parseLines(
        const [
          ParsedOcrLine(text: 'OK', centerY: 100, area: 100),
        ],
        imageHeight: imageH,
      );
      expect(f.hasAny, isFalse);
    });
  });
}
