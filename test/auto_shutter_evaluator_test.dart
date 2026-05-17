import 'package:flutter_test/flutter_test.dart';

import 'package:label_scanner/screens/scan_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';

void main() {
  group('AutoShutterEvaluator', () {
    final def = AutoCaptureConfig.defaults();

    test('accelerometer: fewer than 4 samples yield std 0', () {
      final e = AutoShutterEvaluator();
      expect(e.accelerometerStdDev(), 0.0);
      e.addAccelerometerSample(1, 2, 3);
      expect(e.accelerometerStdDev(), 0.0);
      e.addAccelerometerSample(4, 5, 6);
      expect(e.accelerometerStdDev(), 0.0);
      e.addAccelerometerSample(7, 8, 9);
      expect(e.accelerometerStdDev(), 0.0);
    });

    test('single good frame reaches effective consecutive when sharpness ok', () {
      final e = AutoShutterEvaluator();
      final c = e.evaluateFrameWithSharpness(
        config: def,
        sharpness: def.sharpness.minimum + 100,
        priorGoodCount: 0,
        textPresenceGate: true,
      );
      expect(c, def.effectiveConsecutiveRequired);
    });

    test('textPresenceGate false resets streak', () {
      final e = AutoShutterEvaluator();
      var c = e.evaluateFrameWithSharpness(
        config: def,
        sharpness: def.sharpness.minimum + 50,
        priorGoodCount: 0,
        textPresenceGate: true,
      );
      expect(c, 1);
      c = e.evaluateFrameWithSharpness(
        config: def,
        sharpness: def.sharpness.minimum + 50,
        priorGoodCount: c,
        textPresenceGate: false,
      );
      expect(c, 0);
    });

    test('motion instability resets streak when motion gate enabled', () {
      final cfg = def.copyWith(
        motion: const MotionGate(enabled: true, accelStdMax: 0.45),
      );
      final e = AutoShutterEvaluator();
      e.addAccelerometerSample(0, 0, 0);
      e.addAccelerometerSample(100, 0, 0);
      e.addAccelerometerSample(0, 0, 50);
      e.addAccelerometerSample(1000, 0, 0);
      final c = e.evaluateFrameWithSharpness(
        config: cfg,
        sharpness: def.sharpness.minimum + 10,
        priorGoodCount: 2,
        textPresenceGate: true,
      );
      expect(c, 0);
    });

    test('motion disabled skips accel check', () {
      final e = AutoShutterEvaluator();
      e.addAccelerometerSample(999, -999, 0);
      e.addAccelerometerSample(-999, 999, 0);
      e.addAccelerometerSample(999, -999, 0);
      e.addAccelerometerSample(-999, 999, 0);
      final c = e.evaluateFrameWithSharpness(
        config: def,
        sharpness: def.sharpness.minimum + 1,
        priorGoodCount: 0,
        textPresenceGate: true,
      );
      expect(c, 1);
    });

    test('sharpness below minimum never passes when sharpness gate enabled', () {
      final e = AutoShutterEvaluator();
      final c = e.evaluateFrameWithSharpness(
        config: def,
        sharpness: def.sharpness.minimum - 1,
        priorGoodCount: 0,
        textPresenceGate: true,
      );
      expect(c, 0);
    });

    test('flat threshold: exactly minimum passes', () {
      final e = AutoShutterEvaluator();
      expect(
        e.evaluateFrameWithSharpness(
          config: def,
          sharpness: def.sharpness.minimum,
          priorGoodCount: 0,
          textPresenceGate: true,
        ),
        1,
      );
    });

    test('sharpness gate disabled always passes sharpness', () {
      final cfg = def.copyWith(
        sharpness: SharpnessGate(enabled: false, minimum: def.sharpness.minimum),
      );
      final e = AutoShutterEvaluator();
      expect(
        e.evaluateFrameWithSharpness(
          config: cfg,
          sharpness: 0,
          priorGoodCount: 0,
          textPresenceGate: true,
        ),
        1,
      );
    });

    test('resetPeak clears session peak observation', () {
      final e = AutoShutterEvaluator();
      e.evaluateFrameWithSharpness(
        config: def,
        sharpness: def.sharpness.minimum + 500,
        priorGoodCount: 0,
        textPresenceGate: true,
      );
      expect(e.sessionPeakSharpness >= def.sharpness.minimum, isTrue);
      e.resetPeak();
      expect(e.sessionPeakSharpness, 0);
    });
  });
}
