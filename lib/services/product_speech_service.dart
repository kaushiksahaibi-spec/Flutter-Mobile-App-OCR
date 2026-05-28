import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:label_scanner/services/product_database_service.dart';
import 'package:vosk_flutter_service/vosk_flutter.dart';

/// Singleton that owns the Vosk offline ASR engine for product-name recognition.
///
/// ### Important lifecycle constraint
/// Vosk's Android native layer allows only ONE [SpeechService] instance per
/// app process.  Calling [VoskFlutterPlugin.initSpeechService] a second time
/// throws `PlatformException(INITIALIZE_FAIL, SpeechService instance already
/// exist.)`.
///
/// Therefore [initialize] creates the [SpeechService] ONCE and wires its
/// result / partial streams ONCE.  Subsequent listening sessions simply swap
/// the active result callback and call [start] / [stop] on the same instance.
///
/// ### Session flow
///   1. App startup → [initialize]:
///        load model → build grammar → create Recognizer → create SpeechService
///        → subscribe to onResult / onPartial streams (permanent subscriptions).
///   2. User taps Speak → [startListening]:
///        store callbacks → call [SpeechService.start].
///   3. Engine fires onResult or timeout fires → [stopListening]:
///        clear callbacks → call [SpeechService.stop].
///   4. User taps Speak again → repeat step 2.
///
/// Phase 2 (quantity) continues to use [speech_to_text] and is NOT managed here.
class ProductSpeechService {
  ProductSpeechService._();

  static final ProductSpeechService instance = ProductSpeechService._();

  VoskFlutterPlugin? _vosk;
  Model? _model;
  Recognizer? _recognizer;

  // Created once in initialize() and reused for all sessions.
  SpeechService? _voskSpeechSvc;

  // Swapped out on every startListening() call; cleared on stopListening().
  void Function(String raw)? _onResultCb;

  bool _initialized = false;
  bool _listening = false;

  bool get isInitialized => _initialized;
  bool get isListening => _listening;

  // ── Initialization (call once at app startup) ───────────────────────────

  Future<void> initialize() async {
    if (_initialized) return;

    try {
      _vosk = VoskFlutterPlugin.instance();

      // Extract bundled zip to app-support directory on first run;
      // subsequent launches load from the extracted cache.
      final modelPath = await ModelLoader()
          .loadFromAssets('assets/models/vosk-model-small-en-in-0.4.zip');
      _model = await _vosk!.createModel(modelPath);

      // Grammar vocabulary built once from the static SQLite catalog.
      final grammar = await _buildGrammarVocabulary();
      debugPrint(
        '[ProductSpeechService] Grammar ready: ${grammar.length} phrases',
      );

      // Recognizer is grammar-restricted and reused across all sessions.
      _recognizer = await _vosk!.createRecognizer(
        model: _model!,
        sampleRate: 16000,
        grammar: grammar,
      );

      // SpeechService is created ONCE — never call initSpeechService again.
      _voskSpeechSvc = await _vosk!.initSpeechService(_recognizer!);

      // Wire the streams permanently.  The active callbacks (_onResultCb /
      // _onErrorCb) are swapped per session; the streams themselves live for
      // the entire app lifetime.
      _voskSpeechSvc!.onPartial().listen((json) {
        final partial = _extractText(json, key: 'partial');
        if (partial.isNotEmpty) {
          debugPrint('[ProductSpeechService] Partial: "$partial"');
        }
      });

      _voskSpeechSvc!.onResult().listen((json) {
        final text = _extractText(json, key: 'text');
        debugPrint('[ProductSpeechService] Result: "$text"');
        if (text.isNotEmpty && _listening) {
          _onResultCb?.call(text);
        }
      });

      _initialized = true;
      debugPrint('[ProductSpeechService] Vosk engine ready ✓');
    } catch (e, st) {
      debugPrint('[ProductSpeechService] init failed: $e\n$st');
      _initialized = false;
    }
  }

  /// Builds a deduplicated list of grammar phrases from the product catalog.
  ///
  /// Each entry is lowercase and may be:
  ///   - the product name alone   ("classmate notebook a4")
  ///   - the company name alone   ("itc")
  ///   - company + product name   ("itc classmate notebook a4")
  ///
  /// Vosk force-fits spoken audio to the closest grammar phrase, which is then
  /// fed to the existing [ProductMatchService] fuzzy ranker.
  Future<List<String>> _buildGrammarVocabulary() async {
    await ProductDatabaseService.instance.initialize();
    final catalog = await ProductDatabaseService.instance.fetchAll();

    final phrases = <String>{};
    for (final p in catalog) {
      final name = p.productName.toLowerCase().trim();
      final company = p.companyName.toLowerCase().trim();

      if (name.isNotEmpty) phrases.add(name);
      if (company.isNotEmpty) phrases.add(company);
      if (name.isNotEmpty && company.isNotEmpty) {
        phrases.add('$company $name');
      }
    }
    return phrases.toList();
  }

  // ── Per-session mic control ─────────────────────────────────────────────

  /// Starts a new recognition session.
  ///
  /// [onResult] receives the grammar-matched lowercase product phrase as soon
  /// as Vosk fires a final result.
  /// [onError] is called if [start] fails.
  Future<void> startListening({
    required void Function(String raw) onResult,
    required void Function() onError,
  }) async {
    if (!_initialized || _voskSpeechSvc == null) {
      debugPrint('[ProductSpeechService] startListening: not initialized');
      onError();
      return;
    }

    // Store the result callback before starting the mic.
    _onResultCb = onResult;
    _listening = true;

    try {
      await _voskSpeechSvc!.start();
      debugPrint('[ProductSpeechService] Listening started ✓');
    } catch (e, st) {
      debugPrint('[ProductSpeechService] start failed: $e\n$st');
      _listening = false;
      _onResultCb = null;
      onError();
    }
  }

  /// Stops the active mic session.  Safe to call when not listening.
  Future<void> stopListening() async {
    if (!_listening && _voskSpeechSvc == null) return;

    _listening = false;
    _onResultCb = null;

    try {
      await _voskSpeechSvc?.stop();
      debugPrint('[ProductSpeechService] Listening stopped ✓');
    } catch (e) {
      debugPrint('[ProductSpeechService] stop error: $e');
    }
  }

  // ── Helpers ────────────────────────────────────────────────────────────

  String _extractText(String jsonStr, {required String key}) {
    try {
      final data = jsonDecode(jsonStr) as Map<String, dynamic>;
      return (data[key] as String? ?? '').trim();
    } catch (_) {
      return jsonStr.trim();
    }
  }
}
