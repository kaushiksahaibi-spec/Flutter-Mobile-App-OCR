import 'package:label_scanner/models/product_match_result.dart';
import 'package:label_scanner/models/product_record.dart';
import 'package:label_scanner/services/embedding/bag_of_words_embedder.dart';
import 'package:label_scanner/services/embedding/minilm_text_embedder.dart';
import 'package:label_scanner/services/embedding/text_embedder.dart';
import 'package:label_scanner/services/product_database_service.dart';
import 'package:label_scanner/services/product_matcher.dart';

/// Orchestrates SQLite catalog load, embeddings, and hybrid matching.
class ProductMatchService {
  ProductMatchService({
    ProductDatabaseService? database,
    TextEmbedder? embedder,
    ProductMatcher? matcher,
  })  : _database = database ?? ProductDatabaseService.instance,
        _embedder = embedder ?? MiniLmTextEmbedder(),
        _matcher = matcher ?? const ProductMatcher();

  final ProductDatabaseService _database;
  final TextEmbedder _embedder;
  final ProductMatcher _matcher;

  static ProductMatchService? _instance;
  static ProductMatchService get instance =>
      _instance ??= ProductMatchService();

  /// Test-only: inject fakes and reset singleton.
  static void configureForTesting({
    ProductDatabaseService? database,
    TextEmbedder? embedder,
    ProductMatcher? matcher,
  }) {
    _instance = ProductMatchService(
      database: database,
      embedder: embedder,
      matcher: matcher,
    );
  }

  static void resetForTesting() {
    _instance = null;
  }

  bool _initialized = false;

  Future<void> initialize() async {
    if (_initialized) {
      return;
    }
    await _database.initialize();
    await _embedder.ensureReady();
    await _database.ensureEmbeddings(_embedder);
    _initialized = true;
  }

  Future<ProductMatchResult?> findBestMatch(String ocrText) async {
    await initialize();
    final catalog = await _database.fetchAll();
    final queryEmbedding = await _embedder.embed(ocrText);
    return _matcher.rankBest(
      ocrText: ocrText,
      catalog: catalog,
      queryEmbedding: queryEmbedding,
    );
  }

  /// Returns every product whose confidence score is >= [confidenceThreshold],
  /// sorted descending.  Use 0.90 for 90 % confidence filter.
  Future<List<ProductMatchResult>> findAllMatches(
    String ocrText, {
    double confidenceThreshold = 0.90,
  }) async {
    await initialize();
    final catalog = await _database.fetchAll();
    final queryEmbedding = await _embedder.embed(ocrText);
    return _matcher.rankAllAboveThreshold(
      ocrText: ocrText,
      catalog: catalog,
      queryEmbedding: queryEmbedding,
      confidenceThreshold: confidenceThreshold,
    );
  }
}

/// In-memory catalog + bag-of-words for fast unit tests (no ONNX / sqflite file).
class InMemoryProductMatchService {
  InMemoryProductMatchService({
    required List<ProductRecord> catalog,
    BagOfWordsEmbedder? embedder,
    ProductMatcher? matcher,
  })  : _catalog = catalog,
        _embedder = embedder ?? BagOfWordsEmbedder(dimensions: 128),
        _matcher = matcher ?? const ProductMatcher(minAcceptScore: 0.25);

  final List<ProductRecord> _catalog;
  final BagOfWordsEmbedder _embedder;
  final ProductMatcher _matcher;
  bool _ready = false;

  Future<void> _ensureVectors() async {
    if (_ready) {
      return;
    }
    await _embedder.ensureReady();
    for (var i = 0; i < _catalog.length; i++) {
      final p = _catalog[i];
      if (p.embedding != null) {
        continue;
      }
      final vector = await _embedder.embed(p.searchText);
      _catalog[i] = ProductRecord(
        id: p.id,
        productName: p.productName,
        companyName: p.companyName,
        quantity: p.quantity,
        storeLocation: p.storeLocation,
        imagePath: p.imagePath,
        searchText: p.searchText,
        embedding: vector,
      );
    }
    _ready = true;
  }

  Future<ProductMatchResult?> findBestMatch(String ocrText) async {
    await _ensureVectors();
    final queryEmbedding = await _embedder.embed(ocrText);
    return _matcher.rankBest(
      ocrText: ocrText,
      catalog: _catalog,
      queryEmbedding: queryEmbedding,
    );
  }
}
