/// Abstraction for sentence embeddings (MiniLM in production, bag-of-words in tests).
abstract class TextEmbedder {
  Future<void> ensureReady();

  Future<List<double>> embed(String text);

  bool get isReady;
}
