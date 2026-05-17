import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/stream_text_gate.dart';

/// Non-null [recognized] within staleness window (if enabled), passing [StreamTextGate.passesAll].
bool autoCaptureLiveTextGateOk({
  required RecognizedText? recognized,
  required DateTime? recognizedAt,
  required DateTime now,
  required int frameWidth,
  required int frameHeight,
  required AutoCaptureConfig config,
}) {
  if (recognized == null || recognizedAt == null) {
    return false;
  }
  if (config.ocrFresh.enabled &&
      now.difference(recognizedAt) > config.ocrMaxResultAge) {
    return false;
  }
  return StreamTextGate.passesAll(
    recognized: recognized,
    frameWidth: frameWidth,
    frameHeight: frameHeight,
    config: config,
  );
}
