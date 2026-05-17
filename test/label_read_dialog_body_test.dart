import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:label_scanner/widgets/label_read_dialog_body.dart';

void main() {
  testWidgets('LabelReadDialogBody shows full OCR below captured section', (tester) async {
    const ocr = 'Line one\nOrganic Tomato Sauce\nNET WT 14 OZ';
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            padding: EdgeInsets.all(24),
            child: LabelReadDialogBody(
              imagePath: '',
              imageWidth: 0,
              imageHeight: 0,
              productRect: null,
              rawOcrText: ocr,
            ),
          ),
        ),
      ),
    );

    expect(find.text('Captured image'), findsOneWidget);
    expect(find.text('Extracted label text'), findsOneWidget);
    expect(find.textContaining('Organic Tomato Sauce'), findsOneWidget);
    expect(find.textContaining('NET WT 14 OZ'), findsOneWidget);
  });
}
