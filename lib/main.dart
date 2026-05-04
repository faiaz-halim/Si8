import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:camera/camera.dart';

import 'services/vision_service.dart';
import 'services/vlm_service.dart';
import 'services/tts_service.dart';
import 'services/controller_service.dart';
import 'services/haptic_service.dart';
import 'package:native_device_orientation/native_device_orientation.dart';

List<CameraDescription> cameras = [];

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  
  await SystemChrome.setPreferredOrientations([
    DeviceOrientation.portraitUp,
  ]);
  
  SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
  SystemChrome.setSystemUIOverlayStyle(const SystemUiOverlayStyle(
    statusBarColor: Colors.transparent,
    systemNavigationBarColor: Colors.black,
  ));

  try {
    final allCameras = await availableCameras();
    cameras = allCameras.where((c) => c.lensDirection == CameraLensDirection.back).toList();
    if (cameras.length > 2) {
      cameras = cameras.sublist(0, 2); // Restrict to Main and Ultrawide only
    }
  } on CameraException catch (e) {
    debugPrint('Error getting cameras: ${e.code}, ${e.description}');
  }
  
  await VisionService().init();
  await VlmService().init();
  await ControllerService().init();
  
  runApp(const Si8App());
}

class Si8App extends StatelessWidget {
  const Si8App({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Si8',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: Colors.black,
        primarySwatch: Colors.blue,
      ),
      home: const BlackScreenUI(),
      debugShowCheckedModeBanner: false,
    );
  }
}

class BlackScreenUI extends StatefulWidget {
  const BlackScreenUI({super.key});

  @override
  State<BlackScreenUI> createState() => _BlackScreenUIState();
}

class _BlackScreenUIState extends State<BlackScreenUI> {
  CameraController? _cameraController;
  
  bool _isNavigationMode = false;
  bool _isProcessingInspection = false;
  bool _isViewMode = false;
  bool _yoloEnabled = true;
  NativeDeviceOrientation _currentOrientation = NativeDeviceOrientation.portraitUp;

  List<DetectionResult> _currentDetections = [];

  // Frame throttle: only run YOLO every N-th frame so the preview stays at 30fps
  int _frameCounter = 0;
  static const int _yoloEveryNFrames = 5; // ~6 Hz YOLO at 30fps stream

  // Last captured frame for VLM snapshot
  CameraImage? _lastFrame;

  int _currentCameraIndex = 0;

  @override
  void initState() {
    super.initState();
    _initializeCamera();
    _listenToController();
    NativeDeviceOrientationCommunicator().onOrientationChanged(useSensor: true).listen((orientation) {
      if (mounted) {
        setState(() {
          _currentOrientation = orientation;
        });
        
        // Force the OS window to rotate to match the physical sensor, ignoring OS auto-rotate lock.
        // This ensures external displays (like mirroring) show landscape correctly.
        if (orientation == NativeDeviceOrientation.landscapeLeft) {
          SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft]);
        } else if (orientation == NativeDeviceOrientation.landscapeRight) {
          SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeRight]);
        } else if (orientation == NativeDeviceOrientation.portraitDown) {
          SystemChrome.setPreferredOrientations([DeviceOrientation.portraitDown]);
        } else {
          SystemChrome.setPreferredOrientations([DeviceOrientation.portraitUp]);
        }
      }
    });
  }

  Future<void> _initializeCamera() async {
    if (cameras.isEmpty) return;

    final camera = cameras[_currentCameraIndex];
    _cameraController = CameraController(
      camera,
      ResolutionPreset.veryHigh,
      enableAudio: false,
      imageFormatGroup: ImageFormatGroup.yuv420,
    );

    try {
      await _cameraController!.initialize();
      await _cameraController!.startImageStream((image) {
        // Always capture the latest frame for VLM snapshot
        _lastFrame = image;
        
        if (_yoloEnabled && _isNavigationMode && !_isProcessingInspection) {
          _frameCounter++;
          // Only run YOLO every N frames to keep preview smooth
          if (_frameCounter % _yoloEveryNFrames == 0) {
            _processAndStoreDetections(image);
          }
        }
      });
      
      if (mounted) setState(() {});
    } on CameraException catch (e) {
      debugPrint('Camera init error: ${e.code}, ${e.description}');
    }
  }

  void _processAndStoreDetections(CameraImage image) {
    int rotation = 90;
    if (_currentOrientation == NativeDeviceOrientation.landscapeLeft) {
      rotation = 0;
    } else if (_currentOrientation == NativeDeviceOrientation.landscapeRight) {
      rotation = 180;
    } else if (_currentOrientation == NativeDeviceOrientation.portraitDown) {
      rotation = 270;
    }

    VisionService().processCameraImageWithCallback(image, rotation, (detections) {
      if (mounted) {
        setState(() {
          _currentDetections = detections;
        });
      }
    });
  }

  void _listenToController() {
    ControllerService().stateStream.listen((state) {
      if (state == AppState.navigation) {
        _enterNavigationMode();
      } else if (state == AppState.inspection) {
        _enterInspectionMode(force: false);
      } else if (state == AppState.inspectionForce) {
        _enterInspectionMode(force: true);
      } else if (state == AppState.view) {
        _toggleViewMode();
      } else if (state == AppState.readCurrent) {
        _readCurrentObjects();
      } else if (state == AppState.toggleYolo) {
        _toggleYolo();
      } else if (state == AppState.switchCamera) {
        _switchCamera();
      }
    });
  }

  bool _isSwitchingCamera = false;

  Future<void> _switchCamera() async {
    if (cameras.isEmpty || cameras.length == 1 || _isSwitchingCamera) return;
    
    if (_yoloEnabled) {
      debugPrint("Switching camera blocked: YOLO is enabled.");
      TTSService().speak("Please turn off realtime detection to switch cameras.");
      return;
    }

    _isSwitchingCamera = true;
    debugPrint("Switching camera...");
    HapticService().successVibrate();
    
    _currentCameraIndex = (_currentCameraIndex + 1) % cameras.length;
    
    String cameraName = _currentCameraIndex == 0 ? "Main camera" : "Ultrawide camera";
    TTSService().speak(cameraName);
    
    final oldController = _cameraController;
    if (mounted) {
      setState(() {
        _cameraController = null; // Remove from UI immediately to prevent red flicker
      });
    }

    try {
      if (oldController != null && oldController.value.isStreamingImages) {
        await oldController.stopImageStream();
      }
      await oldController?.dispose();
    } catch (e) {
      debugPrint("Error disposing camera: $e");
    }
    
    await _initializeCamera();
    
    _isSwitchingCamera = false;
  }

  void _toggleYolo() {
    setState(() {
      _yoloEnabled = !_yoloEnabled;
    });
    
    if (_yoloEnabled) {
      debugPrint("B Button - YOLO realtime detection enabled");
      HapticService().successVibrate();
      TTSService().speak("Realtime detection enabled");
      VisionService().resume();
    } else {
      debugPrint("B Button - YOLO realtime detection disabled");
      HapticService().shortVibrate();
      TTSService().speak("Realtime detection disabled");
      VisionService().suspend();
      setState(() {
        _currentDetections.clear(); // Clear view when disabled
      });
    }
  }

  void _readCurrentObjects() {
    if (_isProcessingInspection || !_yoloEnabled) return;
    debugPrint("X Button - Reading current objects");
    HapticService().successVibrate();
    
    if (_currentDetections.isNotEmpty) {
      // In iOS/Android, MediaQuery orientation handles the true display dimension logic
      // Since we don't have BuildContext here easily, we rely on _currentOrientation
      final bool isLandscape = _currentOrientation == NativeDeviceOrientation.landscapeLeft || _currentOrientation == NativeDeviceOrientation.landscapeRight;
      double renderWidth = isLandscape ? (_cameraController?.value.previewSize?.width ?? 1920.0) : (_cameraController?.value.previewSize?.height ?? 1080.0);
      
      List<String> descriptions = [];
      for (var d in _currentDetections) {
        final boxCenterX = d.x + (d.width / 2);
        String pos = "ahead";
        if (boxCenterX < renderWidth * 0.35) {
          pos = "on left";
        } else if (boxCenterX > renderWidth * 0.65) {
          pos = "on right";
        }
        
        descriptions.add("${d.className} $pos");
      }
      
      final uniqueDesc = descriptions.toSet().join(", ");
      TTSService().speak(uniqueDesc);
    } else {
      TTSService().speak("Nothing in view");
    }
  }

  void _toggleViewMode() {
    debugPrint("Toggling view mode from: $_isViewMode");
    setState(() {
      _isViewMode = !_isViewMode;
      if (_isViewMode) {
        _isNavigationMode = true; // Make sure YOLO still runs to show detections in view mode
      }
    });
    debugPrint("View Mode toggled to: $_isViewMode");
    HapticService().successVibrate();
  }

  void _enterNavigationMode() {
    if (_isProcessingInspection || _isViewMode) return;
    
    debugPrint("Entering Navigation Mode");
    _isNavigationMode = true;
    if (_yoloEnabled) {
      VisionService().resume();
    }
    HapticService().successVibrate();
  }

  Future<void> _enterInspectionMode({bool force = false}) async {
    if (_isProcessingInspection) {
      if (!force) return;
      
      debugPrint("Force entering Inspection Mode - cancelling current");
      TTSService().stop();
      await VlmService().cancel();
      // Wait a tiny bit for the previous execution to unwind
      await Future.delayed(const Duration(milliseconds: 100));
    }
    
    debugPrint("Entering Inspection Mode");
    
    _isProcessingInspection = true;
    _isNavigationMode = false;
    
    // Halt YOLO operations
    VisionService().suspend();
    await HapticService().shortVibrate();
    
    // Capture snapshot of the most recent camera frame
    final frameSnapshot = _lastFrame;
    
    final tts = TTSService();
    debugPrint("Running VLM analysis on captured frame...");
    
    if (frameSnapshot != null) {
      tts.speak("Analyzing."); // intentionally not awaited so inference starts immediately
      int rotation = 90;
      if (_currentOrientation == NativeDeviceOrientation.landscapeLeft) {
        rotation = 0;
      } else if (_currentOrientation == NativeDeviceOrientation.landscapeRight) {
        rotation = 180;
      } else if (_currentOrientation == NativeDeviceOrientation.portraitDown) {
        rotation = 270;
      }
      
      final result = await VlmService().analyzeFrame(frameSnapshot, rotation, tts);
      if (result == 'Cancelled') {
        debugPrint("Inspection was cancelled, aborting resume logic");
        return; // Let the new force-call handle the resume logic
      }
    } else {
      await tts.speak("No camera frame available");
    }
    
    await HapticService().doubleVibrate();
    
    debugPrint("Inspection Mode finished, resuming YOLO");
    _isProcessingInspection = false;
    _isNavigationMode = true;
    if (_yoloEnabled) {
      VisionService().resume();
    }
  }

  int _tapCount = 0;
  Timer? _tapTimer;

  void _handleScreenTap() {
    _tapCount++;
    _tapTimer?.cancel();
    
    _tapTimer = Timer(const Duration(milliseconds: 300), () {
      if (_tapCount == 1) {
        debugPrint("Screen: Single tap -> X Button (Read Objects)");
        _readCurrentObjects();
      } else if (_tapCount == 2) {
        debugPrint("Screen: Double tap -> B Button (Toggle YOLO)");
        _toggleYolo();
      } else if (_tapCount >= 3) {
        debugPrint("Screen: Triple tap -> Y Button (Toggle View Mode)");
        _toggleViewMode();
      }
      _tapCount = 0;
    });
  }

  void _handleScreenLongPress() {
    debugPrint("Screen: Long press -> A Button (Inspection Mode Force)");
    _tapCount = 0;
    _tapTimer?.cancel();
    _enterInspectionMode(force: true);
  }

  @override
  void dispose() {
    _cameraController?.dispose();
    ControllerService().dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget content;
    if (_isViewMode && _cameraController != null && _cameraController!.value.isInitialized) {
      content = _buildViewMode(context);
    } else {
      content = _buildBlackScreen();
    }

    return GestureDetector(
      onTap: _handleScreenTap,
      onLongPress: _handleScreenLongPress,
      behavior: HitTestBehavior.opaque,
      child: content,
    );
  }

  Widget _buildBlackScreen() {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Container(
        width: double.infinity,
        height: double.infinity,
        color: Colors.black,
        child: const Center(
          child: Text(
            "1 Tap: Read Objects (X)\n2 Taps: Toggle YOLO (B)\n3 Taps: View Mode (Y)\nLong Press: Inspect (A)",
            style: TextStyle(color: Colors.grey, fontSize: 14),
            textAlign: TextAlign.center,
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: () {
           debugPrint("FAB pressed - toggling view mode");
           _toggleViewMode();
        },
        child: const Icon(Icons.videocam),
      ),
    );
  }


  Widget _buildViewMode(BuildContext context) {
    debugPrint("Building view mode - camera initialized: ${_cameraController?.value.isInitialized}");
    debugPrint("Preview size: ${_cameraController?.value.previewSize}");
    
    if (_cameraController == null || !_cameraController!.value.isInitialized) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: const Center(
          child: Text("Camera not initialized", style: TextStyle(color: Colors.white)),
        ),
        floatingActionButton: FloatingActionButton(
          onPressed: _toggleViewMode,
          child: const Icon(Icons.close),
        ),
      );
    }

    final bool isLandscape = MediaQuery.of(context).orientation == Orientation.landscape;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          Center(
            child: CameraPreview(
              _cameraController!,
              child: CustomPaint(
                painter: DetectionsPainter(
                  detections: _currentDetections,
                  imageWidth: isLandscape ? (_cameraController!.value.previewSize?.width ?? 1920) : (_cameraController!.value.previewSize?.height ?? 1080),
                  imageHeight: isLandscape ? (_cameraController!.value.previewSize?.height ?? 1080) : (_cameraController!.value.previewSize?.width ?? 1920),
                  orientation: _currentOrientation,
                ),
              ),
            ),
          ),
              
          Positioned(
            top: 40,
            left: 10,
            right: 10,
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Colors.black54,
                borderRadius: BorderRadius.circular(8),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text(
                    "VIEW MODE - Tap FAB or Y to exit",
                    style: TextStyle(
                      color: Colors.green,
                      fontSize: 16,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    "Objects: ${_currentDetections.length}",
                    style: const TextStyle(color: Colors.white, fontSize: 14),
                  ),
                  if (_currentDetections.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Wrap(
                        spacing: 8,
                        children: _currentDetections
                            .take(5)
                            .map((d) => Text(
                                  "${d.className} (${(d.confidence*100).toInt()}%)",
                                  style: const TextStyle(
                                    color: Colors.cyan,
                                    fontSize: 12,
                                  ),
                                ))
                            .toList(),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        onPressed: _toggleViewMode,
        child: const Icon(Icons.close),
      ),
    );
  }

}

class DetectionsPainter extends CustomPainter {
  final List<DetectionResult> detections;
  final double imageWidth;
  final double imageHeight;
  final NativeDeviceOrientation orientation;

  DetectionsPainter({
    required this.detections,
    required this.imageWidth,
    required this.imageHeight,
    required this.orientation,
  });

  @override
  void paint(Canvas canvas, Size size) {
    // We already passed the correct oriented image width and height
    final scaleX = size.width / imageWidth;
    final scaleY = size.height / imageHeight;

    for (final detection in detections) {
      final rect = Rect.fromLTWH(
        detection.x * scaleX,
        detection.y * scaleY,
        detection.width * scaleX,
        detection.height * scaleY,
      );

      final boxPaint = Paint()
        ..color = Colors.green
        ..strokeWidth = 2
        ..style = PaintingStyle.stroke;
      canvas.drawRect(rect, boxPaint);

      final labelBgPaint = Paint()
        ..color = Colors.black54
        ..style = PaintingStyle.fill;
      
      final labelText = "${detection.className} ${(detection.confidence * 100).toInt()}%";
      final textPainter = TextPainter(
        text: TextSpan(
          text: labelText,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 12,
            backgroundColor: Colors.black54,
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();

      canvas.drawRect(
        Rect.fromLTWH(
          rect.left,
          rect.top - 16,
          textPainter.width + 4,
          textPainter.height + 2,
        ),
        labelBgPaint,
      );

      textPainter.paint(
        canvas,
        Offset(rect.left + 2, rect.top - 14),
      );
    }
  }

  @override
  bool shouldRepaint(covariant DetectionsPainter oldDelegate) {
    return detections != oldDelegate.detections || orientation != oldDelegate.orientation;
  }
}
