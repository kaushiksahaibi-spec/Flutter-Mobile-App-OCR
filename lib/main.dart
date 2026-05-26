import 'package:flutter/material.dart';
import 'package:flutter_embedder/flutter_embedder.dart';
import 'package:label_scanner/screens/splash_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/product_database_service.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  await initFlutterEmbedder();
  final config = await AutoCaptureConfig.loadFromAssets();
  await ProductDatabaseService.instance.initialize();
  runApp(LabelScannerApp(config: config));
}

class LabelScannerApp extends StatelessWidget {
  const LabelScannerApp({super.key, required this.config});

  final AutoCaptureConfig config;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'My Trade',
      theme: myTradeTheme(),
      home: SplashScreen(autoCaptureConfig: config),
    );
  }
}
