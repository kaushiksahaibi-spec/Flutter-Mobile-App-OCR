import 'dart:math';

import 'package:flutter/foundation.dart';

import 'package:label_scanner/models/product_match_result.dart';
import 'package:label_scanner/models/product_record.dart';
import 'package:rapidfuzz/rapidfuzz.dart';

/// Hybrid ranker: RapidFuzz string scores + cosine vector similarity + weighted fusion.
class ProductMatcher {
  const ProductMatcher({
    this.weightFuzzyProduct = 0.28,
    this.weightFuzzyCompany = 0.18,
    this.weightFuzzyQuantity = 0.09,
    this.weightFuzzySearch = 0.15,
    this.weightVector = 0.30,
    this.minAcceptScore = 0.38,
  });

  static const _logPrefix = '[Confidance Label%]-';
  final double weightFuzzyProduct;
  final double weightFuzzyCompany;
  final double weightFuzzyQuantity;
  final double weightFuzzySearch;
  final double weightVector;
  final double minAcceptScore;

  ProductMatchResult? rankBest({
    required String ocrText,
    required List<ProductRecord> catalog,
    required List<double>? queryEmbedding,
  }) {
    final query = ocrText.trim();
    if (query.isEmpty) {
      debugPrint('[Confidance Label%]- OCR text is empty, skipping match.');
      return null;
    }
    if (catalog.isEmpty) {
      debugPrint('[Confidance Label%]- SQLite catalog is empty, skipping match.');
      return null;
    }

    ProductRecord? bestProduct;
    var bestScore = -1.0;
    final scored = <_ScoredProduct>[];

    for (final product in catalog) {
      final breakdown = _scoreBreakdown(query, product, queryEmbedding);
      scored.add(_ScoredProduct(product: product, breakdown: breakdown));
      if (breakdown.totalScore > bestScore) {
        bestScore = breakdown.totalScore;
        bestProduct = product;
      }
    }

    _logConfidenceScores(
      ocrText: query,
      scored: scored,
    );

    if (bestProduct == null || bestScore < minAcceptScore) {
      return null;
    }

    return ProductMatchResult(
      productId: bestProduct.id,
      productName: bestProduct.productName,
      companyName: bestProduct.companyName,
      quantity: bestProduct.quantity ?? '',
      score: bestScore,
    );
  }

  /// Returns all products whose combined score is >= [confidenceThreshold],
  /// sorted descending by score.  A threshold of 0.90 means 90 % of the
  /// maximum possible weighted sum (1.0).
  List<ProductMatchResult> rankAllAboveThreshold({
    required String ocrText,
    required List<ProductRecord> catalog,
    required List<double>? queryEmbedding,
    double confidenceThreshold = 0.90,
  }) {
    final query = ocrText.trim();
    if (query.isEmpty) {
      debugPrint('[Confidance Label%]- OCR text is empty, skipping match.');
      return const [];
    }
    if (catalog.isEmpty) {
      debugPrint('[Confidance Label%]- SQLite catalog is empty, skipping match.');
      return const [];
    }

    final results = <ProductMatchResult>[];
    final scored = <_ScoredProduct>[];

    for (final product in catalog) {
      final breakdown = _scoreBreakdown(query, product, queryEmbedding);
      scored.add(_ScoredProduct(product: product, breakdown: breakdown));
      if (breakdown.totalScore >= confidenceThreshold) {
        results.add(ProductMatchResult(
          productId: product.id,
          productName: product.productName,
          companyName: product.companyName,
          quantity: product.quantity ?? '',
          score: breakdown.totalScore,
        ));
      }
    }

    _logConfidenceScores(
      ocrText: query,
      scored: scored,
      confidenceThreshold: confidenceThreshold,
    );

    results.sort((a, b) => b.score.compareTo(a.score));
    return results;
  }

  _ScoreBreakdown _scoreBreakdown(
    String query,
    ProductRecord product,
    List<double>? queryEmbedding,
  ) {
    final fuzzy = _fuzzyComponent(query, product);
    final vectorDetails = _vectorDetails(queryEmbedding, product.embedding);
    return _ScoreBreakdown(
      fuzzyScore: fuzzy,
      vectorWeightedScore: vectorDetails.weighted,
      vectorSimilarity: vectorDetails.cosineNormalized,
      totalScore: fuzzy + vectorDetails.weighted,
    );
  }

  void _logConfidenceScores({
    required String ocrText,
    required List<_ScoredProduct> scored,
    double? confidenceThreshold,
  }) {
    if (scored.isEmpty) {
      debugPrint('$_logPrefix No catalog products to score.');
      return;
    }

    final preview =
        ocrText.length <= 120 ? ocrText : '${ocrText.substring(0, 120)}…';
    debugPrint(
        '$_logPrefix OCR text (${ocrText.length} chars): "$preview"');

    final sorted = List<_ScoredProduct>.of(scored)
      ..sort(
          (a, b) => b.breakdown.totalScore.compareTo(a.breakdown.totalScore));

    final threshLabel = confidenceThreshold != null
        ? ' (threshold=${(confidenceThreshold * 100).toStringAsFixed(0)}%)'
        : '';
    debugPrint(
        '$_logPrefix Ranking ${sorted.length} products$threshLabel:');

    for (var i = 0; i < sorted.length; i++) {
      final item = sorted[i];
      final rankPct = (item.breakdown.totalScore * 100).toStringAsFixed(2);
      final vectorPct =
          (item.breakdown.vectorSimilarity * 100).toStringAsFixed(2);
      final fuzzyPct = (item.breakdown.fuzzyScore * 100).toStringAsFixed(2);
      final vectorWeightedPct =
          (item.breakdown.vectorWeightedScore * 100).toStringAsFixed(2);
      final passStr = confidenceThreshold == null
          ? ''
          : '  pass=${item.breakdown.totalScore >= confidenceThreshold ? 'YES ✓' : 'no'}';

      debugPrint(
        '$_logPrefix [${i + 1}] '
        'weighted_rank=$rankPct%  '
        'vector_sim=$vectorPct%  '
        'vector_weighted=$vectorWeightedPct%  '
        'fuzzy=$fuzzyPct%  '
        '| "${item.product.productName}" '
        '(${item.product.companyName})'
        '$passStr',
      );
    }
    debugPrint('$_logPrefix ─────────────────────────────────────');
  }

  double _fuzzyComponent(String query, ProductRecord product) {
    final productScore = _normFuzzy(partialRatio(query, product.productName));
    final companyScore = _normFuzzy(partialRatio(query, product.companyName));
    final searchScore = _normFuzzy(weightedRatio(query, product.searchText));

    var quantityScore = 0.0;
    final qty = product.quantity;
    if (qty != null && qty.isNotEmpty) {
      quantityScore = _normFuzzy(partialRatio(query, qty));
    }

    return weightFuzzyProduct * productScore +
        weightFuzzyCompany * companyScore +
        weightFuzzyQuantity * quantityScore +
        weightFuzzySearch * searchScore;
  }

  ({double weighted, double cosineNormalized}) _vectorDetails(
    List<double>? queryEmbedding,
    List<double>? docEmbedding,
  ) {
    if (queryEmbedding == null ||
        docEmbedding == null ||
        queryEmbedding.isEmpty ||
        docEmbedding.isEmpty) {
      return (weighted: 0.0, cosineNormalized: 0.0);
    }
    final sim = _cosineSimilarity(queryEmbedding, docEmbedding);
    // Map [-1,1] to [0,1] for fusion with fuzzy scores in [0,1].
    final normalized = ((sim + 1.0) / 2.0).clamp(0.0, 1.0);
    return (weighted: weightVector * normalized, cosineNormalized: normalized);
  }

  static double _normFuzzy(double rapidfuzzScore) {
    if (rapidfuzzScore.isNaN) {
      return 0;
    }
    return (rapidfuzzScore / 100.0).clamp(0.0, 1.0);
  }

  static double _cosineSimilarity(List<double> a, List<double> b) {
    final n = min(a.length, b.length);
    if (n == 0) {
      return 0;
    }
    var dot = 0.0;
    var normA = 0.0;
    var normB = 0.0;
    for (var i = 0; i < n; i++) {
      dot += a[i] * b[i];
      normA += a[i] * a[i];
      normB += b[i] * b[i];
    }
    if (normA <= 1e-12 || normB <= 1e-12) {
      return 0;
    }
    return dot / (sqrt(normA) * sqrt(normB));
  }
}

class _ScoreBreakdown {
  const _ScoreBreakdown({
    required this.fuzzyScore,
    required this.vectorWeightedScore,
    required this.vectorSimilarity,
    required this.totalScore,
  });

  final double fuzzyScore;
  final double vectorWeightedScore;
  final double vectorSimilarity;
  final double totalScore;
}

class _ScoredProduct {
  const _ScoredProduct({
    required this.product,
    required this.breakdown,
  });

  final ProductRecord product;
  final _ScoreBreakdown breakdown;
}
