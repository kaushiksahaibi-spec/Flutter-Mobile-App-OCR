import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/services/spoken_product_speech_parser.dart';

void main() {
  group('SpokenProductSpeechParser', () {
    test('splits trailing word quantity from product name', () {
      final result = SpokenProductSpeechParser.split('faber castell eraser two');
      expect(result.productText, 'faber castell eraser');
      expect(result.quantity, '2');
    });

    test('splits trailing digit quantity from product name', () {
      final result = SpokenProductSpeechParser.split('JK copier paper 5');
      expect(result.productText, 'JK copier paper');
      expect(result.quantity, '5');
    });

    test('handles quantity with unit words', () {
      final result = SpokenProductSpeechParser.split('stamp pad five kg');
      expect(result.productText, 'stamp pad');
      expect(result.quantity, '5');
    });

    test('returns full text when no quantity detected', () {
      final result = SpokenProductSpeechParser.split('faber castell eraser');
      expect(result.productText, 'faber castell eraser');
      expect(result.quantity, '');
    });
  });
}
