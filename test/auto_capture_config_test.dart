import 'package:flutter_test/flutter_test.dart';

import 'package:label_scanner/services/auto_capture_config.dart';

void main() {
  group('AutoCaptureConfig.fromJson', () {
    test('parses union minCoverPercent as fraction', () {
      final c = AutoCaptureConfig.fromJson({
        'union': {'enabled': true, 'minCoverPercent': 5},
      });
      expect(c.union.minCoverPercent, 5);
      expect(c.unionMinCoverFraction, 0.05);
    });

    test('disabling sharpness gate preserves minimum field', () {
      final c = AutoCaptureConfig.fromJson({
        'sharpness': {'enabled': false, 'minimum': 120},
      });
      expect(c.sharpness.enabled, isFalse);
      expect(c.sharpness.minimum, 120);
    });

    test('parses streamOcrScheduler', () {
      final c = AutoCaptureConfig.fromJson({
        'streamOcrScheduler': {
          'warmupMinIntervalMs': 100,
          'warmupWindowMs': 5000,
          'focusKickDelayMs': 300,
        },
      });
      expect(c.streamOcrScheduler.warmupMinIntervalMs, 100);
      expect(c.streamOcrScheduler.warmupWindowMs, 5000);
      expect(c.streamOcrScheduler.focusKickDelayMs, 300);
    });
  });
}
