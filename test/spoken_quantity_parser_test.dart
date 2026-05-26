import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/services/spoken_quantity_parser.dart';

void main() {
  group('SpokenQuantityParser', () {
    test('converts single word numbers to digits', () {
      expect(SpokenQuantityParser.toNumericOnly('two'), '2');
      expect(SpokenQuantityParser.toNumericOnly('Five'), '5');
      expect(SpokenQuantityParser.toNumericOnly('ten'), '10');
    });

    test('converts compound word numbers', () {
      expect(SpokenQuantityParser.toNumericOnly('twenty five'), '25');
      expect(SpokenQuantityParser.toNumericOnly('one hundred'), '100');
    });

    test('strips units and keeps numeric value', () {
      expect(SpokenQuantityParser.toNumericOnly('five kg'), '5');
      expect(SpokenQuantityParser.toNumericOnly('2 pc'), '2');
    });

    test('keeps digit input as-is', () {
      expect(SpokenQuantityParser.toNumericOnly('12'), '12');
      expect(SpokenQuantityParser.toNumericOnly('quantity 7'), '7');
    });

    test('returns empty for non-numeric speech', () {
      expect(SpokenQuantityParser.toNumericOnly('hello'), '');
      expect(SpokenQuantityParser.toNumericOnly(''), '');
    });
  });
}
