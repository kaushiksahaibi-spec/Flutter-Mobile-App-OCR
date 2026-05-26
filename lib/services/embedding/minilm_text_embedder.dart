import 'package:flutter/foundation.dart';
import 'package:flutter_embedder/flutter_embedder.dart';
import 'package:label_scanner/services/embedding/bag_of_words_embedder.dart';
import 'package:label_scanner/services/embedding/text_embedder.dart';

/// Production [TextEmbedder]: runs all-MiniLM-L6-v2 via Rust + ONNX Runtime
/// using the [flutter_embedder] package.
///
/// On first [ensureReady] call, [MiniLmEmbedderFactory.fromHuggingFace]
/// downloads the quantized ONNX model (~22 MB) and HuggingFace tokenizer.json
/// from `onnx-community/all-MiniLM-L6-v2-ONNX` and caches them in the app
/// support directory.  Subsequent launches load from cache (no network needed).
///
/// Produces 384-dimensional, L2-normalised sentence embeddings with mean pooling.
///
/// Fallback: if the download or model initialisation fails (no network,
/// corrupted cache, unsupported device), the embedder silently delegates to
/// [BagOfWordsEmbedder] so the app always remains functional.
class MiniLmTextEmbedder implements TextEmbedder {
  MiniLmTextEmbedder();

  MiniLmEmbedder? _minilm;
  final BagOfWordsEmbedder _fallback = BagOfWordsEmbedder(dimensions: 384);
  bool _ready = false;
  bool _useOnnx = false;

  @override
  bool get isReady => _ready;

  @override
  Future<void> ensureReady() async {
    if (_ready) return;
    try {
      _minilm = await MiniLmEmbedderFactory.fromHuggingFace();
      _useOnnx = true;
      debugPrint('[MiniLmTextEmbedder] MiniLM-L6-v2 (flutter_embedder/Rust) ready ✓');
    } catch (e, st) {
      debugPrint('[MiniLmTextEmbedder] flutter_embedder init failed – using BagOfWords fallback: $e\n$st');
      await _fallback.ensureReady();
    }
    _ready = true;
  }

  @override
  Future<List<double>> embed(String text) async {
    await ensureReady();
    if (_useOnnx && _minilm != null) {
      try {
        return _minilm!.embed(texts: [text]).first;
      } catch (e, st) {
        debugPrint('[MiniLmTextEmbedder] embed error – using fallback: $e\n$st');
      }
    }
    return _fallback.embed(text);
  }
}
