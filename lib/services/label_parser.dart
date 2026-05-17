import 'dart:ui' show Rect;

/// Parsed label fields from OCR lines (English-oriented heuristics).
class LabelFields {
  const LabelFields({
    this.productName,
    this.companyName,
    this.sizeOnLabel,
    this.productBoundingBox,
  });

  final String? productName;
  final String? companyName;
  final String? sizeOnLabel;

  /// Image-space bounds for the OCR line chosen as [productName], when available.
  final Rect? productBoundingBox;

  bool get hasAny =>
      (productName != null && productName!.isNotEmpty) ||
      (companyName != null && companyName!.isNotEmpty) ||
      (sizeOnLabel != null && sizeOnLabel!.isNotEmpty);
}

/// One text line with geometry for heuristics (Y and area are in absolute image space).
class ParsedOcrLine {
  const ParsedOcrLine({
    required this.text,
    required this.centerY,
    required this.area,
    this.boundingBox,
  });

  final String text;
  final double centerY;
  final double area;

  /// Original OCR bounds in image pixels; omitted for synthetic/plain-text lines.
  final Rect? boundingBox;
}

class LabelParser {
  /// Public API for tests: pure Dart, no ML Kit types.
  static LabelFields parseLines(
    List<ParsedOcrLine> lines, {
    required double imageHeight,
  }) {
    final cleaned = lines
        .map((l) => ParsedOcrLine(
              text: l.text.trim(),
              centerY: l.centerY,
              area: l.area,
              boundingBox: l.boundingBox,
            ))
        .where((l) => l.text.length >= 2)
        .toList();

    if (cleaned.isEmpty) {
      return const LabelFields();
    }

    final maxArea = cleaned.map((l) => l.area).reduce((a, b) => a > b ? a : b);
    final norm = maxArea > 0 ? maxArea : 1.0;

    String? size = _firstSizeMatch(cleaned);
    final company = _pickCompany(cleaned, imageHeight);
    final picked = _pickProductWithBounds(
      cleaned,
      imageHeight,
      norm,
      excludedCompany: company,
      excludedSizePhrase: size,
    );

    return LabelFields(
      productName: picked.text,
      companyName: company,
      sizeOnLabel: size,
      productBoundingBox: picked.box,
    );
  }

  static String? _firstSizeMatch(List<ParsedOcrLine> lines) {
    for (final line in lines) {
      final m = _sizeRegex.firstMatch(line.text);
      if (m != null) {
        return m.group(0)!.trim();
      }
    }
    return null;
  }

  static final RegExp _sizeRegex = RegExp(
    r'(?:(?:NET\s*(?:WT|WEIGHT|WGT)|NET|VOLUME|VOL|CONTENTS|[Ee]\s*|SIZE)\s*[:\s]*)?'
    r'([\d.,]+\s*(?:/\s*[\d.,]+)?\s*(?:FL\.?\s*OZ|FOZ|OZ\.?|0Z\.?|[oO]\s*Z|ML|CL|L|LT|G|GRAMS?|GR|KG|LB\.?|LBS\.?|GAL|QT|PT|CT|COUNT|Pcs?|PC))\b',
    caseSensitive: false,
  );

  static final RegExp _companySuffix = RegExp(
    r'\b(INC\.?|LLC|LTD\.?|LIMITED|CORP\.?|CORPORATION|CO\.|COMPANY|GMBH|AG|PVT\.?|LLP|PLC)\b',
    caseSensitive: false,
  );

  static final RegExp _looksMostlyNumeric = RegExp(r'^[\d\s./,\-]+$');

  static String? _pickCompany(
    List<ParsedOcrLine> lines,
    double imageHeight,
  ) {
    ParsedOcrLine? bestLegal;
    for (final line in lines) {
      if (_companySuffix.hasMatch(line.text)) {
        if (bestLegal == null || line.area > bestLegal.area) {
          bestLegal = line;
        }
      }
    }
    if (bestLegal != null) {
      return bestLegal.text;
    }

    // Secondary: strong brand cues in lower half.
    ParsedOcrLine? lowerPick;
    final mid = imageHeight * 0.42;
    for (final line in lines) {
      if (line.centerY < mid) {
        continue;
      }
      if (_isLikelyNoise(line)) {
        continue;
      }
      if (_sizeRegex.hasMatch(line.text)) {
        continue;
      }
      if (line.text.length < 4 || line.text.length > 48) {
        continue;
      }
      if (lowerPick == null || line.area > lowerPick.area) {
        lowerPick = line;
      }
    }
    return lowerPick?.text;
  }

  /// Returns display text (size stripped when applicable) and the **source** line's box.
  static ({String? text, Rect? box}) _pickProductWithBounds(
    List<ParsedOcrLine> lines,
    double imageHeight,
    double areaNorm, {
    String? excludedCompany,
    String? excludedSizePhrase,
  }) {
    ParsedOcrLine? bestTextLine;
    ParsedOcrLine? bestSourceLine;
    var bestScore = -1.0;
    final topBand = imageHeight * 0.55;

    for (final line in lines) {
      final candidate = _lineForProductCandidate(line);
      if (candidate == null) {
        continue;
      }
      if (excludedCompany != null && line.text == excludedCompany) {
        continue;
      }
      if (excludedSizePhrase != null &&
          line.text.trim() == excludedSizePhrase.trim()) {
        continue;
      }
      if (_companySuffix.hasMatch(candidate.text) && candidate.text.length < 60) {
        continue;
      }

      final upperBoost = candidate.centerY <= topBand ? 1.35 : 1.0;
      final lenBoost =
          (candidate.text.length >= 4 && candidate.text.length <= 72) ? 1.1 : 1.0;
      final areaPart = candidate.area / areaNorm;
      final score = areaPart * upperBoost * lenBoost;

      if (score > bestScore) {
        bestScore = score;
        bestTextLine = candidate;
        bestSourceLine = line;
      }
    }

    return (text: bestTextLine?.text, box: bestSourceLine?.boundingBox);
  }

  /// Strips standalone size fragments so "Wild Honey 12 OZ" can score as product text.
  static ParsedOcrLine? _lineForProductCandidate(ParsedOcrLine line) {
    final raw = line.text.trim();
    if (!_sizeRegex.hasMatch(raw)) {
      return _isLikelyNoise(line) ? null : line;
    }

    var remainder = raw;
    for (final m in _sizeRegex.allMatches(raw)) {
      remainder = remainder.replaceFirst(m.group(0)!, ' ');
    }
    remainder = remainder.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (remainder.length < 3) {
      return null;
    }

    final trimmed = ParsedOcrLine(
      text: remainder,
      centerY: line.centerY,
      area: line.area,
      boundingBox: line.boundingBox,
    );
    return _isLikelyNoise(trimmed) ? null : trimmed;
  }

  static bool _isLikelyNoise(ParsedOcrLine line) {
    final t = line.text;
    if (t.length < 3) {
      return true;
    }
    if (_looksMostlyNumeric.hasMatch(t)) {
      return true;
    }
    if (RegExp(r'^\W+$').hasMatch(t)) {
      return true;
    }
    return false;
  }
}
