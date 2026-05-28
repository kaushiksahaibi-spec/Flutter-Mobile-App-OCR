import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:camera/camera.dart';
import 'package:device_info_plus/device_info_plus.dart';
import 'package:flutter/material.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:sensors_plus/sensors_plus.dart';
import 'package:speech_to_text/speech_to_text.dart';

import 'package:label_scanner/models/product_match_result.dart';
import 'package:label_scanner/screens/scan_screen.dart'
    show
        AutoShutterEvaluator,
        laplacianEnergyCameraImage,
        pickCameraForScan;
import 'package:label_scanner/services/auto_capture_config.dart';
import 'package:label_scanner/services/auto_capture_gate.dart';
import 'package:label_scanner/services/camera_mlkit_input.dart';
import 'package:label_scanner/services/ocr_raw_text_builder.dart';
import 'package:label_scanner/services/product_match_service.dart';
import 'package:label_scanner/services/product_speech_service.dart';
import 'package:label_scanner/services/spoken_quantity_parser.dart';
import 'package:label_scanner/theme/my_trade_theme.dart';
import 'package:label_scanner/widgets/powered_by_footer.dart';

// ── Phase enum ────────────────────────────────────────────────────────────────

enum _Phase { scanning, inputQuantity, speakInput }

enum _SttPurpose { quantityOnly, speakProductName, speakQuantity }

// ── Sale screen ───────────────────────────────────────────────────────────────

class SaleScreen extends StatefulWidget {
  const SaleScreen({super.key, required this.autoCaptureConfig});

  final AutoCaptureConfig autoCaptureConfig;

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  AutoCaptureConfig get _cfg => widget.autoCaptureConfig;

  // ── Phase ──────────────────────────────────────────────────────────────────
  _Phase _phase = _Phase.scanning;
  bool _showPhoneDialog = false;

  // ── Sale data ──────────────────────────────────────────────────────────────
  final List<_SaleItem> _items = [];
  static const double _defaultUnitPrice = 25.0;
  static const double _gstRate = 0.0;

  double get _totalPrice => _items.fold(0.0, (s, i) => s + i.linePrice);
  double get _gst => _totalPrice * _gstRate;
  double get _amountToPay => _totalPrice + _gst;

  // ── Quantity-input state ───────────────────────────────────────────────────
  ProductMatchResult? _pendingProduct;
  final TextEditingController _qtyCtrl = TextEditingController();
  final TextEditingController _upCtrl =
      TextEditingController(text: _defaultUnitPrice.toStringAsFixed(2));
  final TextEditingController _speakProductCtrl = TextEditingController();
  final SpeechToText _speech = SpeechToText();
  bool _sttListening = false;
  bool _speechInitialized = false;
  bool _speakMatching = false;
  Timer? _sttTimer;
  String _lastSttRaw = '';
  int _sttSessionId = 0;
  _SttPurpose _sttPurpose = _SttPurpose.quantityOnly;
  static const Duration _quantityListenDuration = Duration(seconds: 5);
  static const Duration _speakProductListenDuration = Duration(seconds: 6);

  // ── Phone-dialog state ─────────────────────────────────────────────────────
  final TextEditingController _phoneCtrl =
      TextEditingController(text: '+91');

  // ── Camera state ────────────────────────────────────────────────────────────
  CameraController? _camCtrl;
  bool _camInitializing = true;
  bool _camBusy = false;
  String? _camError;
  bool _androidPhysical = true;
  // Whether the compact camera popup is visible over the sale screen.
  // Starts true (auto-open on arrival) and is toggled by Scan / Cancel.
  bool _cameraVisible = true;
  final AutoShutterEvaluator _autoEval = AutoShutterEvaluator();
  StreamSubscription<AccelerometerEvent>? _accelSub;
  int _goodFrames = 0;
  int _statsCounter = 0;
  RecognizedText? _lastStreamOcr;
  DateTime? _lastStreamOcrAt;
  int _streamW = 0;
  int _streamH = 0;
  bool _streamOcrBusy = false;
  DateTime? _lastStreamOcrScheduledAt;
  TextRecognizer? _recognizer;

  // ── Lifecycle ──────────────────────────────────────────────────────────────

  @override
  void initState() {
    super.initState();
    _recognizer = TextRecognizer(script: TextRecognitionScript.latin);
    unawaited(_setupCamera());
    // Pre-warm the offline Vosk engine (Phase 1 – product name).
    unawaited(ProductSpeechService.instance.initialize());
    // Pre-warm speech_to_text engine (Phase 2 – quantity).
    unawaited(_initSpeech());
  }

  Future<void> _initSpeech() async {
    try {
      _speechInitialized = await _speech.initialize(
        onError: (e) {
          debugPrint('[SPEAK STT]- engine error: $e');
          _speechInitialized = false;
          if (mounted) unawaited(_finishSTTSession());
        },
        onStatus: (s) => debugPrint('[SPEAK STT]- status: $s'),
      );
      debugPrint('[SPEAK STT]- initialized: $_speechInitialized');
    } catch (e) {
      debugPrint('[SPEAK STT]- init failed: $e');
      _speechInitialized = false;
    }
  }

  @override
  void dispose() {
    _sttTimer?.cancel();
    _qtyCtrl.dispose();
    _upCtrl.dispose();
    _speakProductCtrl.dispose();
    _phoneCtrl.dispose();
    _accelSub?.cancel();
    unawaited(_tearDown());
    super.dispose();
  }

  Future<void> _tearDown() async {
    try { await _stopStream(); } catch (_) {}
    try { await _camCtrl?.dispose(); } catch (_) {}
    try { await _recognizer?.close(); } catch (_) {}
    // Stop the Vosk mic session if Phase 1 is still active.
    try { await ProductSpeechService.instance.stopListening(); } catch (_) {}
    try {
      if (_speech.isListening) await _speech.cancel();
    } catch (_) {}
  }

  // ── Camera setup ────────────────────────────────────────────────────────────

  Future<void> _setupCamera() async {
    final status = await Permission.camera.request();
    if (!status.isGranted) {
      setState(() {
        _camInitializing = false;
        _camError = 'Camera permission is required to scan labels.';
      });
      return;
    }
    try {
      final cameras = await availableCameras();
      final selected = await pickCameraForScan(cameras);

      if (Platform.isAndroid) {
        final info = await DeviceInfoPlugin().androidInfo;
        _androidPhysical = info.isPhysicalDevice;
      }

      final ctrl = CameraController(
        selected,
        // High resolution gives ML Kit the most detail to read label text.
        ResolutionPreset.high,
        enableAudio: false,
        // yuv420 is the Camera2-native planar format. Used only for the live
        // preview stream (sharpness + readiness badge). takePicture() always
        // saves a full-resolution JPEG regardless of this setting.
        imageFormatGroup: Platform.isAndroid
            ? ImageFormatGroup.yuv420
            : ImageFormatGroup.bgra8888,
      );
      await ctrl.initialize();

      // Continuous autofocus during preview so the camera tracks the label.
      // Focus is locked right before takePicture() for a sharp still capture.
      await ctrl.setFocusMode(FocusMode.auto);

      // Bias focus/exposure toward the centre of the scan area.
      if (Platform.isAndroid && _androidPhysical) {
        try {
          await ctrl.setFocusPoint(const Offset(0.5, 0.42));
          await ctrl.setExposurePoint(const Offset(0.5, 0.42));
        } catch (_) {}
      }

      if (!mounted) {
        await ctrl.dispose();
        return;
      }

      setState(() {
        _camCtrl = ctrl;
        _camInitializing = false;
        _camError = null;
      });
      _startStream();
    } catch (e) {
      setState(() {
        _camInitializing = false;
        _camError = 'Could not open camera: $e';
      });
    }
  }

  void _startStream() {
    final c = _camCtrl;
    if (c == null || !c.value.isInitialized) return;
    if (c.value.isStreamingImages) return;

    _autoEval.resetPeak();
    _goodFrames = 0;
    _lastStreamOcr = null;
    _lastStreamOcrAt = null;
    _streamOcrBusy = false;
    _lastStreamOcrScheduledAt = null;

    _accelSub?.cancel();
    _accelSub = accelerometerEventStream().listen((e) {
      _autoEval.addAccelerometerSample(e.x, e.y, e.z);
    });

    c.startImageStream((CameraImage image) {
      if (!mounted || _camBusy) return;

      final now = DateTime.now();
      final minGap = _cfg.streamOcrMinInterval;
      if (!_streamOcrBusy &&
          (_lastStreamOcrScheduledAt == null ||
              now.difference(_lastStreamOcrScheduledAt!) >= minGap)) {
        final input = mlKitInputFromCameraImage(image, c);
        if (input != null) {
          _streamOcrBusy = true;
          _lastStreamOcrScheduledAt = now;
          unawaited(_runStreamOcr(input, image.width, image.height));
        }
      }

      final sharp = laplacianEnergyCameraImage(image);

      final textGate = autoCaptureLiveTextGateOk(
        recognized: _lastStreamOcr,
        recognizedAt: _lastStreamOcrAt,
        now: now,
        frameWidth: _streamW,
        frameHeight: _streamH,
        config: _cfg,
      );

      _goodFrames = _autoEval.evaluateFrameWithSharpness(
        config: _cfg,
        sharpness: sharp,
        priorGoodCount: _goodFrames,
        textPresenceGate: textGate,
      );

      _statsCounter++;
      if (_statsCounter % 8 == 0 && mounted) {
        setState(() {});
      }
    });
  }

  Future<void> _runStreamOcr(
      InputImage input, int width, int height) async {
    try {
      final r = await _recognizer!.processImage(input);
      if (!mounted) return;
      _lastStreamOcr = r;
      _lastStreamOcrAt = DateTime.now();
      _streamW = width;
      _streamH = height;
    } catch (_) {
      if (mounted) _lastStreamOcr = null;
    } finally {
      _streamOcrBusy = false;
    }
  }

  Future<void> _stopStream() async {
    final c = _camCtrl;
    if (c != null && c.value.isStreamingImages) {
      await c.stopImageStream();
    }
    await _accelSub?.cancel();
    _accelSub = null;
  }

  /// Resets focus to continuous-auto and restarts the live preview stream.
  /// Call this whenever the capture flow ends and the UI returns to scanning.
  void _resumeToScanning() {
    // Restore continuous autofocus for the next label before starting stream.
    _camCtrl?.setFocusMode(FocusMode.auto).catchError((_) {});
    _startStream();
  }

  /// Waits for any in-flight stream OCR to finish, up to [timeoutMs].
  Future<void> _drainStreamOcr({int timeoutMs = 500}) async {
    final deadline = DateTime.now().add(Duration(milliseconds: timeoutMs));
    while (_streamOcrBusy && DateTime.now().isBefore(deadline)) {
      await Future<void>.delayed(const Duration(milliseconds: 30));
    }
  }

  // ── Capture pipeline ─────────────────────────────────────────────────────

  Future<void> _onCapture() async {
    if (_camBusy) return;
    final c = _camCtrl;
    if (c == null || !c.value.isInitialized) return;

    debugPrint('══════════════════════════════════════════════════════');
    debugPrint('[OCR RAW TEXT]- Capture button pressed — starting OCR pipeline');
    debugPrint('══════════════════════════════════════════════════════');

    setState(() => _camBusy = true);

    // Snapshot the last-good stream OCR now, before we stop the stream.
    // We use it as a fallback in case the still-capture frame is blank.
    final fallbackOcr = _lastStreamOcr;

    try {
      // 1. Stop the image stream and drain any in-flight stream OCR.
      await _stopStream();
      await _drainStreamOcr();

      // 2. Lock focus so the still image is sharp.
      //    We do this AFTER stopping the stream (no competing frames) and
      //    BEFORE the Camera2 reconfigure delay so the lens has time to settle.
      try {
        await c.setFocusMode(FocusMode.locked);
      } catch (_) {}

      // 3. Give Camera2 ~350 ms to fully reconfigure streaming → still-capture
      //    and let the locked focus position stabilise.
      await Future<void>.delayed(const Duration(milliseconds: 350));

      final snap = await c.takePicture();
      final path = snap.path;

      final input = InputImage.fromFilePath(path);
      final recognized = await _recognizer!.processImage(input);
      var rawText = OcrRawTextBuilder.build(recognized);

      // 3. If still-capture returned nothing, fall back to the last stream OCR.
      if (rawText.isEmpty && fallbackOcr != null) {
        debugPrint('[Confidance Label%]- Still-capture OCR empty — '
            'using last stream OCR frame as fallback.');
        rawText = OcrRawTextBuilder.build(fallbackOcr);
      }

      // ── OCR raw-text log ─────────────────────────────────────────────
      debugPrint('------------------------------------------------------');
      debugPrint('[OCR RAW TEXT]- Length : ${rawText.length} chars');
      debugPrint('[OCR RAW TEXT]- Content: "$rawText"');
      debugPrint('------------------------------------------------------');

      ProductMatchResult? match;
      try {
        match = await ProductMatchService.instance.findBestMatch(rawText);
      } catch (e, st) {
        debugPrint('[Confidance Label%]- ProductMatchService error: $e\n$st');
      }

      if (!mounted) return;

      if (match == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
                'No matching product found. Try again with better lighting.'),
          ),
        );
        _resumeToScanning();
        return;
      }

      _goToQuantityInput(match);
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Scan failed: $e')),
        );
        _resumeToScanning();
      }
    } finally {
      if (mounted) setState(() => _camBusy = false);
    }
  }

  // ── Phase transitions ────────────────────────────────────────────────────

  void _goToQuantityInput(ProductMatchResult match) {
    _pendingProduct = match;
    _qtyCtrl.text = '';
    _upCtrl.text = _defaultUnitPrice.toStringAsFixed(2);
    setState(() {
      _cameraVisible = false; // close popup — sale screen comes into view
      _phase = _Phase.inputQuantity;
    });
    unawaited(_startSTT(purpose: _SttPurpose.quantityOnly));
  }

  void _openSpeakPopup() {
    unawaited(_stopStream());
    _speakProductCtrl.clear();
    _qtyCtrl.clear();
    _upCtrl.text = _defaultUnitPrice.toStringAsFixed(2);
    _pendingProduct = null;
    setState(() {
      _cameraVisible = false;
      _phase = _Phase.speakInput;
    });
    unawaited(_startVoskPhase1());
  }

  void _restartSpeakCycle() {
    if (_sttListening || _speakMatching) return;
    _speakProductCtrl.clear();
    _qtyCtrl.clear();
    _pendingProduct = null;
    unawaited(_startVoskPhase1());
  }

  Future<void> _cancelSpeakQuantityListening() async {
    await _stopSTT();
    if (!mounted) return;
    setState(() {
      _speakProductCtrl.clear();
      _qtyCtrl.clear();
      _pendingProduct = null;
    });
  }

  void _onSpeakMicTap() {
    if (_speakMatching) return;

    if (_sttListening && _sttPurpose == _SttPurpose.speakQuantity) {
      unawaited(_cancelSpeakQuantityListening());
      return;
    }

    if (_sttListening) return;

    _restartSpeakCycle();
  }

  String _speakMicStatusText() {
    if (_speakMatching) return 'Matching product…';
    if (_sttListening) {
      switch (_sttPurpose) {
        case _SttPurpose.speakProductName:
          return 'Listening Product Details';
        case _SttPurpose.speakQuantity:
          return 'Listening Product Quantity - Tap To Stop';
        case _SttPurpose.quantityOnly:
          return 'Listening…';
      }
    }
    return 'Tap To Provide Product & Quantity.';
  }

  Future<void> _onSpeakDone() async {
    await _stopSTT();

    final qty = _qtyCtrl.text.trim();
    if (qty.isEmpty) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a quantity.')),
      );
      return;
    }

    var product = _pendingProduct;
    if (product == null) {
      final query = _speakProductCtrl.text.trim();
      if (query.isEmpty) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Please enter product details.')),
        );
        return;
      }
      try {
        product = await ProductMatchService.instance.findBestMatch(query);
      } catch (e, st) {
        debugPrint('[Confidance Label%]- ProductMatchService error: $e\n$st');
      }
      if (!mounted) return;
      if (product == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text('No matching product found. Try again or edit product name.'),
          ),
        );
        return;
      }
    }

    if (!mounted) return;

    final up = double.tryParse(_upCtrl.text.trim()) ?? _defaultUnitPrice;
    final displayName = _buildDisplayName(product);
    setState(() {
      _items.add(_SaleItem(
        displayName: displayName,
        qty: qty,
        unitPrice: up,
      ));
      _pendingProduct = null;
      _speakProductCtrl.clear();
      _cameraVisible = false;
      _phase = _Phase.scanning;
    });
  }

  void _onQuantityDone() {
    unawaited(_stopSTT());
    final qty = _qtyCtrl.text.trim();
    if (qty.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Please enter a quantity.')),
      );
      return;
    }
    final up =
        double.tryParse(_upCtrl.text.trim()) ?? _defaultUnitPrice;
    final product = _pendingProduct!;
    final displayName = _buildDisplayName(product);
    setState(() {
      _items.add(_SaleItem(
        displayName: displayName,
        qty: qty,
        unitPrice: up,
      ));
      _pendingProduct = null;
      _cameraVisible = false; // user sees updated item list; taps Scan to continue
      _phase = _Phase.scanning;
    });
    // Stream is already stopped from the capture; don't restart until Scan tapped.
  }

  void _onCancelToScanning() {
    unawaited(_stopSTT());
    setState(() {
      _pendingProduct = null;
      _speakProductCtrl.clear();
      _cameraVisible = false;
      _phase = _Phase.scanning;
      _showPhoneDialog = false;
    });
    // Stream is already stopped from the capture; no restart needed here.
  }

  String _buildDisplayName(ProductMatchResult m) {
    final parts = <String>[m.companyName, m.productName];
    if (m.quantity.trim().isNotEmpty) parts.add(m.quantity.trim());
    return parts.join(' - ');
  }

  // ── STT (quantity popup + speak popup) ───────────────────────────────────

  Duration _listenDurationFor(_SttPurpose purpose) {
    switch (purpose) {
      case _SttPurpose.speakProductName:
        return _speakProductListenDuration;
      case _SttPurpose.quantityOnly:
      case _SttPurpose.speakQuantity:
        return _quantityListenDuration;
    }
  }

  _Phase _expectedPhaseFor(_SttPurpose purpose) {
    switch (purpose) {
      case _SttPurpose.speakProductName:
      case _SttPurpose.speakQuantity:
        return _Phase.speakInput;
      case _SttPurpose.quantityOnly:
        return _Phase.inputQuantity;
    }
  }

  // ── Phase 1: Vosk product-name recognition ──────────────────────────────

  /// Starts the Vosk offline ASR engine to listen for a product name.
  ///
  /// - Grammar-restricted: the engine can only hear phrases from the
  ///   pre-loaded product catalog vocabulary.
  /// - The first final result fires [_applySpeakProductSTTResult] immediately.
  /// - A 6-second timeout fires the same handler if no speech is detected.
  /// - Phase 2 (quantity) continues to use [speech_to_text] unchanged.
  Future<void> _startVoskPhase1() async {
    if (_phase != _Phase.speakInput || !mounted || _sttListening) return;

    _sttPurpose = _SttPurpose.speakProductName;
    _lastSttRaw = '';
    final sessionId = ++_sttSessionId;
    setState(() => _sttListening = true);

    // Ensure Vosk is ready; re-initialize if a previous run failed.
    if (!ProductSpeechService.instance.isInitialized) {
      await ProductSpeechService.instance.initialize();
    }
    if (!ProductSpeechService.instance.isInitialized || !mounted) {
      setState(() => _sttListening = false);
      return;
    }

    final micStatus = await Permission.microphone.request();
    if (!micStatus.isGranted) {
      if (mounted) setState(() => _sttListening = false);
      return;
    }

    // Guard: prevents double-applying results if both the timer and onResult
    // fire at the same instant.
    bool resultConsumed = false;

    Future<void> applyResult(String raw) async {
      if (resultConsumed || sessionId != _sttSessionId || !mounted) return;
      resultConsumed = true;
      _sttTimer?.cancel();
      _sttTimer = null;
      await ProductSpeechService.instance.stopListening();
      _lastSttRaw = raw;
      if (mounted) unawaited(_applySpeakProductSTTResult());
    }

    await ProductSpeechService.instance.startListening(
      onResult: (raw) => unawaited(applyResult(raw)),
      onError: () {
        if (sessionId != _sttSessionId || !mounted) return;
        setState(() => _sttListening = false);
      },
    );

    // Fallback timeout — apply whatever partial was heard (or empty → idle).
    _sttTimer?.cancel();
    _sttTimer = Timer(_speakProductListenDuration, () {
      unawaited(applyResult(_lastSttRaw));
    });
  }

  Future<void> _scheduleSpeakQuantityListening() async {
    // Give the platform speech engine time to fully release the Phase-1
    // session before opening a new listen window for quantity.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    if (!mounted || _phase != _Phase.speakInput) return;
    await _startSTT(purpose: _SttPurpose.speakQuantity);
  }

  Future<void> _startSTT({required _SttPurpose purpose}) async {
    if (_phase != _expectedPhaseFor(purpose) || !mounted || _sttListening) {
      return;
    }

    await _stopSTT(resetListeningFlag: false, useCancel: false);

    _sttPurpose = purpose;
    _lastSttRaw = '';
    final sessionId = ++_sttSessionId;
    setState(() => _sttListening = true);

    final duration = _listenDurationFor(purpose);
    final listenMode = (purpose == _SttPurpose.speakQuantity ||
            purpose == _SttPurpose.quantityOnly)
        ? ListenMode.confirmation
        : ListenMode.dictation;

    try {
      // Re-initialize if a previous session left the engine broken.
      if (!_speechInitialized) {
        await _initSpeech();
      }

      if (!_speechInitialized || !mounted) {
        setState(() => _sttListening = false);
        return;
      }

      final micStatus = await Permission.microphone.request();
      if (!micStatus.isGranted) {
        if (mounted) setState(() => _sttListening = false);
        return;
      }

      // Cast through dynamic: speech_to_text's listen() can return null on
      // certain Android builds despite its Future<bool> signature.
      // Treating null as false prevents a hard TypeError crash.
      final dynamic listenResult = await (_speech.listen(
        onResult: (result) {
          _lastSttRaw = result.recognizedWords;
          if (result.finalResult && mounted) {
            setState(() {});
          }
        },
        listenFor: duration + const Duration(seconds: 1),
        pauseFor: duration + const Duration(seconds: 1),
        listenOptions: SpeechListenOptions(
          listenMode: listenMode,
          partialResults: true,
          onDevice: true,
          cancelOnError: true,
        ),
      ) as dynamic);

      // On some Android builds listen() returns null while the session has
      // already started (confirmed by status: listening callback).
      // Only an explicit false means the session truly failed to start.
      debugPrint('[SPEAK STT]- listen() returned $listenResult for $purpose');
      if (listenResult == false) {
        debugPrint('[SPEAK STT]- listen() returned false — resetting engine');
        _speechInitialized = false;
        if (mounted) setState(() => _sttListening = false);
        return;
      }

      _sttTimer?.cancel();
      _sttTimer = Timer(duration, () {
        unawaited(_finishSTTSession(expectedSessionId: sessionId));
      });
    } catch (e, st) {
      debugPrint('[SPEAK STT]- listen failed for $purpose: $e\n$st');
      _speechInitialized = false;
      if (mounted) setState(() => _sttListening = false);
    }
  }

  Future<void> _finishSTTSession({int? expectedSessionId}) async {
    if (expectedSessionId != null && expectedSessionId != _sttSessionId) {
      return;
    }

    _sttTimer?.cancel();
    _sttTimer = null;

    try {
      if (_speech.isListening) await _speech.stop();
    } catch (_) {}

    // Allow the platform to deliver the final recognition result.
    await Future<void>.delayed(const Duration(milliseconds: 200));

    if (!mounted) return;

    switch (_sttPurpose) {
      case _SttPurpose.quantityOnly:
        await _applyQuantitySTTResult();
      case _SttPurpose.speakProductName:
        await _applySpeakProductSTTResult();
      case _SttPurpose.speakQuantity:
        await _applySpeakQuantitySTTResult();
    }
  }

  Future<void> _applyQuantitySTTResult() async {
    if (_phase != _Phase.inputQuantity) return;

    final numeric = SpokenQuantityParser.toNumericOnly(_lastSttRaw);
    setState(() {
      _sttListening = false;
      if (numeric.isNotEmpty) {
        _qtyCtrl.text = numeric;
      }
    });
  }

  Future<void> _applySpeakProductSTTResult() async {
    if (_phase != _Phase.speakInput) return;

    final raw = _lastSttRaw.trim();
    debugPrint('------------------------------------------------------');
    debugPrint('[SPEAK STT]- Product raw: "$raw"');
    debugPrint('------------------------------------------------------');

    if (raw.isEmpty) {
      setState(() => _sttListening = false);
      return;
    }

    setState(() {
      _sttListening = false;
      _speakMatching = true;
    });

    ProductMatchResult? match;
    try {
      match = await ProductMatchService.instance.findBestMatch(raw);
    } catch (e, st) {
      debugPrint('[Confidance Label%]- ProductMatchService error: $e\n$st');
    }

    if (!mounted || _phase != _Phase.speakInput) return;

    if (match != null) {
      final matched = match;
      setState(() {
        _speakMatching = false;
        _pendingProduct = matched;
        _speakProductCtrl.text = _buildDisplayName(matched);
      });
      unawaited(_scheduleSpeakQuantityListening());
      return;
    }

    setState(() {
      _speakMatching = false;
      _pendingProduct = null;
      _speakProductCtrl.text = raw;
    });

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text(
          'No matching product found. Tap mic to try again or edit product name.',
        ),
      ),
    );
  }

  Future<void> _applySpeakQuantitySTTResult() async {
    if (_phase != _Phase.speakInput) return;

    final numeric = SpokenQuantityParser.toNumericOnly(_lastSttRaw);
    debugPrint('------------------------------------------------------');
    debugPrint('[SPEAK STT]- Quantity raw: "$_lastSttRaw"');
    debugPrint('[SPEAK STT]- Quantity numeric: "$numeric"');
    debugPrint('------------------------------------------------------');

    setState(() {
      _sttListening = false;
      if (numeric.isNotEmpty) {
        _qtyCtrl.text = numeric;
      }
    });
  }

  Future<void> _stopSTT({
    bool resetListeningFlag = true,
    bool useCancel = true,
  }) async {
    _sttTimer?.cancel();
    _sttTimer = null;
    _sttSessionId++;

    // If Phase 1 (Vosk) was active, stop it.
    if (_sttPurpose == _SttPurpose.speakProductName) {
      try {
        await ProductSpeechService.instance.stopListening();
      } catch (_) {}
    }

    // Stop speech_to_text for Phase 2 / quantityOnly.
    try {
      if (_speech.isListening) {
        if (useCancel) {
          await _speech.cancel();
        } else {
          await _speech.stop();
        }
      }
    } catch (_) {}

    if (resetListeningFlag && mounted) {
      setState(() {
        _sttListening = false;
        _speakMatching = false;
      });
    }
  }

  // ── Submit / billing ─────────────────────────────────────────────────────

  void _onSubmit() {
    if (_items.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add at least one product before submitting.')),
      );
      return;
    }
    setState(() => _showPhoneDialog = true);
  }

  void _onPhoneDone() {
    _finalizeBilling();
  }

  void _onPhoneSkip() {
    _finalizeBilling();
  }

  void _finalizeBilling() {
    setState(() {
      _showPhoneDialog = false;
    });
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Billing Processed successfully'),
        duration: Duration(seconds: 3),
        backgroundColor: Colors.green,
      ),
    );
    Future.delayed(const Duration(seconds: 1), () {
      if (mounted) {
        unawaited(_stopStream());
        _items.clear();
        _phoneCtrl.text = '+91';
        setState(() {
          _phase = _Phase.scanning;
          _cameraVisible = false;
        });
      }
    });
  }

  // ── Camera popup helpers ──────────────────────────────────────────────────

  /// True once enough good frames have accumulated — used to turn the popup
  /// border green so the user knows the frame is scan-ready.
  bool get _readyGreen =>
      _goodFrames >= max(1, _cfg.effectiveConsecutiveRequired ~/ 2);

  /// Opens the camera popup and (re-)starts the live stream.
  void _openCameraPopup() {
    setState(() => _cameraVisible = true);
    _camCtrl?.setFocusMode(FocusMode.auto).catchError((_) {});
    _startStream();
  }

  /// Closes the camera popup and stops the live stream.
  void _closeCameraPopup() {
    unawaited(_stopStream());
    setState(() => _cameraVisible = false);
  }

  // ── Build ─────────────────────────────────────────────────────────────────

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.scaffold,
      // StackFit.expand gives the Column tight constraints so that
      // Expanded children (camera box) receive a bounded height.
      body: Stack(
        fit: StackFit.expand,
        children: [
          // ── Base layer: sale screen (always visible) ──────────────────
          Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              _buildHeader(),
              Expanded(child: _buildBody()),
              const Center(child: PoweredByFooter()),
            ],
          ),
          // ── Camera popup overlay (scanning phase only) ────────────────
          // Floats over the sale screen.  Compact and fully on-screen so
          // Capture is always visible — no scrolling required.
          if (_phase == _Phase.scanning && _cameraVisible)
            _buildCameraPopupOverlay(),
          // ── Quantity input popup (after product match) ────────────────
          if (_phase == _Phase.inputQuantity)
            _buildQuantityInputPopupOverlay(),
          if (_phase == _Phase.speakInput)
            _buildSpeakInputPopupOverlay(),
          // ── Phone-number dialog ───────────────────────────────────────
          if (_showPhoneDialog) _buildPhoneOverlay(),
        ],
      ),
    );
  }

  // ── Header ────────────────────────────────────────────────────────────────

  Widget _buildHeader() {
    return Container(
      color: AppColors.gold,
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 20, 14),
          child: Row(
            children: [
              IconButton(
                icon: const Icon(Icons.arrow_back_ios_new_rounded,
                    color: AppColors.textDark, size: 20),
                onPressed: () => Navigator.of(context).pop(),
              ),
              Expanded(
                child: RichText(
                  text: const TextSpan(
                    children: [
                      TextSpan(
                        text: 'My ',
                        style: TextStyle(
                          color: AppColors.textDark,
                          fontSize: 20,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w400,
                        ),
                      ),
                      TextSpan(
                        text: 'Trade',
                        style: TextStyle(
                          color: AppColors.textDark,
                          fontSize: 20,
                          fontWeight: FontWeight.w900,
                        ),
                      ),
                    ],
                  ),
                  textAlign: TextAlign.right,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  // ── Body router ───────────────────────────────────────────────────────────

  Widget _buildBody() {
    // Billing table is always visible; quantity/camera inputs are popups.
    return _buildScanningPhase();
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SCANNING PHASE  (Screen-01 / Screen-04)
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildScanningPhase() {
    // Camera preview lives in a popup overlay.  This layout keeps the billing
    // table header, totals, and Submit/Cancel fixed while the item rows scroll.
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        // ── Scrollable billing table (header stays fixed inside the card) ──
        Expanded(child: _SaleTableCard(items: _items)),
        // Scan | Speak row
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              _CtaBtn(
                icon: Icons.qr_code_scanner_rounded,
                label: 'Scan',
                // Disabled while any popup is open.
                onPressed: (_phase != _Phase.scanning || _cameraVisible)
                    ? null
                    : _openCameraPopup,
              ),
              const SizedBox(width: 10),
              _CtaBtn(
                icon: Icons.mic_rounded,
                label: 'Speak',
                onPressed: (_phase != _Phase.scanning || _cameraVisible)
                    ? null
                    : _openSpeakPopup,
              ),
            ],
          ),
        ),
        // Totals — always visible at the bottom
        _TotalsSection(
          totalPrice: _totalPrice,
          gst: _gst,
          amountToPay: _amountToPay,
        ),
        // Submit / Cancel — always visible at the bottom
        _BottomActionRow(
          onSubmit: _onSubmit,
          onCancel: () => Navigator.of(context).pop(),
        ),
        const SizedBox(height: 6),
      ],
    );
  }

  /// Returns the raw camera content widget (placeholder or live preview).
  /// Sizing, padding, and clipping are all handled by the caller.
  // ══════════════════════════════════════════════════════════════════════════
  // CAMERA POPUP OVERLAY
  // Floats over the scanning phase.  The popup is compact and fully fits on
  // screen on any device so Capture is always visible without scrolling.
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildCameraPopupOverlay() {
    final mq = MediaQuery.of(context);
    final screenH = mq.size.height;
    final screenW = mq.size.width;

    // ── Responsive sizing (device class + orientation) ────────────────────
    // "Tablet" = shortest physical side >= 600 dp (reliable in both
    // portrait and landscape orientations for 7"+ devices).
    final shortestSide = min(screenW, screenH);
    final isTablet = shortestSide >= 600;
    final isLandscape = screenW > screenH;

    // ── Compute cardW and maxCamH per device/orientation ─────────────────
    //
    // Key rule: the camera preview must stay PORTRAIT-shaped (taller than
    // wide) on all devices so product labels are framed naturally.
    //
    // In LANDSCAPE mode the screen HEIGHT is the tight resource.  We must
    // derive the popup WIDTH from the available height — not the other way
    // around — so the 3:4 camera area fits without becoming a square.
    //
    // In PORTRAIT mode width is the tight resource, so we cap cardW as a
    // fraction of screenW and let height grow naturally up to a safe limit.
    double cardW;
    double maxCamH;

    if (isTablet && isLandscape) {
      // ── Tablet · landscape ──────────────────────────────────────────────
      // Height-first approach: use 72 % of screen height as camera height,
      // then back-calculate the card width via the 3:4 ratio.
      // e.g. 800 px tall → camH = 576 → camW = 432 → cardW = 456
      // Result: camera area is exactly 3:4 portrait regardless of tab size.
      maxCamH = screenH * 0.72;
      final naturalCamW = maxCamH * 3.0 / 4.0; // 3:4 ↔ camW = camH × ¾
      cardW = min(naturalCamW + 24.0, 560.0);   // +24 for 12 dp pad each side
    } else if (isTablet) {
      // ── Tablet · portrait ───────────────────────────────────────────────
      // Width-first: 60 % of screen width, natural 3:4 height if it fits.
      maxCamH = screenH * 0.62;
      cardW = min(screenW * 0.60, 580.0);
    } else {
      // ── Phone · any orientation ─────────────────────────────────────────
      // 88 % of current screen width; 50 % height cap keeps Capture visible.
      maxCamH = screenH * 0.50;
      cardW = min(screenW * 0.88, 400.0);
    }

    // Inner camera width = card width minus 12 dp padding on each side.
    final camW = cardW - 24.0;
    // Use the natural 3:4 portrait height unless it exceeds the cap.
    final camH = min(camW * 4.0 / 3.0, maxCamH);

    final borderColor = _readyGreen ? Colors.greenAccent : AppColors.gold;

    return GestureDetector(
      // Tap on the semi-transparent backdrop to dismiss (optional convenience).
      onTap: () {}, // absorbs taps — Cancel button handles explicit dismiss
      behavior: HitTestBehavior.opaque,
      child: DecoratedBox(
        decoration: const BoxDecoration(color: Color(0xAA000000)),
        child: Center(
          child: Material(
            color: Colors.transparent,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              width: cardW,
              decoration: BoxDecoration(
                color: const Color(0xFF12123A), // deep navy
                borderRadius: BorderRadius.circular(18),
                border: Border.all(color: borderColor, width: 2.5),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black54,
                    blurRadius: 24,
                    offset: Offset(0, 8),
                  ),
                ],
              ),
              padding: const EdgeInsets.all(12),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // ── Camera preview area ─────────────────────────────────
                  ClipRRect(
                    borderRadius: BorderRadius.circular(10),
                    child: SizedBox(
                      width: camW,
                      height: camH,
                      child: _buildCameraContent(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // ── Capture + Cancel ────────────────────────────────────
                  Row(
                    children: [
                      Expanded(
                        child: _CaptureButton(
                          busy: _camBusy || _camInitializing,
                          onPressed: _onCapture,
                        ),
                      ),
                      const SizedBox(width: 16),
                      _CancelLink(onPressed: _closeCameraPopup),
                    ],
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildCameraContent() {
    if (_camInitializing) {
      return const _CameraPlaceholder(label: 'Initialising camera…');
    }
    if (_camError != null) {
      return _CameraPlaceholder(label: _camError!, isError: true);
    }
    return _buildCameraPreview();
  }

  Widget _buildCameraPreview() {
    final ctrl = _camCtrl!;
    final borderColor = _readyGreen ? Colors.greenAccent : Colors.white54;

    // ── Camera texture ──────────────────────────────────────────────────────
    // previewSize is the sensor's native landscape resolution (e.g. 1920×1080).
    // In portrait the effective display size has width/height swapped: 1080×1920.
    // SizedBox gives the CameraPreview those tight portrait-oriented constraints,
    // overriding its internal AspectRatio so the Texture fills the box exactly.
    //
    // FittedBox(BoxFit.cover) then scales that portrait texture to fill the
    // outer 3:4 scan window.  Parts outside the window are center-cropped by
    // the parent ClipRRect — exactly how Google Lens / barcode scanners work.
    // No stretching, no squishing; only a clean center crop.
    final previewSize = ctrl.value.previewSize;
    final Widget cameraFeed = previewSize == null
        ? CameraPreview(ctrl) // safe fallback before size is known
        : FittedBox(
            fit: BoxFit.cover,
            clipBehavior: Clip.hardEdge,
            child: SizedBox(
              // Swap width↔height: sensor is landscape, display is portrait.
              width: previewSize.height,
              height: previewSize.width,
              child: CameraPreview(ctrl),
            ),
          );

    return Stack(
      fit: StackFit.expand,
      children: [
        // Camera feed (cover-fit, center-cropped)
        cameraFeed,
        // ROI bounding box overlay
        IgnorePointer(
          child: Align(
            alignment: const Alignment(
              2 * (0.12 + 0.76 / 2) - 1,
              2 * (0.18 + 0.54 / 2) - 1,
            ),
            child: FractionallySizedBox(
              widthFactor: 0.76,
              heightFactor: 0.54,
              child: AnimatedContainer(
                duration: const Duration(milliseconds: 300),
                decoration: BoxDecoration(
                  border: Border.all(
                    color: borderColor,
                    width: _readyGreen ? 3 : 2,
                  ),
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
          ),
        ),
        // Busy spinner
        if (_camBusy)
          const ColoredBox(
            color: Colors.black45,
            child: Center(
              child: CircularProgressIndicator(color: Colors.white),
            ),
          ),
        // Green indicator badge
        if (_readyGreen)
          Positioned(
            right: 10,
            top: 10,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
              decoration: BoxDecoration(
                color: Colors.green.shade700,
                borderRadius: BorderRadius.circular(12),
              ),
              child: const Text(
                '● Ready',
                style: TextStyle(
                    color: Colors.white,
                    fontSize: 12,
                    fontWeight: FontWeight.w700),
              ),
            ),
          ),
      ],
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SELECT PRODUCT PHASE  (Screen-02)
  // ══════════════════════════════════════════════════════════════════════════

  // ══════════════════════════════════════════════════════════════════════════
  // QUANTITY INPUT POPUP  (Screen-03)
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildQuantityInputPopupOverlay() {
    final mq = MediaQuery.of(context);
    final screenW = mq.size.width;
    final screenH = mq.size.height;
    final shortestSide = min(screenW, screenH);
    final isTablet = shortestSide >= 600;
    final isLandscape = screenW > screenH;

    final cardW = isTablet
        ? min(isLandscape ? screenH * 0.62 : screenW * 0.58, 520.0)
        : min(screenW * 0.88, 400.0);

    final borderColor =
        _sttListening ? AppColors.cta : AppColors.gold;

    return Positioned.fill(
      child: GestureDetector(
        onTap: () {}, // absorb backdrop taps — Cancel dismisses explicitly
        behavior: HitTestBehavior.opaque,
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xAA000000)),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 24, 16, mq.viewInsets.bottom + 24),
              child: Material(
                color: Colors.white,
                elevation: 12,
                shadowColor: AppColors.shadowColor,
                borderRadius: BorderRadius.circular(18),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: cardW,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor, width: 2.5),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      // Mic icon
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        width: _sttListening ? 100 : 88,
                        height: _sttListening ? 100 : 88,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _sttListening
                              ? AppColors.cta.withValues(alpha: 0.15)
                              : AppColors.gold.withValues(alpha: 0.20),
                          border: Border.all(
                            color: _sttListening ? AppColors.cta : AppColors.gold,
                            width: 3,
                          ),
                        ),
                        child: GestureDetector(
                          onTap: _sttListening
                              ? null
                              : () => unawaited(
                                    _startSTT(purpose: _SttPurpose.quantityOnly),
                                  ),
                          child: Icon(
                            _sttListening ? Icons.mic : Icons.mic_none_rounded,
                            size: 44,
                            color:
                                _sttListening ? AppColors.cta : AppColors.textDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        _sttListening
                            ? 'Listening…'
                            : 'Tap & Say Quantity',
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 16),
                      Text(
                        _sttListening
                            ? '…'
                            : (_qtyCtrl.text.isEmpty ? '—' : _qtyCtrl.text),
                        style: const TextStyle(
                          fontSize: 32,
                          fontWeight: FontWeight.w900,
                          color: AppColors.textDark,
                          letterSpacing: 1,
                        ),
                      ),
                      const SizedBox(height: 20),
                      _InputField(
                        controller: _qtyCtrl,
                        label: 'Quantity & Unit (e.g. 2 pc, 5 KG)',
                        keyboardType: TextInputType.text,
                      ),
                      const SizedBox(height: 12),
                      _InputField(
                        controller: _upCtrl,
                        label: 'Unit Price',
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: _CaptureButton(
                              label: 'Done',
                              icon: Icons.check_rounded,
                              busy: false,
                              onPressed: _onQuantityDone,
                            ),
                          ),
                          const SizedBox(width: 16),
                          _CancelLink(onPressed: _onCancelToScanning),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // SPEAK INPUT POPUP  (product + quantity via STT)
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildSpeakInputPopupOverlay() {
    final mq = MediaQuery.of(context);
    final screenW = mq.size.width;
    final screenH = mq.size.height;
    final shortestSide = min(screenW, screenH);
    final isTablet = shortestSide >= 600;
    final isLandscape = screenW > screenH;

    final cardW = isTablet
        ? min(isLandscape ? screenH * 0.62 : screenW * 0.58, 520.0)
        : min(screenW * 0.88, 400.0);

    final borderColor =
        _sttListening ? AppColors.cta : AppColors.gold;
    final statusText = _speakMicStatusText();

    return Positioned.fill(
      child: GestureDetector(
        onTap: () {},
        behavior: HitTestBehavior.opaque,
        child: DecoratedBox(
          decoration: const BoxDecoration(color: Color(0xAA000000)),
          child: Center(
            child: SingleChildScrollView(
              padding: EdgeInsets.fromLTRB(16, 24, 16, mq.viewInsets.bottom + 24),
              child: Material(
                color: Colors.white,
                elevation: 12,
                shadowColor: AppColors.shadowColor,
                borderRadius: BorderRadius.circular(18),
                child: AnimatedContainer(
                  duration: const Duration(milliseconds: 250),
                  width: cardW,
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    border: Border.all(color: borderColor, width: 2.5),
                  ),
                  padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      AnimatedContainer(
                        duration: const Duration(milliseconds: 400),
                        width: _sttListening ? 100 : 88,
                        height: _sttListening ? 100 : 88,
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: _sttListening
                              ? AppColors.cta.withValues(alpha: 0.15)
                              : AppColors.gold.withValues(alpha: 0.20),
                          border: Border.all(
                            color: _sttListening ? AppColors.cta : AppColors.gold,
                            width: 3,
                          ),
                        ),
                        child: GestureDetector(
                          onTap: _speakMatching
                              ? null
                              : (_sttListening &&
                                      _sttPurpose != _SttPurpose.speakQuantity)
                                  ? null
                                  : _onSpeakMicTap,
                          child: Icon(
                            _sttListening ? Icons.mic : Icons.mic_none_rounded,
                            size: 44,
                            color:
                                _sttListening ? AppColors.cta : AppColors.textDark,
                          ),
                        ),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        statusText,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 15,
                          color: AppColors.textMuted,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      if (_speakMatching) ...[
                        const SizedBox(height: 12),
                        const SizedBox(
                          width: 24,
                          height: 24,
                          child: CircularProgressIndicator(strokeWidth: 2.5),
                        ),
                      ],
                      const SizedBox(height: 20),
                      _InputField(
                        controller: _speakProductCtrl,
                        label: 'Product Name',
                        keyboardType: TextInputType.text,
                      ),
                      const SizedBox(height: 12),
                      _InputField(
                        controller: _qtyCtrl,
                        label: 'Quantity',
                        keyboardType: TextInputType.text,
                      ),
                      const SizedBox(height: 12),
                      _InputField(
                        controller: _upCtrl,
                        label: 'Unit Price',
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: _CaptureButton(
                              label: 'Done',
                              icon: Icons.check_rounded,
                              busy: _speakMatching,
                              onPressed: _speakMatching ? null : () {
                                unawaited(_onSpeakDone());
                              },
                            ),
                          ),
                          const SizedBox(width: 16),
                          _CancelLink(onPressed: _onCancelToScanning),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  // ══════════════════════════════════════════════════════════════════════════
  // PHONE DIALOG OVERLAY  (Screen-05)
  // ══════════════════════════════════════════════════════════════════════════

  Widget _buildPhoneOverlay() {
    return Positioned.fill(
      child: GestureDetector(
        onTap: () {}, // absorb taps outside dialog
        child: ColoredBox(
          color: Colors.black45,
          child: Center(
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 32),
              child: Material(
                borderRadius: BorderRadius.circular(AppRadius.card),
                color: Colors.white,
                elevation: 12,
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      const Text(
                        'Enter WhatsApp No -',
                        style: TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _phoneCtrl,
                        keyboardType: TextInputType.phone,
                        autofocus: true,
                        decoration: InputDecoration(
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.border),
                          ),
                          focusedBorder: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(8),
                            borderSide: const BorderSide(
                                color: AppColors.gold, width: 2),
                          ),
                          contentPadding: const EdgeInsets.symmetric(
                              horizontal: 14, vertical: 12),
                          isDense: true,
                        ),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textDark,
                        ),
                      ),
                      const SizedBox(height: 20),
                      Row(
                        children: [
                          Expanded(
                            child: OutlinedButton(
                              onPressed: _onPhoneSkip,
                              style: OutlinedButton.styleFrom(
                                side: const BorderSide(
                                    color: AppColors.border),
                                foregroundColor: AppColors.textMuted,
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12),
                              ),
                              child: const Text('Skip'),
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: ElevatedButton(
                              onPressed: _onPhoneDone,
                              style: ElevatedButton.styleFrom(
                                backgroundColor: AppColors.cta,
                                foregroundColor: Colors.white,
                                padding: const EdgeInsets.symmetric(
                                    vertical: 12),
                                shape: RoundedRectangleBorder(
                                  borderRadius: BorderRadius.circular(
                                      AppRadius.button),
                                ),
                              ),
                              child: const Text(
                                'Send Bill',
                                style: TextStyle(fontWeight: FontWeight.w700),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

// ═══════════════════════════════════════════════════════════════════════════════
// SHARED PRIVATE WIDGETS
// ═══════════════════════════════════════════════════════════════════════════════

/// Billing table: fixed column headers with a scrollable item list below.
/// Designed to sit inside an [Expanded] so rows can grow up to 30+ items.
class _SaleTableCard extends StatelessWidget {
  const _SaleTableCard({required this.items});

  final List<_SaleItem> items;

  static const _cols = ['Product Name', 'Qty', 'Unit Price', 'Price'];

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        elevation: 3,
        shadowColor: AppColors.shadowColor,
        clipBehavior: Clip.antiAlias,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Fixed header — never scrolls
            const _TableHeaderRow(columns: _cols),
            const Divider(height: 1, thickness: 1),
            // Scrollable rows — fills remaining space between header and footer
            Expanded(
              child: items.isEmpty
                  ? const Center(child: _EmptyTableHint())
                  : ListView.separated(
                      padding: EdgeInsets.zero,
                      itemCount: items.length,
                      separatorBuilder: (_, __) =>
                          const Divider(height: 1, thickness: 1),
                      itemBuilder: (_, i) => _SaleRow(item: items[i]),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

class _TableHeaderRow extends StatelessWidget {
  const _TableHeaderRow({required this.columns});
  final List<String> columns;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.gold.withValues(alpha: 0.25),
      child: IntrinsicHeight(
        child: Row(
          children: [
            for (var i = 0; i < columns.length; i++) ...[
              if (i > 0)
                const VerticalDivider(
                    width: 1, thickness: 1, color: AppColors.border),
              Expanded(
                flex: i == 0 ? 3 : 2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(
                      horizontal: 8, vertical: 10),
                  child: Text(
                    columns[i],
                    style: const TextStyle(
                      color: AppColors.textDark,
                      fontWeight: FontWeight.w800,
                      fontSize: 11,
                    ),
                  ),
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

class _EmptyTableHint extends StatelessWidget {
  const _EmptyTableHint();
  @override
  Widget build(BuildContext context) {
    return const Padding(
      padding: EdgeInsets.all(14),
      child: Text(
        'No items yet — scan a product',
        style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        textAlign: TextAlign.center,
      ),
    );
  }
}

class _SaleRow extends StatelessWidget {
  const _SaleRow({required this.item});
  final _SaleItem item;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9, horizontal: 8),
      child: Row(
        children: [
          Expanded(
            flex: 3,
            child: Text(
              item.displayName,
              style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
            ),
          ),
          Expanded(
            flex: 2,
            child: Text(item.qty,
                style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            flex: 2,
            child: Text(item.unitPrice.toStringAsFixed(2),
                style: const TextStyle(fontSize: 12)),
          ),
          Expanded(
            flex: 2,
            child: Text(
              item.linePrice.toStringAsFixed(2),
              style: const TextStyle(
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                  color: AppColors.navy),
            ),
          ),
        ],
      ),
    );
  }
}

class _TotalsSection extends StatelessWidget {
  const _TotalsSection({
    required this.totalPrice,
    required this.gst,
    required this.amountToPay,
  });
  final double totalPrice;
  final double gst;
  final double amountToPay;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(AppRadius.card),
        elevation: 3,
        shadowColor: AppColors.shadowColor,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 12),
          child: Column(
            children: [
              _TotalLine(label: 'Total Price', value: totalPrice),
              const SizedBox(height: 4),
              _TotalLine(label: 'GST', value: gst),
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 8),
                child: Divider(color: AppColors.gold, thickness: 1.5),
              ),
              _TotalLine(
                  label: 'Amount To Pay',
                  value: amountToPay,
                  bold: true),
            ],
          ),
        ),
      ),
    );
  }
}

class _TotalLine extends StatelessWidget {
  const _TotalLine({
    required this.label,
    required this.value,
    this.bold = false,
  });
  final String label;
  final double value;
  final bool bold;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.spaceBetween,
      children: [
        Text(
          '$label - ',
          style: TextStyle(
            fontSize: bold ? 14 : 13,
            fontWeight: bold ? FontWeight.w700 : FontWeight.w500,
            color: bold ? AppColors.textDark : AppColors.textMuted,
          ),
        ),
        Text(
          value.toStringAsFixed(2),
          style: TextStyle(
            fontSize: bold ? 15 : 13,
            fontWeight: bold ? FontWeight.w900 : FontWeight.w600,
            color: bold ? AppColors.navy : AppColors.textDark,
          ),
        ),
      ],
    );
  }
}

class _BottomActionRow extends StatelessWidget {
  const _BottomActionRow({
    required this.onSubmit,
    required this.onCancel,
  });
  final VoidCallback onSubmit;
  final VoidCallback onCancel;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
      child: Row(
        children: [
          Expanded(
            child: ElevatedButton(
              onPressed: onSubmit,
              style: ElevatedButton.styleFrom(
                backgroundColor: AppColors.cta,
                foregroundColor: Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(AppRadius.button),
                ),
                textStyle: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 0.6,
                ),
              ),
              child: const Text('Submit'),
            ),
          ),
          const SizedBox(width: 14),
          TextButton(
            onPressed: onCancel,
            style: TextButton.styleFrom(
                foregroundColor: AppColors.cancel),
            child: const Text(
              'Cancel',
              style: TextStyle(
                fontWeight: FontWeight.w700,
                fontSize: 14,
                decoration: TextDecoration.underline,
                decorationColor: AppColors.cancel,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Filled CTA-style small button (matches Screen-00 Scan/Speak design).
class _CtaBtn extends StatelessWidget {
  const _CtaBtn({
    required this.icon,
    required this.label,
    required this.onPressed,
  });
  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final bool active = onPressed != null;
    return ElevatedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 16),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: active ? AppColors.cta : AppColors.cta.withValues(alpha: 0.45),
        foregroundColor: Colors.white,
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        // Finite minimum size — this button sits in a plain Row (no Expanded),
        // so minimumSize must not be Size.fromHeight / infinite width.
        minimumSize: const Size(0, 38),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
        elevation: active ? 3 : 0,
        textStyle: const TextStyle(
          fontSize: 13,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class _CaptureButton extends StatelessWidget {
  const _CaptureButton({
    required this.busy,
    required this.onPressed,
    this.label = 'Capture',
    this.icon = Icons.camera_alt_rounded,
  });
  final bool busy;
  final VoidCallback? onPressed;
  final String label;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ElevatedButton.icon(
      onPressed: busy ? null : onPressed,
      icon: busy
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                  strokeWidth: 2, color: Colors.white),
            )
          : Icon(icon, size: 18),
      label: Text(label),
      style: ElevatedButton.styleFrom(
        backgroundColor: AppColors.cta,
        foregroundColor: Colors.white,
        padding:
            const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
        // Finite minimum size — sits in a plain Row (no Expanded).
        minimumSize: const Size(0, 44),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(AppRadius.button),
        ),
        textStyle: const TextStyle(
          fontSize: 14,
          fontWeight: FontWeight.w800,
        ),
      ),
    );
  }
}

class _CancelLink extends StatelessWidget {
  const _CancelLink({required this.onPressed});
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      onPressed: onPressed,
      style: TextButton.styleFrom(foregroundColor: AppColors.cancel),
      child: const Text(
        'Cancel',
        style: TextStyle(
          fontWeight: FontWeight.w700,
          fontSize: 14,
          decoration: TextDecoration.underline,
          decorationColor: AppColors.cancel,
        ),
      ),
    );
  }
}

class _CameraPlaceholder extends StatelessWidget {
  const _CameraPlaceholder({required this.label, this.isError = false});
  final String label;
  final bool isError;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: Colors.black87,
      child: Center(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!isError)
                const CircularProgressIndicator(color: Colors.white)
              else
                const Icon(Icons.error_outline,
                    color: Colors.white54, size: 36),
              const SizedBox(height: 12),
              Text(
                label,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 13),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _InputField extends StatelessWidget {
  const _InputField({
    required this.controller,
    required this.label,
    this.keyboardType = TextInputType.text,
  });
  final TextEditingController controller;
  final String label;
  final TextInputType keyboardType;

  @override
  Widget build(BuildContext context) {
    return TextField(
      controller: controller,
      keyboardType: keyboardType,
      decoration: InputDecoration(
        labelText: label,
        labelStyle: const TextStyle(
            fontSize: 13, color: AppColors.textMuted),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.border),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(8),
          borderSide: const BorderSide(color: AppColors.gold, width: 2),
        ),
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        isDense: true,
      ),
    );
  }
}

// ══════════════════════════════════════════════════════════════════════════════
// DATA MODEL
// ══════════════════════════════════════════════════════════════════════════════

class _SaleItem {
  const _SaleItem({
    required this.displayName,
    required this.qty,
    required this.unitPrice,
  });

  final String displayName;
  final String qty;
  final double unitPrice;

  double get linePrice {
    final q =
        double.tryParse(qty.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
    return q * unitPrice;
  }
}
