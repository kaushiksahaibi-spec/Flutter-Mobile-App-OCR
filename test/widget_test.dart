import 'package:flutter_test/flutter_test.dart';
import 'package:label_scanner/main.dart';
import 'package:label_scanner/services/auto_capture_config.dart';

void main() {
  testWidgets('Home screen shows Scan FAB and title', (tester) async {
    await tester.pumpWidget(
      LabelScannerApp(config: AutoCaptureConfig.defaults()),
    );

    expect(find.text('Product label scanner'), findsOneWidget);
    expect(find.text('Scan'), findsOneWidget);
    expect(find.text('Speak'), findsOneWidget);
  });
}
