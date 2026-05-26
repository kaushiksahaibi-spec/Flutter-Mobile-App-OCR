import 'dart:async';
import 'dart:io';
import 'dart:math';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';

import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/auto_capture_diagnostics.dart';
import 'package:label_scanner/services/auto_capture_gate.dart';
import 'package:label_scanner/services/camera_mlkit_input.dart';
import 'package:label_scanner/models/product_match_result.dart';
import 'package:label_scanner/services/label_parser.dart';
import 'package:label_scanner/services/ocr_raw_text_builder.dart';
import 'package:label_scanner/services/product_match_service.dart';
import 'package:label_scanner/widgets/label_read_dialog_body.dart';

/// Android emulators usually expose the laptop webcam on the **front** camera;
/// the rear camera is often a virtual scene unless the AVD maps Webcam0 to both.
Future<CameraDescription> pickCameraForScan(List<CameraDescription> cameras) async {
  if (cameras.isEmpty) {
    throw StateError('No cameras available');
  }

  CameraDescription? firstForDirection(CameraLensDirection direction) {
    for (final c in cameras) {
      if (c.lensDirection == direction) {
        return c;
      }
    }
    return null;
  }

  if (Platform.isAndroid) {
    final android = await DeviceInfoPlugin().androidInfo;
    if (!android.isPhysicalDevice) {
      final front = firstForDirection(CameraLensDirection.front);
      if (front != null) {
        return front;
      }
    }
  }

  final back = firstForDirection(CameraLensDirection.back);
  if (back != null) {
    return back;
  }

  return cameras.first;
}

const String _kAndroidEmulatorWebcamHint =
    '\n\nIf you use an Android Emulator: Android Studio → Device Manager → ⋮ Edit '
    'this AVD → Show Advanced Settings → Camera → set Back (and Front) to Webcam0 '
    '(your laptop camera). Save and cold boot the AVD (▼ → Cold Boot Now).';

/// Normalized rect (0–1) where auto-sharpness prefers a crisp label; matches on-screen guide.
const double _kLabelRoiLeft = 0.12;
const double _kLabelRoiTop = 0.18;
const double _kLabelRoiWidth = 0.76;
const double _kLabelRoiHeight = 0.54;

/// Intervals / log cadence come from [AutoCaptureConfig] (`assets/config/auto_capture_config.json`).

/// OCR mapped to [LabelFields] plus decoded image dimensions for overlay scaling.
typedef OcrMappedLabel = ({
  LabelFields fields,
  int imageWidth,
  int imageHeight,
});

/// Converts ML Kit output to [LabelFields] using [LabelParser] heuristics.
class OcrLabelMapper {
  static Future<OcrMappedLabel> mapToFields(
    RecognizedText recognizedText,
    String imagePath,
  ) async {
    final (w, h) = await _decodeImageSize(imagePath);
    final imageHeightOrOne = h > 0 ? h.toDouble() : 1.0;

    final lines = <ParsedOcrLine>[];

    for (final block in recognizedText.blocks) {
      if (block.lines.isNotEmpty) {
        for (final line in block.lines) {
          final rect = line.boundingBox;
          lines.add(
            ParsedOcrLine(
              text: line.text,
              centerY: rect.center.dy,
              area: max(1.0, rect.width * rect.height),
              boundingBox: rect,
            ),
          );
        }
      } else if (block.text.trim().isNotEmpty) {
        final rect = block.boundingBox;
        lines.add(
          ParsedOcrLine(
            text: block.text.trim(),
            centerY: rect.center.dy,
            area: max(1.0, rect.width * rect.height),
            boundingBox: rect,
          ),
        );
      }
    }

    // Vision Kit / some pipelines populate [RecognizedText.text] but leave line lists empty.
    if (lines.isEmpty && recognizedText.text.trim().isNotEmpty) {
      lines.addAll(_parsedLinesFromPlainText(recognizedText.text, imageHeightOrOne));
    }

    final fields = LabelParser.parseLines(lines, imageHeight: imageHeightOrOne);
    return (fields: fields, imageWidth: w, imageHeight: h);
  }

  static List<ParsedOcrLine> _parsedLinesFromPlainText(String text, double imageHeight) {
    var usable = text
        .split(RegExp(r'[\r\n]+'))
        .map((s) => s.trim())
        .where((s) => s.length >= 2)
        .toList();

    // Some engines return one line with column gaps as double spaces.
    if (usable.length == 1 && usable.single.length > 72) {
      final splitDense = usable.single
          .split(RegExp(r'\s{2,}'))
          .map((s) => s.trim())
          .where((s) => s.length >= 2)
          .toList();
      if (splitDense.length > 1) {
        usable = splitDense;
      }
    }

    if (usable.isEmpty) {
      return const [];
    }
    final n = usable.length;
    final out = <ParsedOcrLine>[];
    for (var i = 0; i < n; i++) {
      final t = usable[i];
      final centerY = (i + 0.5) * imageHeight / n;
      final area = max(100.0, t.length * 150.0);
      out.add(ParsedOcrLine(text: t, centerY: centerY, area: area));
    }
    return out;
  }

  static Future<(int width, int height)> _decodeImageSize(String path) async {
    final bytes = await File(path).readAsBytes();
    final codec = await ui.instantiateImageCodec(bytes);
    final frame = await codec.getNextFrame();
    try {
      return (frame.image.width, frame.image.height);
    } finally {
      frame.image.dispose();
    }
  }
}

class AutoShutterState {
  AutoShutterState({
    required this.sharpness,
    required this.accelStdDev,
    required this.consecutiveGood,
    required this.textGateOk,
  });

  final double sharpness;
  final double accelStdDev;
  final int consecutiveGood;
  final bool textGateOk;
}

/// Laplacian gate + accel sampling; thresholds from [AutoCaptureConfig].
class AutoShutterEvaluator {
  final List<double> _accelMagnitudes = [];
  double _sessionPeakSharpness = 0;

  static const int accelSampleWindow = 10;

  void resetPeak() {
    _sessionPeakSharpness = 0;
  }

  void addAccelerometerSample(double x, double y, double z) {
    final m = sqrt(x * x + y * y + z * z);
    _accelMagnitudes.add(m);
    while (_accelMagnitudes.length > accelSampleWindow) {
      _accelMagnitudes.removeAt(0);
    }
  }

  double get _accelStd {
    if (_accelMagnitudes.length < 4) {
      return 0.0;
    }
    final mean = _accelMagnitudes.reduce((a, b) => a + b) / _accelMagnitudes.length;
    var s = 0.0;
    for (final v in _accelMagnitudes) {
      s += (v - mean) * (v - mean);
    }
    return sqrt(s / _accelMagnitudes.length);
  }

  bool _sharpnessPasses(AutoCaptureConfig config, double sharpness) {
    _sessionPeakSharpness = max(_sessionPeakSharpness, sharpness);
    return !config.sharpness.enabled || sharpness >= config.sharpness.minimum;
  }

  int evaluateFrameWithSharpness({
    required AutoCaptureConfig config,
    required double sharpness,
    required int priorGoodCount,
    required bool textPresenceGate,
  }) {
    final sharpOk = _sharpnessPasses(config, sharpness);
    final stable =
        !config.motion.enabled || _accelStd <= config.motion.accelStdMax;
    if (stable && sharpOk && textPresenceGate) {
      return priorGoodCount + 1;
    }
    return 0;
  }

  double accelerometerStdDev() => _accelStd;

  double get sessionPeakSharpness => _sessionPeakSharpness;

  double sharpnessPassBar(AutoCaptureConfig config) =>
      config.sharpness.enabled ? config.sharpness.minimum : 0;

  bool computeSharpnessPasses(AutoCaptureConfig config, double sharpness) =>
      !config.sharpness.enabled || sharpness >= config.sharpness.minimum;

  AutoShutterState snapshot(double sharpness, int consecutive, bool textGateOk) {
    return AutoShutterState(
      sharpness: sharpness,
      accelStdDev: _accelStd,
      consecutiveGood: consecutive,
      textGateOk: textGateOk,
    );
  }
}

/// Laplacian sharpness; prefers the center “label” ROI so edges/webcam clutter matter less.
double laplacianEnergyCameraImage(CameraImage image) {
  if (image.planes.isEmpty) {
    return 0;
  }
  final plane = image.planes.first;
  final w = image.width;
  final h = image.height;
  final bytes = plane.bytes;
  final rowStride = plane.bytesPerRow;
  const step = 12;
  if (w < step * 3 || h < step * 3) {
    return 0;
  }

  final roiX0 = (w * _kLabelRoiLeft).floor();
  final roiX1 = (w * (_kLabelRoiLeft + _kLabelRoiWidth)).ceil();
  final roiY0 = (h * _kLabelRoiTop).floor();
  final roiY1 = (h * (_kLabelRoiTop + _kLabelRoiHeight)).ceil();

  bool inRoi(int x, int y) =>
      x >= roiX0 && x <= roiX1 && y >= roiY0 && y <= roiY1;

  // Android NV21/Y luminance: treat as single-byte samples (first plane).
  // Only use the BGRA Laplacian path when the stream is actually BGRA—do not infer from stride.
  final isLikelyBgra = image.format.group == ImageFormatGroup.bgra8888;

  var sumRoi = 0.0;
  var countRoi = 0;
  var sumFull = 0.0;
  var countFull = 0;

  void addSample(double lapSquared, int x, int y) {
    sumFull += lapSquared;
    countFull++;
    if (inRoi(x, y)) {
      sumRoi += lapSquared;
      countRoi++;
    }
  }

  if (isLikelyBgra) {
    for (var y = step; y < h - step; y += step) {
      for (var x = step; x < w - step; x += step) {
        final base = y * rowStride + x * 4;
        if (base + step * 4 + 3 >= bytes.length) {
          continue;
        }
        int px(int dx, int dy) {
          final o = base + dy * rowStride + dx * 4 + 1;
          if (o < 0 || o >= bytes.length) {
            return 0;
          }
          return bytes[o];
        }

        final lap = (4 * px(0, 0) - px(0, -step) - px(0, step) - px(-step, 0) - px(step, 0))
            .toDouble();
        addSample(lap * lap, x, y);
      }
    }
  } else {
    for (var y = step; y < h - step; y += step) {
      for (var x = step; x < w - step; x += step) {
        final idx = y * rowStride + x;
        if (idx >= bytes.length) {
          continue;
        }
        final c = bytes[idx];
        final lap = (4 * c -
                bytes[(y - step) * rowStride + x] -
                bytes[(y + step) * rowStride + x] -
                bytes[y * rowStride + (x - step)] -
                bytes[y * rowStride + (x + step)])
            .toDouble();
        addSample(lap * lap, x, y);
      }
    }
  }

  final fullMean = countFull > 0 ? sumFull / countFull : 0.0;
  final roiMean = countRoi > 0 ? sumRoi / countRoi : fullMean;
  // Weight center ROI heavily so auto-capture tracks label sharpness (emulator + phone).
  return 0.88 * roiMean + 0.12 * fullMean;
}

class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key, required this.autoCaptureConfig});

  final AutoCaptureConfig autoCaptureConfig;

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  AutoCaptureConfig get _cfg => widget.autoCaptureConfig;
  CameraController? _controller;
  List<CameraDescription>? _cameras;
  bool _initializing = true;
  bool _busy = false;
  String? _error;

  /// Real handset uses accelerometer stability; Android emulator/webcam often has bogus motion data.
  bool _androidPhysicalDevice = true;

  bool _autoCapture = true;
  final AutoShutterEvaluator _autoEval = AutoShutterEvaluator();
  StreamSubscription<AccelerometerEvent>? _accelSub;
  int _goodFrames = 0;
  double _lastSharpness = 0;
  int _statsFrameCounter = 0;
  DateTime? _autoSessionStartedAt;

  /// Latest stream OCR (throttled); used to gate auto-shutter on English + geometry.
  RecognizedText? _lastStreamRecognized;
  DateTime? _lastStreamRecognitionAt;
  int _lastStreamFrameW = 0;
  int _lastStreamFrameH = 0;
  bool _streamOcrBusy = false;
  DateTime? _lastStreamOcrScheduleAt;

  TextRecognizer? _recognizer;

  @override
  void initState() {
    super.initState();
    _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    unawaited(_setup());
  }

  Future<void> _setup() async {
    final camStatus = await Permission.camera.request();
    if (!camStatus.isGranted) {
      setState(() {
        _initializing = false;
        _error = 'Camera permission is required to scan labels.'
            '${Platform.isAndroid ? _kAndroidEmulatorWebcamHint : ''}';
      });
      return;
    }

    try {
      _cameras = await availableCameras();
      final selected = await pickCameraForScan(_cameras!);

      if (Platform.isAndroid) {
        final android = await DeviceInfoPlugin().androidInfo;
        _androidPhysicalDevice = android.isPhysicalDevice;
      }

      final controller = CameraController(
        selected,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup:
            Platform.isAndroid ? ImageFormatGroup.nv21 : ImageFormatGroup.bgra8888,
      );

      await controller.initialize();
      await controller.setFocusMode(FocusMode.auto);

      // Physical phones: bias AF/AE toward center label region (no-op on many emulators).
      if (Platform.isAndroid && _androidPhysicalDevice) {
        try {
          await controller.setFocusPoint(const Offset(0.5, 0.42));
          await controller.setExposurePoint(const Offset(0.5, 0.42));
        } catch (_) {}
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _initializing = false;
        _error = null;
      });

      if (_autoCapture) {
        unawaited(_startAutoCaptureLoop());
      }
    } catch (e) {
      setState(() {
        _initializing = false;
        _error = 'Could not open camera: $e'
            '${Platform.isAndroid ? _kAndroidEmulatorWebcamHint : ''}';
      });
    }
  }

  Future<void> _startAutoCaptureLoop() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      return;
    }

    _autoEval.resetPeak();
    _goodFrames = 0;
    _autoSessionStartedAt = DateTime.now();
    _resetStreamOcrForSession();

    await _accelSub?.cancel();
    _accelSub = accelerometerEventStream().listen((event) {
      _autoEval.addAccelerometerSample(event.x, event.y, event.z);
    });

    if (c.value.isStreamingImages) {
      await c.stopImageStream();
    }

    await c.startImageStream((CameraImage image) {
      if (!mounted || _busy || !_autoCapture) {
        return;
      }

      final now = DateTime.now();

      final ocrMinGap = _effectiveStreamOcrMinGap(now);
      if (!_streamOcrBusy &&
          (_lastStreamOcrScheduleAt == null ||
              now.difference(_lastStreamOcrScheduleAt!) >= ocrMinGap)) {
        final input = mlKitInputFromCameraImage(image, c);
        if (input != null) {
          _streamOcrBusy = true;
          _lastStreamOcrScheduleAt = now;
          unawaited(_runStreamOcr(input, image.width, image.height));
        }
      }

      final sharp = laplacianEnergyCameraImage(image);
      _lastSharpness = sharp;

      final textGate = _liveTextGateOk(now);

      _goodFrames = _autoEval.evaluateFrameWithSharpness(
        config: _cfg,
        sharpness: sharp,
        priorGoodCount: _goodFrames,
        textPresenceGate: textGate,
      );

      final textDiag = AutoCaptureTextDiagnostics.analyze(
        recognized: _lastStreamRecognized,
        recognizedAt: _lastStreamRecognitionAt,
        now: now,
        frameWidth: _lastStreamFrameW,
        frameHeight: _lastStreamFrameH,
        config: _cfg,
      );

      _statsFrameCounter++;
      if (_statsFrameCounter % _cfg.preCaptureLogEveryNFrames == 0) {
        final accel = _autoEval.accelerometerStdDev();
        final sharpOk = _autoEval.computeSharpnessPasses(_cfg, sharp);
        final sharpBar = _autoEval.sharpnessPassBar(_cfg);

        debugPrint(
          formatPreCaptureLog(
            config: _cfg,
            sharpness: sharp,
            sharpOk: sharpOk,
            sharpnessNeedGe: sharpBar,
            sessionPeakObserved: _autoEval.sessionPeakSharpness,
            text: textDiag,
            accelStd: accel,
            consecutiveGood: _goodFrames,
            autoCaptureTriggered:
                _goodFrames >= _cfg.effectiveConsecutiveRequired,
            streamOcrBusy: _streamOcrBusy,
            textPresenceGate: textGate,
            effectiveOcrMinGapMs: _effectiveStreamOcrMinGap(now).inMilliseconds,
            msSinceOcrScheduled: _lastStreamOcrScheduleAt == null
                ? null
                : now.difference(_lastStreamOcrScheduleAt!).inMilliseconds,
          ),
        );
      }
      if (_statsFrameCounter % 8 == 0 && mounted) {
        setState(() {});
      }

      final armedOk = _cfg.effectiveArmedDelayMs <= 0 ||
          (_autoSessionStartedAt != null &&
              DateTime.now().difference(_autoSessionStartedAt!).inMilliseconds >=
                  _cfg.effectiveArmedDelayMs);

      if (armedOk &&
          _goodFrames >= _cfg.effectiveConsecutiveRequired) {
        if (_busy) {
          return;
        }
        _busy = true;
        _goodFrames = 0;
        if (mounted) {
          setState(() {});
        }
        unawaited(_capturePipelineAuto());
      }
    });

    unawaited(_kickFocusAfterStreamStart());

    if (mounted) {
      setState(() {});
    }
  }

  void _resetStreamOcrForSession() {
    _lastStreamRecognized = null;
    _lastStreamRecognitionAt = null;
    _lastStreamFrameW = 0;
    _lastStreamFrameH = 0;
    _streamOcrBusy = false;
    _lastStreamOcrScheduleAt = null;
  }

  /// After the preview stream starts, cameras often lock AF/AE faster with a second tap.
  Future<void> _kickFocusAfterStreamStart() async {
    final delay = _cfg.streamOcrScheduler.focusKickDelay;
    if (delay > Duration.zero) {
      await Future<void>.delayed(delay);
    }
    final ctrl = _controller;
    if (!mounted ||
        ctrl == null ||
        !ctrl.value.isInitialized ||
        !ctrl.value.isStreamingImages) {
      return;
    }
    try {
      await ctrl.setFocusMode(FocusMode.auto);
      if (Platform.isAndroid && _androidPhysicalDevice) {
        await ctrl.setFocusPoint(const Offset(0.5, 0.42));
        await ctrl.setExposurePoint(const Offset(0.5, 0.42));
      }
    } catch (_) {}
  }

  /// Narrow spacing until the first ML Kit callback fills `_lastStreamRecognitionAt`,
  /// then fall back to JSON `streamOcrMinIntervalMs` (saves sustained CPU).
  Duration _effectiveStreamOcrMinGap(DateTime now) {
    final base = _cfg.streamOcrMinInterval;
    final sessionStart = _autoSessionStartedAt;
    if (sessionStart == null) return base;
    final warmupWindow = _cfg.streamOcrScheduler.warmupWindow;
    final inWarmup = warmupWindow > Duration.zero &&
        now.difference(sessionStart) < warmupWindow;
    final awaitingFirstResult = _lastStreamRecognitionAt == null;
    if (inWarmup && awaitingFirstResult) {
      final aggressive = _cfg.streamOcrScheduler.warmupMinInterval;
      return base < aggressive ? base : aggressive;
    }
    return base;
  }

  bool _liveTextGateOk(DateTime now) {
    return autoCaptureLiveTextGateOk(
      recognized: _lastStreamRecognized,
      recognizedAt: _lastStreamRecognitionAt,
      now: now,
      frameWidth: _lastStreamFrameW,
      frameHeight: _lastStreamFrameH,
      config: _cfg,
    );
  }

  Future<void> _runStreamOcr(InputImage input, int width, int height) async {
    try {
      final r = await _recognizer!.processImage(input);
      if (!mounted) {
        return;
      }
      _lastStreamRecognized = r;
      _lastStreamRecognitionAt = DateTime.now();
      _lastStreamFrameW = width;
      _lastStreamFrameH = height;
    } catch (_) {
      if (mounted) {
        _lastStreamRecognized = null;
      }
    } finally {
      _streamOcrBusy = false;
    }
  }

  Future<void> _stopStream() async {
    final c = _controller;
    if (c != null && c.value.isStreamingImages) {
      await c.stopImageStream();
    }
    await _accelSub?.cancel();
    _accelSub = null;
  }

  /// Auto path: [_busy] is already set synchronously before this runs.
  Future<void> _capturePipelineAuto() async {
    await _capturePipeline(fromAuto: true);
  }

  Future<void> _capturePipelineManual() async {
    if (_busy) {
      return;
    }
    _busy = true;
    if (mounted) {
      setState(() {});
    }
    await _capturePipeline(fromAuto: false);
  }

  Future<void> _capturePipeline({required bool fromAuto}) async {
    final c = _controller;
    if (c == null || !c.value.isInitialized) {
      _busy = false;
      if (mounted) {
        setState(() {});
      }
      return;
    }

    debugPrint('══════════════════════════════════════════════════════');
    debugPrint('[OCR RAW TEXT]- Capture ${fromAuto ? "(auto)" : "(manual)"} — starting OCR pipeline');
    debugPrint('══════════════════════════════════════════════════════');

    await _stopStream();

    try {
      final snap = await c.takePicture();
      final path = snap.path;
      final file = File(path);
      if (!await file.exists()) {
        throw StateError('Capture file missing');
      }

      final input = InputImage.fromFilePath(path);
      final recognized = await _recognizer!.processImage(input);
      final mapped = await OcrLabelMapper.mapToFields(recognized, path);
      final fields = mapped.fields;
      final extendedRaw = OcrRawTextBuilder.build(recognized);

      // ── OCR raw-text log ─────────────────────────────────────────────
      debugPrint('------------------------------------------------------');
      debugPrint('[OCR RAW TEXT]- Length : ${extendedRaw.length} chars');
      debugPrint('[OCR RAW TEXT]- Content: "$extendedRaw"');
      debugPrint('------------------------------------------------------');

      ProductMatchResult? catalogMatch;
      String? catalogMatchError;
      try {
        catalogMatch =
            await ProductMatchService.instance.findBestMatch(extendedRaw);
      } catch (e, st) {
        catalogMatchError = e.toString();
        debugPrint('[Confidance Label%]- ProductMatchService error: $e\n$st');
      }

      if (!mounted) {
        return;
      }

      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Label read'),
          content: SingleChildScrollView(
            child: LabelReadDialogBody(
              imagePath: path,
              imageWidth: mapped.imageWidth,
              imageHeight: mapped.imageHeight,
              productRect: fields.productBoundingBox,
              rawOcrText: extendedRaw,
              productMatch: catalogMatch,
              productMatchError: catalogMatchError,
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
              child: const Text('OK'),
            ),
          ],
        ),
      );

      if (fromAuto && _autoCapture && mounted) {
        _autoEval.resetPeak();
        _goodFrames = 0;
        _autoSessionStartedAt = DateTime.now();
        await _startAutoCaptureLoop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Recognition failed: $e')),
        );
      }
      if (fromAuto && _autoCapture && mounted) {
        await _startAutoCaptureLoop();
      }
    } finally {
      _busy = false;
      if (mounted) {
        setState(() {});
      }
    }
  }

  @override
  void dispose() {
    _accelSub?.cancel();
    _accelSub = null;
    unawaited(_tearDown());
    super.dispose();
  }

  Future<void> _tearDown() async {
    try {
      await _stopStream();
    } catch (_) {}
    try {
      await _controller?.dispose();
    } catch (_) {}
    try {
      await _recognizer?.close();
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(
        body: Center(child: CircularProgressIndicator()),
      );
    }

    if (_error != null) {
      return Scaffold(
        appBar: AppBar(title: const Text('Scan')),
        body: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: SelectableText(_error!, textAlign: TextAlign.center),
          ),
        ),
      );
    }

    final c = _controller!;
    final preview = CameraPreview(c);

    final state = _autoEval.snapshot(
      _lastSharpness,
      _goodFrames,
      _liveTextGateOk(DateTime.now()),
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Scan label'),
        actions: [
          if (_busy)
            const Padding(
              padding: EdgeInsets.all(16),
              child: SizedBox(
                width: 24,
                height: 24,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      ),
      body: Stack(
        fit: StackFit.expand,
        children: [
          preview,
          Positioned.fill(
            child: IgnorePointer(
              child: Align(
                alignment: const Alignment(
                  2 * (_kLabelRoiLeft + _kLabelRoiWidth / 2) - 1,
                  2 * (_kLabelRoiTop + _kLabelRoiHeight / 2) - 1,
                ),
                child: FractionallySizedBox(
                  widthFactor: _kLabelRoiWidth,
                  heightFactor: _kLabelRoiHeight,
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      border: Border.all(
                        color: Colors.lightGreenAccent.withValues(alpha: 0.72),
                        width: 2.5,
                      ),
                      borderRadius: BorderRadius.circular(14),
                    ),
                  ),
                ),
              ),
            ),
          ),
          IgnorePointer(
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white24, width: 2),
              ),
              child: const SizedBox.expand(),
            ),
          ),
          Positioned(
            left: 24,
            right: 24,
            top: 24,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                DecoratedBox(
                  decoration: BoxDecoration(
                    color: Colors.black54,
                    borderRadius: BorderRadius.circular(8),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _autoCapture
                              ? 'Auto rules from assets/config/auto_capture_config.json · '
                                  '`[PreCapture]` logs.'
                              : 'Manual mode: tap Capture when ready.',
                          style: const TextStyle(color: Colors.white),
                        ),
                        if (_autoCapture) ...[
                          const SizedBox(height: 8),
                          Text(
                            'Sharpness: ${state.sharpness.toStringAsFixed(0)} '
                            '(${_cfg.sharpness.enabled ? 'need≥${_cfg.sharpness.minimum.toStringAsFixed(0)}' : 'check off'}) · '
                            'Motion: ${_cfg.motion.enabled ? 'on' : 'off'} · '
                            'Union≥${(_cfg.unionMinCoverFraction * 100).toStringAsFixed(0)}% · '
                            'Text gate: ${state.textGateOk ? 'yes' : 'no'} · '
                            'Streak: ${state.consecutiveGood}/${_cfg.effectiveConsecutiveRequired}',
                            style: const TextStyle(color: Colors.white70, fontSize: 12),
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
          Positioned(
            left: 0,
            right: 0,
            bottom: 32,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
              children: [
                FloatingActionButton.extended(
                  heroTag: 'manual',
                  onPressed: _busy
                      ? null
                      : () async {
                          await _capturePipelineManual();
                        },
                  icon: const Icon(Icons.camera_alt),
                  label: const Text('Capture'),
                ),
                FloatingActionButton.extended(
                  heroTag: 'auto',
                  onPressed: _busy
                      ? null
                      : () async {
                          setState(() {
                            _autoCapture = !_autoCapture;
                          });
                          if (_autoCapture) {
                            await _startAutoCaptureLoop();
                          } else {
                            await _stopStream();
                            _goodFrames = 0;
                          }
                        },
                  icon: Icon(_autoCapture ? Icons.pause : Icons.play_arrow),
                  label: Text(_autoCapture ? 'Pause auto' : 'Resume auto'),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
