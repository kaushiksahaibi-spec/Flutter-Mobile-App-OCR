import 'dart:math';

import 'package:label_scanner/services/spoken_quantity_parser.dart';

/// Splits spoken product + quantity phrases for the Speak billing flow.
class SpokenProductSpeechParser {
  /// Example: `"faber castell eraser two"` → product + `"2"`.
  static ({String productText, String quantity}) split(String spoken) {
    final trimmed = spoken.trim();
    if (trimmed.isEmpty) {
      return (productText: '', quantity: '');
    }

    final digitTrail = RegExp(
      r'^(.*?\S)\s+(\d+(?:\.\d+)?)\s*$',
      caseSensitive: false,
    ).firstMatch(trimmed);
    if (digitTrail != null) {
      final product = digitTrail.group(1)!.trim();
      if (product.isNotEmpty) {
        return (
          productText: product,
          quantity: digitTrail.group(2)!,
        );
      }
    }

    final words = trimmed.split(RegExp(r'\s+'));
    final maxQtyLen = min(4, words.length - 1);
    for (var len = 1; len <= maxQtyLen; len++) {
      final qtyPhrase = words.sublist(words.length - len).join(' ');
      final numeric = SpokenQuantityParser.toNumericOnly(qtyPhrase);
      if (numeric.isEmpty) continue;

      final productWords = words.sublist(0, words.length - len);
      final product = productWords.join(' ').trim();
      if (product.isNotEmpty) {
        return (productText: product, quantity: numeric);
      }
      return (productText: '', quantity: numeric);
    }

    return (productText: trimmed, quantity: '');
  }
}
