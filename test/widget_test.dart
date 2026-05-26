import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/main.dart';
import 'package:label_scanner/services/auto_capture_config.dart';

void main() {
  testWidgets('Splash shows My Trade branding', (tester) async {
    await tester.pumpWidget(
      LabelScannerApp(config: AutoCaptureConfig.defaults()),
    );

    expect(find.text('Smartest way to do Trade'), findsOneWidget);
    expect(find.text('Powered By Risers-X'), findsOneWidget);

    // Allow splash navigation timer to complete so the test harness is clean.
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
  });
}
