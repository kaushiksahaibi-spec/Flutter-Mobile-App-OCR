import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Builds display / match text from ML Kit OCR output.
///
/// Rules:
///   - If the extracted text is ≤ 150 characters → return it as-is.
///   - If the extracted text is > 150 characters → truncate to first 150 characters.
///   - Text is NEVER repeated or padded.
class OcrRawTextBuilder {
  OcrRawTextBuilder._();

  static const int maxLength = 150;

  /// Primary entry point: builds from a [RecognizedText] object.
  static String build(RecognizedText recognized) {
    final lineEntries = <OcrLineEntry>[];
    for (final block in recognized.blocks) {
      if (block.lines.isEmpty) {
        final t = block.text.trim();
        if (t.isNotEmpty) {
          lineEntries.add(OcrLineEntry(
              text: t,
              top: block.boundingBox.top,
              left: block.boundingBox.left));
        }
        continue;
      }
      for (final line in block.lines) {
        final t = line.text.trim();
        if (t.isNotEmpty) {
          lineEntries.add(OcrLineEntry(
              text: t,
              top: line.boundingBox.top,
              left: line.boundingBox.left));
        }
      }
    }
    return buildFromParts(recognized.text.trim(), lineEntries);
  }

  /// Testable core: accepts raw text and pre-parsed line entries.
  /// Pass an empty [lines] list to use only [rawText].
  static String buildFromParts(String rawText, List<OcrLineEntry> lines) {
    final base = rawText.trim();

    if (base.length >= maxLength) {
      return base.substring(0, maxLength);
    }

    if (base.isNotEmpty) {
      return base;
    }

    // Fallback: stitch lines in reading order when rawText is empty.
    if (lines.isEmpty) return '';

    final sorted = List<OcrLineEntry>.of(lines)
      ..sort((a, b) {
        final dy = a.top.compareTo(b.top);
        return dy != 0 ? dy : a.left.compareTo(b.left);
      });

    final buffer = StringBuffer();
    for (final entry in sorted) {
      if (buffer.isNotEmpty) buffer.write(' ');
      buffer.write(entry.text);
      if (buffer.length >= maxLength) break;
    }

    final result = buffer.toString().trim();
    return result.length <= maxLength ? result : result.substring(0, maxLength);
  }
}

class OcrLineEntry {
  const OcrLineEntry({
    required this.text,
    required this.top,
    required this.left,
  });

  final String text;
  final double top;
  final double left;
}
