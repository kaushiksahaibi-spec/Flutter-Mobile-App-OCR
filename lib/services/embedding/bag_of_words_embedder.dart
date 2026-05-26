import 'dart:math';

import 'package:label_scanner/services/embedding/text_embedder.dart';

/// Deterministic fallback / unit-test embedder (no ONNX).
class BagOfWordsEmbedder implements TextEmbedder {
  BagOfWordsEmbedder({this.dimensions = 128});

  final int dimensions;
  bool _ready = false;

  @override
  bool get isReady => _ready;

  @override
  Future<void> ensureReady() async {
    _ready = true;
  }

  @override
  Future<List<double>> embed(String text) async {
    final tokens = _tokenize(text);
    final vec = List<double>.filled(dimensions, 0);
    if (tokens.isEmpty) {
      return vec;
    }
    for (final token in tokens) {
      final h = token.hashCode.abs() % dimensions;
      vec[h] += 1.0;
    }
    return l2Normalize(vec);
  }

  static List<String> _tokenize(String text) {
    return text
        .toLowerCase()
        .replaceAll(RegExp(r'[^a-z0-9\s]'), ' ')
        .split(RegExp(r'\s+'))
        .where((t) => t.length >= 2)
        .toList();
  }

  static List<double> l2Normalize(List<double> v) {
    var sumSq = 0.0;
    for (final x in v) {
      sumSq += x * x;
    }
    if (sumSq <= 1e-12) {
      return v;
    }
    final inv = 1.0 / sqrt(sumSq);
    return [for (final x in v) x * inv];
  }
}
