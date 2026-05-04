import 'dart:io';
import 'package:camera/camera.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:path_provider/path_provider.dart';
import 'package:image/image.dart' as img;
import 'tts_service.dart';

class VlmService {
  static final VlmService _instance = VlmService._internal();
  factory VlmService() => _instance;
  VlmService._internal();

  static const _channel = MethodChannel('com.si8/llama');

  bool _isInitialized = false;
  bool _isRunning = false;
  bool _hasLlmModel = false;

  Future<void> init() async {
    try {
      _hasLlmModel = await _channel.invokeMethod<bool>('isAvailable') ?? false;
    } catch (_) {
      _hasLlmModel = false;
    }
    _isInitialized = true;
    debugPrint('VlmService ready (hasLlm=$_hasLlmModel)');
  }

  Future<void> cancel() async {
    if (_isRunning) {
      try {
        await _channel.invokeMethod('cancel');
      } catch (e) {
        debugPrint('Failed to cancel VLM: $e');
      }
      _isRunning = false;
    }
  }

  Future<String> analyzeFrame(
    CameraImage image,
    int rotationDegrees,
    TTSService ttsService,
  ) async {
    if (!_isInitialized || _isRunning) return 'Not ready';
    _isRunning = true;

    try {
      final description = _hasLlmModel
          ? await _runVlmInference(image, rotationDegrees)
          : "VLM model not found on device.";

      if (!_isRunning) return 'Cancelled';

      debugPrint('VlmService result: $description');
      await ttsService.speak(description);
      return description;
    } catch (e) {
      if (!_isRunning) return 'Cancelled';
      debugPrint('VlmService error: $e');
      const fallback = "Failed to analyze scene.";
      await ttsService.speak(fallback);
      return fallback;
    } finally {
      _isRunning = false;
    }
  }

  Future<String> _runVlmInference(CameraImage cameraImage, int rotationDegrees) async {
    final prompt = 'Describe what is directly in front of the user in one short sentence.';

    try {
      final tempDir = await getTemporaryDirectory();
      
      // We must copy the native bytes to a new list so they can be safely sent to the isolate
      final copiedPlanes = cameraImage.planes.map((p) => Uint8List.fromList(p.bytes)).toList();
      
      final imagePath = await compute(_convertAndSaveImage, _ImageConversionData(
        copiedPlanes,
        cameraImage.planes.map((p) => p.bytesPerRow).toList(),
        cameraImage.planes.map((p) => p.bytesPerPixel ?? 1).toList(),
        cameraImage.width,
        cameraImage.height,
        rotationDegrees,
        tempDir.path,
      ));
      
      if (imagePath == null) return "Failed to process camera frame.";

      final result = await _channel.invokeMethod<String>('infer', {
        'prompt': prompt,
        'imagePath': imagePath,
      });

      if (File(imagePath).existsSync()) {
        File(imagePath).deleteSync();
      }

      if (result != null && result.isNotEmpty) return result;
    } on PlatformException catch (e) {
      debugPrint('VLM inference platform error: $e');
    }
    return "Failed to analyze scene.";
  }

  bool get isRunning => _isRunning;
  bool get isInitialized => _isInitialized;
  bool get hasLlmModel => _hasLlmModel;
}

class _ImageConversionData {
  final List<Uint8List> planeBytes;
  final List<int> bytesPerRow;
  final List<int> bytesPerPixel;
  final int width;
  final int height;
  final int rotationDegrees;
  final String tempDirPath;

  _ImageConversionData(this.planeBytes, this.bytesPerRow, this.bytesPerPixel, this.width, this.height, this.rotationDegrees, this.tempDirPath);
}

Future<String?> _convertAndSaveImage(_ImageConversionData data) async {
  try {
    final int width = data.width;
    final int height = data.height;
    final img.Image rgbImage = img.Image(width: width, height: height);

    final int uvRowStride = data.bytesPerRow[1];
    final int uvPixelStride = data.bytesPerPixel[1];

    final yBytes = data.planeBytes[0];
    final uBytes = data.planeBytes[1];
    final vBytes = data.planeBytes[2];
    final yRowStride = data.bytesPerRow[0];

    for (int y = 0; y < height; y++) {
      int uvRow = y >> 1;
      for (int x = 0; x < width; x++) {
        int uvCol = x >> 1;
        int indexY = y * yRowStride + x;
        int indexUV = uvRow * uvRowStride + uvCol * uvPixelStride;

        int yValue = yBytes[indexY];
        int uValue = uBytes[indexUV];
        int vValue = vBytes[indexUV];

        int r = (yValue + 1.402 * (vValue - 128)).round().clamp(0, 255);
        int g = (yValue - 0.344136 * (uValue - 128) - 0.714136 * (vValue - 128)).round().clamp(0, 255);
        int b = (yValue + 1.772 * (uValue - 128)).round().clamp(0, 255);

        rgbImage.setPixelRgb(x, y, r, g, b);
      }
    }

    img.Image rotatedImage = rgbImage;
    if (data.rotationDegrees != 0) {
      rotatedImage = img.copyRotate(rgbImage, angle: data.rotationDegrees);
    }
    
    final resizedImage = img.copyResize(rotatedImage, width: 512);
    final jpegBytes = img.encodeJpg(resizedImage, quality: 70);

    final file = File('${data.tempDirPath}/vlm_frame_${DateTime.now().millisecondsSinceEpoch}.jpg');
    await file.writeAsBytes(jpegBytes);
    return file.path;
  } catch (e) {
    debugPrint('Error converting camera image: $e');
    return null;
  }
}
