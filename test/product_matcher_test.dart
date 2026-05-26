import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/models/product_record.dart';
import 'package:label_scanner/services/embedding/bag_of_words_embedder.dart';
import 'package:label_scanner/services/product_match_service.dart';
import 'package:label_scanner/services/product_matcher.dart';
import 'package:label_scanner/services/ocr_raw_text_builder.dart';

void main() {
  final catalog = [
    const ProductRecord(
      id: 1,
      productName: 'Classmate Notebook A4',
      companyName: 'ITC',
      quantity: '180 pages',
      searchText: 'Classmate Notebook A4 ITC 180 pages',
    ),
    const ProductRecord(
      id: 2,
      productName: 'Reynolds 045 Ball Pen',
      companyName: 'Reynolds',
      quantity: '10 pens pack',
      searchText: 'Reynolds 045 Ball Pen Reynolds 10 pens pack',
    ),
  ];

  group('ProductMatcher', () {
    test('ranks Reynolds OCR text to Reynolds pen', () async {
      final embedder = BagOfWordsEmbedder(dimensions: 64);
      await embedder.ensureReady();
      final withVectors = <ProductRecord>[];
      for (final p in catalog) {
        withVectors.add(
          ProductRecord(
            id: p.id,
            productName: p.productName,
            companyName: p.companyName,
            quantity: p.quantity,
            searchText: p.searchText,
            embedding: await embedder.embed(p.searchText),
          ),
        );
      }
      final queryVector = await embedder.embed(
        'Reynolds 045 ball pen 10 pens pack writing instrument',
      );
      const matcher = ProductMatcher(minAcceptScore: 0.2);
      final match = matcher.rankBest(
        ocrText: 'Reynolds 045 ball pen 10 pens pack writing instrument',
        catalog: withVectors,
        queryEmbedding: queryVector,
      );
      expect(match, isNotNull);
      expect(match!.productName, contains('Reynolds'));
      expect(match.companyName, 'Reynolds');
      expect(match.quantity, '10 pens pack');
    });
  });

  group('InMemoryProductMatchService', () {
    test('returns structured JSON fields', () async {
      final service = InMemoryProductMatchService(catalog: List.of(catalog));
      final match = await service.findBestMatch(
        'Classmate Notebook A4 ITC stationery 180 pages ruled',
      );
      expect(match, isNotNull);
      expect(match!.toStructuredMap()['product_name'], contains('Classmate'));
      expect(match.toStructuredMap()['company_name'], 'ITC');
      expect(match.toStructuredMap()['quantity'], '180 pages');
    });
  });

  group('OcrRawTextBuilder — capture-fallback behaviour', () {
    test('returns empty string when recognized.text is blank and no blocks', () {
      // Simulates the blank-frame case that triggered the bug.
      // We check the builder returns "" so the caller knows to use fallback.
      final result = OcrRawTextBuilder.buildFromParts('', []);
      expect(result, isEmpty);
    });

    test('returns text trimmed and within 150 chars', () {
      const input = 'Reynolds 045 Ball Pen India Ink 10 pack';
      final result = OcrRawTextBuilder.buildFromParts(input, []);
      expect(result, equals(input));
      expect(result.length, lessThanOrEqualTo(150));
    });

    test('truncates text longer than 150 chars', () {
      final long = 'A' * 200;
      final result = OcrRawTextBuilder.buildFromParts(long, []);
      expect(result.length, equals(150));
    });

    test('empty OCR text triggers fallback path, rankBest still works', () async {
      // Mimics: still-capture returns "", fallback uses last stream OCR text.
      const fallbackText = 'Reynolds 045 ball pen 10 pens pack';
      final embedder = BagOfWordsEmbedder(dimensions: 64);
      await embedder.ensureReady();
      final withVectors = <ProductRecord>[];
      for (final p in catalog) {
        withVectors.add(ProductRecord(
          id: p.id,
          productName: p.productName,
          companyName: p.companyName,
          quantity: p.quantity,
          searchText: p.searchText,
          embedding: await embedder.embed(p.searchText),
        ));
      }
      final queryVector = await embedder.embed(fallbackText);
      const matcher = ProductMatcher(minAcceptScore: 0.2);

      // Still-capture OCR is empty — resolve to fallback text.
      final effectiveText = OcrRawTextBuilder.buildFromParts('', []).isEmpty
          ? fallbackText
          : OcrRawTextBuilder.buildFromParts('', []);

      final match = matcher.rankBest(
        ocrText: effectiveText,
        catalog: withVectors,
        queryEmbedding: queryVector,
      );
      expect(match, isNotNull);
      expect(match!.productName, contains('Reynolds'));
    });
  });
}
