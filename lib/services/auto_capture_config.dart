import 'dart:convert';

import 'package:flutter/services.dart';

/// Admin-tunable auto-capture rules (`assets/config/auto_capture_config.json`).
///
/// For each gate: **`enabled: true`** → value is enforced; **`enabled: false`** → treated as PASS.
class AutoCaptureConfig {
  AutoCaptureConfig({
    required this.sharpness,
    required this.motion,
    required this.ocrFresh,
    required this.english,
    required this.union,
    required this.center,
    required this.stability,
    required this.streamOcrScheduler,
    required this.streamOcrMinIntervalMs,
    required this.preCaptureLogEveryNFrames,
  });

  static const assetPath = 'assets/config/auto_capture_config.json';

  final SharpnessGate sharpness;
  final MotionGate motion;
  final OcrFreshGate ocrFresh;
  final EnglishGate english;
  final UnionGate union;
  final CenterGate center;
  final StabilityGate stability;
  final StreamOcrSchedulerConfig streamOcrScheduler;
  final int streamOcrMinIntervalMs;
  final int preCaptureLogEveryNFrames;

  /// Union threshold as 0–1 fraction (`minCoverPercent` / 100).
  double get unionMinCoverFraction =>
      (union.minCoverPercent.clamp(0, 100)) / 100.0;

  Duration get streamOcrMinInterval =>
      Duration(milliseconds: streamOcrMinIntervalMs.clamp(50, 60000));

  Duration get ocrMaxResultAge =>
      Duration(milliseconds: ocrFresh.maxAgeMs.clamp(0, 600000));

  /// When [stability.enabled] is false, streak length is always 1.
  int get effectiveConsecutiveRequired =>
      stability.enabled ? stability.consecutiveGoodFrames.clamp(1, 999) : 1;

  /// When [stability.enabled] is false, armed delay is ignored (0).
  int get effectiveArmedDelayMs =>
      stability.enabled ? stability.armedDelayMs.clamp(0, 600000) : 0;

  AutoCaptureConfig copyWith({
    SharpnessGate? sharpness,
    MotionGate? motion,
    OcrFreshGate? ocrFresh,
    EnglishGate? english,
    UnionGate? union,
    CenterGate? center,
    StabilityGate? stability,
    StreamOcrSchedulerConfig? streamOcrScheduler,
    int? streamOcrMinIntervalMs,
    int? preCaptureLogEveryNFrames,
  }) {
    return AutoCaptureConfig(
      sharpness: sharpness ?? this.sharpness,
      motion: motion ?? this.motion,
      ocrFresh: ocrFresh ?? this.ocrFresh,
      english: english ?? this.english,
      union: union ?? this.union,
      center: center ?? this.center,
      stability: stability ?? this.stability,
      streamOcrScheduler: streamOcrScheduler ?? this.streamOcrScheduler,
      streamOcrMinIntervalMs:
          streamOcrMinIntervalMs ?? this.streamOcrMinIntervalMs,
      preCaptureLogEveryNFrames:
          preCaptureLogEveryNFrames ?? this.preCaptureLogEveryNFrames,
    );
  }

  static Future<AutoCaptureConfig> loadFromAssets() async {
    try {
      final raw = await rootBundle.loadString(assetPath);
      final map = jsonDecode(raw);
      if (map is Map<String, dynamic>) {
        return AutoCaptureConfig.fromJson(map);
      }
    } catch (_) {}
    return AutoCaptureConfig.defaults();
  }

  factory AutoCaptureConfig.defaults() {
    return AutoCaptureConfig(
      sharpness: const SharpnessGate(enabled: true, minimum: 3500),
      motion: const MotionGate(enabled: false, accelStdMax: 0.45),
      ocrFresh: const OcrFreshGate(enabled: true, maxAgeMs: 3000),
      english: const EnglishGate(
        enabled: true,
        minTrimmedLength: 2,
        requireLatinLetters: true,
      ),
      union: const UnionGate(enabled: true, minCoverPercent: 15),
      center: const CenterGate(
        enabled: false,
        maxDeltaNormX: 0.30,
        maxDeltaNormY: 0.34,
      ),
      stability: const StabilityGate(
        enabled: false,
        consecutiveGoodFrames: 1,
        armedDelayMs: 0,
      ),
      streamOcrScheduler: const StreamOcrSchedulerConfig(
        warmupMinIntervalMs: 130,
        warmupWindowMs: 4000,
        focusKickDelayMs: 220,
      ),
      streamOcrMinIntervalMs: 280,
      preCaptureLogEveryNFrames: 18,
    );
  }

  factory AutoCaptureConfig.fromJson(Map<String, dynamic> json) {
    final sh = _asMap(json['sharpness']);
    final mo = _asMap(json['motion']);
    final oc = _asMap(json['ocrFresh']);
    final en = _asMap(json['english']);
    final un = _asMap(json['union']);
    final ce = _asMap(json['center']);
    final st = _asMap(json['stability']);
    final soc = _asMap(json['streamOcrScheduler']);

    final defaults = AutoCaptureConfig.defaults();
    return AutoCaptureConfig(
      sharpness: SharpnessGate(
        enabled: _asBool(sh['enabled'], defaults.sharpness.enabled),
        minimum: _asDouble(sh['minimum'], defaults.sharpness.minimum),
      ),
      motion: MotionGate(
        enabled: _asBool(mo['enabled'], defaults.motion.enabled),
        accelStdMax: _asDouble(mo['accelStdMax'], defaults.motion.accelStdMax),
      ),
      ocrFresh: OcrFreshGate(
        enabled: _asBool(oc['enabled'], defaults.ocrFresh.enabled),
        maxAgeMs: _asInt(oc['maxAgeMs'], defaults.ocrFresh.maxAgeMs),
      ),
      english: EnglishGate(
        enabled: _asBool(en['enabled'], defaults.english.enabled),
        minTrimmedLength:
            _asInt(en['minTrimmedLength'], defaults.english.minTrimmedLength),
        requireLatinLetters: _asBool(
          en['requireLatinLetters'],
          defaults.english.requireLatinLetters,
        ),
      ),
      union: UnionGate(
        enabled: _asBool(un['enabled'], defaults.union.enabled),
        minCoverPercent:
            _asInt(un['minCoverPercent'], defaults.union.minCoverPercent),
      ),
      center: CenterGate(
        enabled: _asBool(ce['enabled'], defaults.center.enabled),
        maxDeltaNormX:
            _asDouble(ce['maxDeltaNormX'], defaults.center.maxDeltaNormX),
        maxDeltaNormY:
            _asDouble(ce['maxDeltaNormY'], defaults.center.maxDeltaNormY),
      ),
      stability: StabilityGate(
        enabled: _asBool(st['enabled'], defaults.stability.enabled),
        consecutiveGoodFrames: _asInt(
          st['consecutiveGoodFrames'],
          defaults.stability.consecutiveGoodFrames,
        ),
        armedDelayMs:
            _asInt(st['armedDelayMs'], defaults.stability.armedDelayMs),
      ),
      streamOcrScheduler: StreamOcrSchedulerConfig(
        warmupMinIntervalMs: _asInt(
          soc['warmupMinIntervalMs'],
          defaults.streamOcrScheduler.warmupMinIntervalMs,
        ),
        warmupWindowMs: _asInt(
          soc['warmupWindowMs'],
          defaults.streamOcrScheduler.warmupWindowMs,
        ),
        focusKickDelayMs: _asInt(
          soc['focusKickDelayMs'],
          defaults.streamOcrScheduler.focusKickDelayMs,
        ),
      ),
      streamOcrMinIntervalMs: _asInt(
        json['streamOcrMinIntervalMs'],
        defaults.streamOcrMinIntervalMs,
      ),
      preCaptureLogEveryNFrames: _asInt(
        json['preCaptureLogEveryNFrames'],
        defaults.preCaptureLogEveryNFrames,
      ),
    );
  }
}

class SharpnessGate {
  const SharpnessGate({required this.enabled, required this.minimum});

  final bool enabled;
  final double minimum;
}

class MotionGate {
  const MotionGate({required this.enabled, required this.accelStdMax});

  final bool enabled;
  final double accelStdMax;
}

class OcrFreshGate {
  const OcrFreshGate({required this.enabled, required this.maxAgeMs});

  final bool enabled;
  final int maxAgeMs;
}

class EnglishGate {
  const EnglishGate({
    required this.enabled,
    required this.minTrimmedLength,
    required this.requireLatinLetters,
  });

  final bool enabled;
  final int minTrimmedLength;
  final bool requireLatinLetters;
}

class UnionGate {
  const UnionGate({required this.enabled, required this.minCoverPercent});

  final bool enabled;
  /// Whole percent, e.g. `5` → 5% of frame area.
  final int minCoverPercent;
}

class CenterGate {
  const CenterGate({
    required this.enabled,
    required this.maxDeltaNormX,
    required this.maxDeltaNormY,
  });

  final bool enabled;
  final double maxDeltaNormX;
  final double maxDeltaNormY;
}

class StabilityGate {
  const StabilityGate({
    required this.enabled,
    required this.consecutiveGoodFrames,
    required this.armedDelayMs,
  });

  final bool enabled;
  final int consecutiveGoodFrames;
  final int armedDelayMs;
}

/// Tunables for stream OCR pacing and post-stream-start focus (see `streamOcrScheduler` in JSON).
class StreamOcrSchedulerConfig {
  const StreamOcrSchedulerConfig({
    required this.warmupMinIntervalMs,
    required this.warmupWindowMs,
    required this.focusKickDelayMs,
  });

  /// Minimum gap between OCR starts while waiting for the first ML Kit result after session start.
  final int warmupMinIntervalMs;

  /// Only apply [warmupMinIntervalMs] within this many ms after session start (and until first result).
  final int warmupWindowMs;

  /// Delay before re-triggering AF/AE after `startImageStream` (0 disables delay but still runs kick).
  final int focusKickDelayMs;

  Duration get warmupMinInterval =>
      Duration(milliseconds: warmupMinIntervalMs.clamp(50, 60000));

  Duration get warmupWindow =>
      Duration(milliseconds: warmupWindowMs.clamp(0, 600000));

  Duration get focusKickDelay =>
      Duration(milliseconds: focusKickDelayMs.clamp(0, 60000));
}

Map<String, dynamic> _asMap(Object? value) {
  if (value is Map<String, dynamic>) {
    return value;
  }
  return const {};
}

bool _asBool(Object? value, bool fallback) {
  if (value is bool) {
    return value;
  }
  return fallback;
}

int _asInt(Object? value, int fallback) {
  if (value is int) {
    return value;
  }
  if (value is double) {
    return value.round();
  }
  return fallback;
}

double _asDouble(Object? value, double fallback) {
  if (value is num) {
    return value.toDouble();
  }
  return fallback;
}
