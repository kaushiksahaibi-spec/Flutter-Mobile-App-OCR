import 'package:flutter/material.dart';
import 'package:label_scanner/screens/speak_screen.dart';
import 'package:label_scanner/screens/scan_screen.dart';
import 'package:label_scanner/services/auto_capture_config.dart';

class HomeScreen extends StatelessWidget {
  const HomeScreen({super.key, required this.autoCaptureConfig});

  final AutoCaptureConfig autoCaptureConfig;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Product label scanner'),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.qr_code_scanner, size: 80, color: Theme.of(context).colorScheme.primary),
              const SizedBox(height: 24),
              Text(
                'Scan a label with the camera, or tap Speak to dictate text with your voice.',
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodyLarge,
              ),
            ],
          ),
        ),
      ),
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          FloatingActionButton.extended(
            heroTag: 'home_speak',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const SpeakScreen(),
                ),
              );
            },
            icon: const Icon(Icons.mic),
            label: const Text('Speak'),
          ),
          const SizedBox(height: 16),
          FloatingActionButton.extended(
            heroTag: 'home_scan',
            onPressed: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => ScanScreen(autoCaptureConfig: autoCaptureConfig),
                ),
              );
            },
            icon: const Icon(Icons.photo_camera),
            label: const Text('Scan'),
          ),
        ],
      ),
    );
  }
}
