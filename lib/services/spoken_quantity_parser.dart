/// Converts speech-to-text quantity phrases into numeric-only strings.
class SpokenQuantityParser {
  static const _unitWords = {
    'kg',
    'kilogram',
    'kilograms',
    'kilo',
    'gram',
    'grams',
    'g',
    'pc',
    'pcs',
    'piece',
    'pieces',
    'unit',
    'units',
    'ltr',
    'liter',
    'litre',
    'liters',
    'litres',
    'ml',
    'pack',
    'box',
    'dozen',
  };

  static const _wordValues = <String, int>{
    'zero': 0,
    'oh': 0,
    'one': 1,
    'two': 2,
    'three': 3,
    'four': 4,
    'five': 5,
    'six': 6,
    'seven': 7,
    'eight': 8,
    'nine': 9,
    'ten': 10,
    'eleven': 11,
    'twelve': 12,
    'thirteen': 13,
    'fourteen': 14,
    'fifteen': 15,
    'sixteen': 16,
    'seventeen': 17,
    'eighteen': 18,
    'nineteen': 19,
    'twenty': 20,
    'thirty': 30,
    'forty': 40,
    'fifty': 50,
    'sixty': 60,
    'seventy': 70,
    'eighty': 80,
    'ninety': 90,
    'hundred': 100,
    'thousand': 1000,
  };

  /// Returns digits only, e.g. `"two"` → `"2"`, `"five kg"` → `"5"`.
  static String toNumericOnly(String spoken) {
    final trimmed = spoken.trim();
    if (trimmed.isEmpty) return '';

    final digitMatch = RegExp(r'(\d+(?:\.\d+)?)').firstMatch(trimmed);
    if (digitMatch != null) {
      return digitMatch.group(1)!;
    }

    final parsed = _parseEnglishNumber(trimmed);
    if (parsed == null) return '';

    if (parsed == parsed.roundToDouble()) {
      return parsed.round().toString();
    }
    return parsed.toString();
  }

  static double? _parseEnglishNumber(String text) {
    final tokens = _tokenize(text);
    if (tokens.isEmpty) return null;

    var total = 0;
    var current = 0;
    var sawNumber = false;

    for (final token in tokens) {
      final value = _wordValues[token];
      if (value == null) continue;

      sawNumber = true;
      if (value == 100) {
        current = (current == 0 ? 1 : current) * 100;
      } else if (value == 1000) {
        current = (current == 0 ? 1 : current) * 1000;
        total += current;
        current = 0;
      } else {
        current += value;
      }
    }

    total += current;
    if (!sawNumber) return null;
    return total.toDouble();
  }

  static List<String> _tokenize(String text) {
    final lower = text.toLowerCase();
    final withoutUnits = lower.replaceAll(
      RegExp('\\b(${_unitWords.join('|')})\\b', caseSensitive: false),
      ' ',
    );
    return withoutUnits
        .replaceAll(RegExp(r'[^a-z\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((token) => token.isNotEmpty && token != 'a' && token != 'and')
        .toList(growable: false);
  }
}
