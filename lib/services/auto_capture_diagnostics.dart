import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/stream_text_gate.dart';

/// OCR / geometry breakdown for auto-shutter logging (threshold vs actual).
class AutoCaptureTextDiagnostics {
  const AutoCaptureTextDiagnostics({
    required this.freshOcr,
    required this.ageMs,
    required this.maxAgeMs,
    required this.textLenOk,
    required this.actualTextLen,
    required this.minTextLen,
    required this.englishOk,
    required this.unionFraction,
    required this.minUnionFraction,
    required this.unionAreaOk,
    required this.normCenterX,
    required this.normCenterY,
    required this.maxDeltaNormX,
    required this.maxDeltaNormY,
    required this.centerOk,
    required this.hasAnyOcrBox,
  });

  final bool freshOcr;
  final int? ageMs;
  final int maxAgeMs;
  final bool textLenOk;
  final int actualTextLen;
  final int minTextLen;
  final bool englishOk;
  final double unionFraction;
  final double minUnionFraction;
  final bool unionAreaOk;
  final double normCenterX;
  final double normCenterY;
  final double maxDeltaNormX;
  final double maxDeltaNormY;
  final bool centerOk;
  final bool hasAnyOcrBox;

  /// Applies [AutoCaptureConfig] enable flags (disabled gates contribute PASS).
  bool compositePipelineOk(AutoCaptureConfig config) {
    final fresh = !config.ocrFresh.enabled || freshOcr;
    final englishGate = !config.english.enabled ||
        (textLenOk &&
            (!config.english.requireLatinLetters || englishOk));
    final geometryNeeded = config.union.enabled || config.center.enabled;
    final boxOk = !geometryNeeded || hasAnyOcrBox;
    final unionGate = !config.union.enabled || unionAreaOk;
    final centerGate = !config.center.enabled || centerOk;
    return fresh && englishGate && boxOk && unionGate && centerGate;
  }

  /// Builds diagnostics from the same inputs as [autoCaptureLiveTextGateOk].
  static AutoCaptureTextDiagnostics analyze({
    required RecognizedText? recognized,
    required DateTime? recognizedAt,
    required DateTime now,
    required int frameWidth,
    required int frameHeight,
    required AutoCaptureConfig config,
  }) {
    final maxAgeMs = config.ocrMaxResultAge.inMilliseconds;
    if (recognized == null || recognizedAt == null) {
      return AutoCaptureTextDiagnostics(
        freshOcr: false,
        ageMs: null,
        maxAgeMs: maxAgeMs,
        textLenOk: false,
        actualTextLen: 0,
        minTextLen: config.english.minTrimmedLength,
        englishOk: false,
        unionFraction: 0,
        minUnionFraction: config.unionMinCoverFraction,
        unionAreaOk: false,
        normCenterX: 0,
        normCenterY: 0,
        maxDeltaNormX: config.center.maxDeltaNormX,
        maxDeltaNormY: config.center.maxDeltaNormY,
        centerOk: false,
        hasAnyOcrBox: false,
      );
    }

    final ageMs = now.difference(recognizedAt).inMilliseconds;
    final fresh =
        !config.ocrFresh.enabled || ageMs <= config.ocrMaxResultAge.inMilliseconds;

    final t = recognized.text.trim();
    final lenOk = t.length >= config.english.minTrimmedLength;
    final english = StreamTextGate.hasEnglishLetters(t);

    double unionFrac = 0;
    var hasBox = false;
    double nx = 0;
    double ny = 0;
    var unionOk = false;
    var ctrOk = false;

    if (frameWidth > 0 && frameHeight > 0) {
      final g = StreamTextGate.unionMetrics(
        recognized: recognized,
        frameWidth: frameWidth,
        frameHeight: frameHeight,
      );
      hasBox = g.found;
      if (g.found) {
        unionFrac = g.unionAreaFraction;
        nx = g.normCenterX;
        ny = g.normCenterY;
        unionOk = unionFrac >= config.unionMinCoverFraction;
        final dx = (nx - 0.5).abs();
        final dy = (ny - 0.5).abs();
        ctrOk =
            dx <= config.center.maxDeltaNormX &&
            dy <= config.center.maxDeltaNormY;
      }
    }

    return AutoCaptureTextDiagnostics(
      freshOcr: fresh,
      ageMs: ageMs,
      maxAgeMs: maxAgeMs,
      textLenOk: lenOk,
      actualTextLen: t.length,
      minTextLen: config.english.minTrimmedLength,
      englishOk: english,
      unionFraction: unionFrac,
      minUnionFraction: config.unionMinCoverFraction,
      unionAreaOk: unionOk,
      normCenterX: nx,
      normCenterY: ny,
      maxDeltaNormX: config.center.maxDeltaNormX,
      maxDeltaNormY: config.center.maxDeltaNormY,
      centerOk: ctrOk,
      hasAnyOcrBox: hasBox,
    );
  }
}

/// Multi-line log for `flutter run` / IDE console (prefix `[PreCapture]`).
String formatPreCaptureLog({
  required AutoCaptureConfig config,
  required double sharpness,
  required bool sharpOk,
  required double sharpnessNeedGe,
  required double sessionPeakObserved,
  required AutoCaptureTextDiagnostics text,
  required double accelStd,
  required int consecutiveGood,
  required bool autoCaptureTriggered,
  required bool streamOcrBusy,
  required bool textPresenceGate,
  required int effectiveOcrMinGapMs,
  int? msSinceOcrScheduled,
}) {
  final motionOk =
      !config.motion.enabled || accelStd <= config.motion.accelStdMax;
  final compositeReady =
      sharpOk && motionOk && text.compositePipelineOk(config);
  final autoCaptureSuccessful = compositeReady && autoCaptureTriggered;

  final buf = StringBuffer()
    ..writeln('[PreCapture] ─── baseline vs actual (from JSON) ───')
    ..writeln(
      '[PreCapture] 0) Scheduler busy=$streamOcrBusy textGate=$textPresenceGate  '
      'effMinGapMs=$effectiveOcrMinGapMs '
      'msSinceSched=${msSinceOcrScheduled ?? '—'} '
      'textComposite=${text.compositePipelineOk(config) ? 'PASS' : 'WAIT'}',
    )
    ..writeln(
      '[PreCapture] 1) Sharpness  enabled=${config.sharpness.enabled} PASS=$sharpOk  '
      'actual=${sharpness.toStringAsFixed(1)} need≥${sharpnessNeedGe.toStringAsFixed(1)} '
      'peakObserved=${sessionPeakObserved.toStringAsFixed(1)}',
    )
    ..writeln(
      '[PreCapture] 2) Motion σ   enabled=${config.motion.enabled} PASS=$motionOk  '
      'actual=${config.motion.enabled ? accelStd.toStringAsFixed(3) : 'n/a'} '
      'need≤${config.motion.accelStdMax}',
    )
    ..writeln(
      '[PreCapture] 3) OCR fresh   enabled=${config.ocrFresh.enabled} PASS=${text.freshOcr}  '
      'ageMs=${text.ageMs ?? '—'} maxAgeMs=${text.maxAgeMs}',
    )
    ..writeln(
      '[PreCapture] 4) English    enabled=${config.english.enabled} PASS=${text.textLenOk && (!config.english.requireLatinLetters || text.englishOk)}  '
      'letters=${text.englishOk} len=${text.actualTextLen}≥${text.minTextLen} '
      'requireLatin=${config.english.requireLatinLetters}',
    )
    ..writeln(
      '[PreCapture] 5) Union area enabled=${config.union.enabled} PASS=${text.unionAreaOk}  '
      'actual=${(text.unionFraction * 100).toStringAsFixed(2)}% '
      'need≥${(text.minUnionFraction * 100).toStringAsFixed(1)}% hasBox=${text.hasAnyOcrBox}',
    )
    ..writeln(
      '[PreCapture] Auto-capture Successful=${autoCaptureSuccessful ? 'True' : 'False'}',
    );

  if (config.center.enabled) {
    buf.writeln(
      '[PreCapture] 6) Center     enabled=true PASS=${text.centerOk}  '
      'norm(x,y)=(${text.normCenterX.toStringAsFixed(3)},${text.normCenterY.toStringAsFixed(3)}) '
      'Δfrom½ must ≤(${text.maxDeltaNormX},${text.maxDeltaNormY})',
    );
  } else {
    buf.writeln(
      '[PreCapture] 6) Center     enabled=false (PASS by policy)  '
      'norm(x,y)=(${text.normCenterX.toStringAsFixed(3)},${text.normCenterY.toStringAsFixed(3)}) '
      '(informational)',
    );
  }

  buf
    ..writeln(
      '[PreCapture] 7) Stability  enabled=${config.stability.enabled} '
      'needFrames=${config.effectiveConsecutiveRequired} armedDelayMs=${config.effectiveArmedDelayMs} '
      'goodFramesCounter=$consecutiveGood',
    )
    ..writeln(
      '[PreCapture] ⇒ compositeReady=${compositeReady ? 'READY' : 'WAIT'} '
      '(sharp+motion+all enabled text gates)',
    );

  return buf.toString();
}
