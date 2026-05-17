import 'dart:math';

import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'package:label_scanner/services/auto_capture_config.dart';

/// Rules for allowing auto-capture based on live OCR geometry + Latin script cues.
class StreamTextGate {
  StreamTextGate._();

  static final RegExp _latinRun = RegExp(r'[A-Za-z]{2,}');

  /// At least one Latin letter sequence (reduces firing on pure symbols / faces).
  static bool hasEnglishLetters(String text) => _latinRun.hasMatch(text);

  /// Geometry of OCR union for logging / gating.
  static StreamTextUnionMetrics unionMetrics({
    required RecognizedText recognized,
    required int frameWidth,
    required int frameHeight,
  }) {
    if (frameWidth <= 0 || frameHeight <= 0) {
      return const StreamTextUnionMetrics.none();
    }

    var minL = double.infinity;
    var minT = double.infinity;
    var maxR = -double.infinity;
    var maxB = -double.infinity;
    var found = false;

    void consider(Rect r) {
      if (r.width < 2 || r.height < 2) {
        return;
      }
      found = true;
      minL = min(minL, r.left);
      minT = min(minT, r.top);
      maxR = max(maxR, r.right);
      maxB = max(maxB, r.bottom);
    }

    for (final block in recognized.blocks) {
      if (block.lines.isNotEmpty) {
        for (final line in block.lines) {
          consider(line.boundingBox);
        }
      } else if (block.text.trim().isNotEmpty) {
        consider(block.boundingBox);
      }
    }

    if (!found) {
      return const StreamTextUnionMetrics.none();
    }

    final unionW = maxR - minL;
    final unionH = maxB - minT;
    if (unionW <= 0 || unionH <= 0) {
      return const StreamTextUnionMetrics.none();
    }

    final frameArea = frameWidth * frameHeight;
    final unionArea = unionW * unionH;
    final cx = (minL + maxR) / 2;
    final cy = (minT + maxB) / 2;

    return StreamTextUnionMetrics(
      found: true,
      unionAreaFraction: unionArea / frameArea,
      normCenterX: cx / frameWidth,
      normCenterY: cy / frameHeight,
    );
  }

  /// Lower-level helper for tests; prefer [passesAll] with [AutoCaptureConfig] in production.
  static bool passesCoverageAndCenter({
    required RecognizedText recognized,
    required int frameWidth,
    required int frameHeight,
    double minCoverFraction = 0.15,
    double maxNormDeltaFromCenterX = 0.30,
    double maxNormDeltaFromCenterY = 0.34,
    bool enforceCenter = false,
  }) {
    if (frameWidth <= 0 || frameHeight <= 0) {
      return false;
    }

    final g = unionMetrics(
      recognized: recognized,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
    );
    if (!g.found) {
      return false;
    }
    if (g.unionAreaFraction < minCoverFraction) {
      return false;
    }

    if (enforceCenter) {
      if ((g.normCenterX - 0.5).abs() > maxNormDeltaFromCenterX) {
        return false;
      }
      if ((g.normCenterY - 0.5).abs() > maxNormDeltaFromCenterY) {
        return false;
      }
    }

    return true;
  }

  /// English + optional union/center gates per [config].
  static bool passesAll({
    required RecognizedText recognized,
    required int frameWidth,
    required int frameHeight,
    required AutoCaptureConfig config,
  }) {
    final t = recognized.text.trim();

    if (config.english.enabled) {
      if (t.length < config.english.minTrimmedLength) {
        return false;
      }
      if (config.english.requireLatinLetters && !hasEnglishLetters(t)) {
        return false;
      }
    }

    final geometryNeeded = config.union.enabled || config.center.enabled;
    if (!geometryNeeded) {
      return true;
    }

    if (frameWidth <= 0 || frameHeight <= 0) {
      return false;
    }

    final g = unionMetrics(
      recognized: recognized,
      frameWidth: frameWidth,
      frameHeight: frameHeight,
    );
    if (!g.found) {
      return false;
    }

    if (config.union.enabled &&
        g.unionAreaFraction < config.unionMinCoverFraction) {
      return false;
    }

    if (config.center.enabled) {
      if ((g.normCenterX - 0.5).abs() > config.center.maxDeltaNormX) {
        return false;
      }
      if ((g.normCenterY - 0.5).abs() > config.center.maxDeltaNormY) {
        return false;
      }
    }

    return true;
  }
}

class StreamTextUnionMetrics {
  const StreamTextUnionMetrics({
    required this.found,
    required this.unionAreaFraction,
    required this.normCenterX,
    required this.normCenterY,
  });

  const StreamTextUnionMetrics.none()
      : found = false,
        unionAreaFraction = 0,
        normCenterX = 0,
        normCenterY = 0;

  final bool found;
  final double unionAreaFraction;
  final double normCenterX;
  final double normCenterY;
}
