import 'dart:async';
import 'dart:io';

import 'package:flutter/services.dart';

import 'package:flutter/foundation.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:record/record.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:whisper_ggml_plus/whisper_ggml_plus.dart';

/// Reuse across Speak sessions; whisper.cpp uses a global native context.
final WhisperController _speakWhisperController = WhisperController();

/// Holds per-session routing because [SpeechToText] is a process-wide singleton
/// and only captures [initialize] listeners on the first successful init.
class _SpeakSessionRoute {
  _SpeakSessionRoute({
    required this.onStatusLine,
    required this.isCancelled,
  });

  final void Function(String statusLine) onStatusLine;
  final bool Function() isCancelled;

  final Completer<void> finished = Completer<void>();
  String transcript = '';
  bool listenInvokeStarted = false;
  SpeechRecognitionError? lastError;

  void onPlatformStatus(String status) {
    switch (status) {
      case SpeechToText.listeningStatus:
        onStatusLine('Listening… pause ~3s when finished (10s max)');
        return;
      case SpeechToText.doneStatus:
      case SpeechToText.notListeningStatus:
        if (listenInvokeStarted && !finished.isCompleted) {
          finished.complete();
        }
        return;
      default:
        return;
    }
  }

  void onPlatformError(SpeechRecognitionError error) {
    lastError = error;
    if (listenInvokeStarted && !finished.isCompleted) {
      finished.complete();
    }
  }
}

_SpeakSessionRoute? _activeSpeakRoute;

void _speechGlobalStatus(String status) {
  _activeSpeakRoute?.onPlatformStatus(status);
}

void _speechGlobalError(SpeechRecognitionError error) {
  if (kDebugMode) {
    debugPrint('speech_to_text error: ${error.errorMsg}');
  }
  _activeSpeakRoute?.onPlatformError(error);
}

Future<void> _deleteQuiet(File f) async {
  try {
    if (await f.exists()) {
      await f.delete();
    }
  } catch (_) {}
}

/// Offline Whisper path when Android SpeechRecognizer is unavailable (emulators,
/// missing Play Services / language packs).
Future<String?> _whisperFromRecordedWav({
  required bool Function() isCancelled,
  required void Function(String statusLine) onStatus,
  required void Function(bool downloadingModel) onModelBusy,
}) async {
  final recorder = AudioRecorder();

  try {
    if (!await recorder.hasPermission() || isCancelled()) {
      return null;
    }

    onModelBusy(true);
    final ctl = _speakWhisperController;
    try {
      final modelPath = await ctl.getPath(WhisperModel.baseEn);
      if (!await File(modelPath).exists()) {
        await ctl.downloadModel(WhisperModel.baseEn);
      }
    } finally {
      onModelBusy(false);
    }

    if (isCancelled()) {
      return null;
    }

    final dir = await getTemporaryDirectory();
    final wavPath = p.join(
      dir.path,
      'speak_${DateTime.now().millisecondsSinceEpoch}.wav',
    );

    onStatus('Recording for offline transcription…');

    final done = Completer<void>();
    Timer? sessionCap;
    Timer? cancelPoller;

    sessionCap = Timer(const Duration(seconds: 10), () {
      if (!done.isCompleted) {
        done.complete();
      }
    });

    cancelPoller = Timer.periodic(const Duration(milliseconds: 120), (_) {
      if (isCancelled() && !done.isCompleted) {
        done.complete();
      }
    });

    await recorder.start(
      const RecordConfig(
        encoder: AudioEncoder.wav,
        sampleRate: 16000,
        numChannels: 1,
        bitRate: 256000,
      ),
      path: wavPath,
    );

    await done.future;
    cancelPoller.cancel();
    sessionCap.cancel();

    // [Solution 2] Use the path actually returned by stop() — on some Android
    // builds the recorder may normalise the path. Fall back to wavPath if null.
    final stoppedPath = await recorder.stop() ?? wavPath;
    final wavFile = File(stoppedPath);

    // Minimum WAV: 44-byte header + at least one chunk of audio data.
    const minWavBytes = 800;

    if (isCancelled()) {
      await _deleteQuiet(wavFile);
      return null;
    }

    if (!await wavFile.exists()) {
      if (kDebugMode) {
        debugPrint('_whisperFromRecordedWav: WAV file not created at $stoppedPath');
      }
      return '';
    }

    final wavLength = await wavFile.length();
    if (wavLength < minWavBytes) {
      if (kDebugMode) {
        debugPrint(
          '_whisperFromRecordedWav: WAV too small ($wavLength bytes) — mic may not be working',
        );
      }
      await _deleteQuiet(wavFile);
      return '';
    }

    // [Solution 2] Verify RIFF magic bytes so Whisper.cpp doesn't receive a
    // corrupt file that causes a null-pointer in the JSON bridge.
    final headerBytes = await wavFile.openRead(0, 4).first;
    final riff = String.fromCharCodes(headerBytes.take(4));
    if (riff != 'RIFF') {
      if (kDebugMode) {
        debugPrint(
          '_whisperFromRecordedWav: Not a valid WAV (header="$riff"), size=$wavLength',
        );
      }
      await _deleteQuiet(wavFile);
      return '';
    }

    // [Solution 3] Verify the model .bin exists and has a non-trivial size
    // before passing its path to the native bridge.
    final modelFilePath = await ctl.getPath(WhisperModel.baseEn);
    final modelFile = File(modelFilePath);
    if (!await modelFile.exists()) {
      if (kDebugMode) {
        debugPrint('_whisperFromRecordedWav: model not found at $modelFilePath');
      }
      await _deleteQuiet(wavFile);
      return '';
    }
    final modelLength = await modelFile.length();
    const minModelBytes = 10 * 1024 * 1024; // base.en is ~148 MB, anything < 10 MB is corrupt
    if (modelLength < minModelBytes) {
      if (kDebugMode) {
        debugPrint(
          '_whisperFromRecordedWav: model file too small ($modelLength bytes) — possibly corrupt',
        );
      }
      await _deleteQuiet(wavFile);
      return '';
    }

    onStatus('Processing speech (offline)…');

    // Log every value fed to the native bridge so a null parameter
    // surfaces immediately in debug builds.
    if (kDebugMode) {
      debugPrint('_whisperFromRecordedWav: model=$modelFilePath ($modelLength bytes)');
      debugPrint('_whisperFromRecordedWav: audio=$stoppedPath ($wavLength bytes)');
      debugPrint('_whisperFromRecordedWav: lang=en  withTimestamps=false  threads=4  vad=disabled');
    }

    // [Fix 1] convert:true — lets the plugin's native layer resample/down-mix
    // the WAV before handing it to Whisper.cpp, avoiding format mismatches.
    Object? result; // typed as Object? — WhisperController.transcribe returns TranscribeResult?
    try {
      final r = await ctl.transcribe(
        model: WhisperModel.baseEn,
        audioPath: stoppedPath,
        lang: 'en',
        withTimestamps: false,
        convert: true,
        threads: 4,
        vadMode: WhisperVadMode.disabled,
      );
      result = r;
    // [Fix 2] Catch PlatformException and any other C++/FFI bridge errors so a
    // bad native result never propagates as an unhandled exception to the UI.
    } on PlatformException catch (e) {
      if (kDebugMode) {
        debugPrint('_whisperFromRecordedWav PlatformException: ${e.code} — ${e.message}');
      }
      await _deleteQuiet(wavFile);
      return '';
    } on Exception catch (e) {
      if (kDebugMode) {
        debugPrint('_whisperFromRecordedWav Exception (FFI/native): $e');
      }
      await _deleteQuiet(wavFile);
      return '';
    }

    await _deleteQuiet(wavFile);

    final transcribeResult = result as dynamic;
    final text = (transcribeResult?.transcription?.text as String?)?.trim() ?? '';
    if (kDebugMode) {
      debugPrint('_whisperFromRecordedWav result: "${text.isEmpty ? "<empty>" : text}"');
    }
    return text;
  } catch (e, st) {
    if (kDebugMode) {
      debugPrint('_whisperFromRecordedWav outer catch: $e');
      debugPrint('$st');
    }
    return '';
  } finally {
    await recorder.dispose();
  }
}

Future<({String text, SpeechRecognitionError? routeError})> _runSpeechPass({
  required SpeechToText speech,
  required bool onDevice,
  required bool Function() isCancelled,
  required void Function(String statusLine) onStatus,
}) async {
  final route = _SpeakSessionRoute(
    onStatusLine: onStatus,
    isCancelled: isCancelled,
  );
  _activeSpeakRoute = route;

  Timer? cancelPoller;
  try {
    cancelPoller = Timer.periodic(const Duration(milliseconds: 120), (timer) async {
      if (!isCancelled()) {
        return;
      }
      if (!route.listenInvokeStarted) {
        return;
      }
      timer.cancel();
      await speech.cancel();
      if (!route.finished.isCompleted) {
        route.finished.complete();
      }
    });

    onStatus(
      onDevice
          ? 'Listening (on-device recognition)…'
          : 'Listening (network recognition)…',
    );

    route.listenInvokeStarted = true;

    try {
      await speech.listen(
        onResult: (result) {
          route.transcript = result.recognizedWords;
        },
        listenFor: const Duration(seconds: 10),
        pauseFor: const Duration(seconds: 3),
        localeId: null,
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          cancelOnError: true,
          partialResults: true,
          onDevice: onDevice,
        ),
      );
    } on ListenFailedException catch (e) {
      if (kDebugMode) {
        debugPrint('speech listen failed (onDevice=$onDevice): $e');
      }
      return (text: '', routeError: route.lastError);
    }

    await Future.any(<Future<void>>[
      route.finished.future,
      Future<void>.delayed(const Duration(seconds: 14)),
    ]);

    if (speech.isListening) {
      await speech.stop();
    }

    await Future<void>.delayed(const Duration(milliseconds: 250));

    if (isCancelled()) {
      return (text: '', routeError: route.lastError);
    }

    final text = route.transcript.trim().isEmpty
        ? speech.lastRecognizedWords.trim()
        : route.transcript.trim();

    final err = route.lastError?.errorMsg ?? '';
    if (text.isEmpty &&
        (err.contains('error_no_match') || err.contains('error_speech_timeout'))) {
      return (text: '', routeError: route.lastError);
    }

    return (text: text, routeError: route.lastError);
  } finally {
    cancelPoller?.cancel();
    _activeSpeakRoute = null;
    if (speech.isListening) {
      unawaited(speech.cancel());
    }
  }
}

bool _speechNeedsOfflineFallback(SpeechRecognitionError? err) {
  final msg = err?.errorMsg ?? '';
  return msg.contains('error_server_disconnected') ||
      msg.contains('error_network') ||
      msg.contains('error_network_timeout') ||
      msg.contains('error_language_unavailable') ||
      msg.contains('error_language_not_supported');
}

/// Stand-alone **Speak** session from the home screen (not tied to OCR).
///
/// Tries **speech_to_text** twice: on-device recognition first (works without
/// Google speech backend), then network recognition. If both yield nothing and
/// errors indicate missing backend/locale, falls back to **Whisper** on a
/// recorded WAV (offline).
///
/// Returns trimmed text, `''` if nothing was recognized, or `null` on cancel /
/// hard failure.
Future<String?> transcribeSpeakSession({
  required bool Function() isCancelled,
  required void Function(String statusLine) onStatus,
  required void Function(bool downloadingModel) onModelBusy,
}) async {
  final speech = SpeechToText();

  try {
    onModelBusy(true);
    onStatus('Preparing speech recognition…');

    final ok = await speech.initialize(
      onStatus: _speechGlobalStatus,
      onError: _speechGlobalError,
      options: <SpeechConfigOption>[
        SpeechToText.androidIntentLookup,
      ],
    );
    onModelBusy(false);

    if (!ok || isCancelled()) {
      return null;
    }

    SpeechRecognitionError? lastSpeechErr;

    for (final onDevice in <bool>[true, false]) {
      if (isCancelled()) {
        return null;
      }

      final pass = await _runSpeechPass(
        speech: speech,
        onDevice: onDevice,
        isCancelled: isCancelled,
        onStatus: onStatus,
      );

      lastSpeechErr = pass.routeError ?? speech.lastError ?? lastSpeechErr;

      if (pass.text.trim().isNotEmpty) {
        return pass.text.trim();
      }
    }

    if (isCancelled()) {
      return null;
    }

    if (!_speechNeedsOfflineFallback(lastSpeechErr)) {
      return '';
    }

    onStatus('Speech engine unavailable — switching to offline model…');
    return _whisperFromRecordedWav(
      isCancelled: isCancelled,
      onStatus: onStatus,
      onModelBusy: onModelBusy,
    );
  } catch (e, st) {
    if (kDebugMode) {
      debugPrint('transcribeSpeakSession: $e');
      debugPrint('$st');
    }
    if (isCancelled()) {
      return null;
    }
    onStatus('Trying offline transcription…');
    return _whisperFromRecordedWav(
      isCancelled: isCancelled,
      onStatus: onStatus,
      onModelBusy: onModelBusy,
    );
  } finally {
    _activeSpeakRoute = null;
    if (speech.isListening) {
      unawaited(speech.cancel());
    }
  }
}
