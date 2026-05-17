import 'dart:async';

import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'package:label_scanner/services/voice_stt_fallback.dart';
import 'package:label_scanner/widgets/label_read_dialog_body.dart';

/// Home-screen **Speak** flow: OS recognition (on-device then network), optional Whisper fallback,
/// then result dialog; OK returns to the previous route (home).
class SpeakScreen extends StatefulWidget {
  const SpeakScreen({super.key});

  @override
  State<SpeakScreen> createState() => _SpeakScreenState();
}

class _SpeakScreenState extends State<SpeakScreen> with TickerProviderStateMixin {
  bool _cancelled = false;
  bool _modelBusy = false;
  String _hint = 'Preparing…';
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 850),
    );
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_runSession());
    });
  }

  Future<void> _runSession() async {
    final mic = await Permission.microphone.request();
    if (!mounted) {
      return;
    }
    if (!mic.isGranted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Microphone permission is required to speak.')),
      );
      Navigator.of(context).pop();
      return;
    }

    setState(() => _hint = 'Listening… up to 10 seconds');
    _pulse.repeat(reverse: true);

    try {
      final text = await transcribeSpeakSession(
        isCancelled: () => _cancelled || !mounted,
        onStatus: (s) {
          if (mounted) {
            setState(() => _hint = s);
          }
        },
        onModelBusy: (b) {
          if (mounted) {
            setState(() => _modelBusy = b);
          }
        },
      );

      if (!mounted) {
        return;
      }

      _pulse.stop();

      if (_cancelled) {
        Navigator.of(context).pop();
        return;
      }

      if (text == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Speech recognition failed.')),
        );
        Navigator.of(context).pop();
        return;
      }

      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: const Text('Label read'),
          content: SingleChildScrollView(
            child: LabelReadDialogBody(
              imagePath: '',
              imageWidth: 0,
              imageHeight: 0,
              productRect: null,
              rawOcrText: text,
              showCapturedPreview: false,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () {
                Navigator.of(ctx).pop();
              },
              child: const Text('OK'),
            ),
          ],
        ),
      );

      if (mounted) {
        Navigator.of(context).pop();
      }
    } catch (e) {
      if (mounted) {
        _pulse.stop();
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Speech error: $e')),
        );
        Navigator.of(context).pop();
      }
    }
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scale = Tween<double>(begin: 1.0, end: 1.12).animate(
      CurvedAnimation(parent: _pulse, curve: Curves.easeInOut),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Speak label'),
        leading: IconButton(
          icon: const Icon(Icons.close),
          tooltip: 'Cancel',
          onPressed: () {
            setState(() => _cancelled = true);
            Navigator.of(context).pop();
          },
        ),
      ),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(28),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              if (_modelBusy)
                const Padding(
                  padding: EdgeInsets.only(bottom: 24),
                  child: CircularProgressIndicator(),
                ),
              ScaleTransition(
                scale: scale,
                child: Icon(
                  Icons.mic_rounded,
                  size: 112,
                  color: theme.colorScheme.primary,
                ),
              ),
              const SizedBox(height: 28),
              Text(
                _hint,
                textAlign: TextAlign.center,
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                'You have up to 10 seconds. After you speak, remain quiet for ~3 seconds '
                'to finish earlier.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
