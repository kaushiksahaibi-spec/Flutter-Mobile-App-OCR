import 'package:flutter/material.dart';
import 'package:label_scanner/screens/home_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final config = await AutoCaptureConfig.loadFromAssets();
  runApp(LabelScannerApp(config: config));
}

class LabelScannerApp extends StatelessWidget {
  const LabelScannerApp({super.key, required this.config});

  final AutoCaptureConfig config;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Label Scanner',
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: Colors.teal),
        useMaterial3: true,
      ),
      home: HomeScreen(autoCaptureConfig: config),
    );
  }
}
