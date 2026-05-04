import 'dart:isolate';
import 'dart:typed_data';
import 'package:camera/camera.dart';
import 'dart:io';
import 'package:tflite_flutter/tflite_flutter.dart';
import 'package:flutter/foundation.dart';
import 'tts_service.dart';
import 'haptic_service.dart';

class DetectionResult {
  final String className;
  final double x;
  final double y;
  final double width;
  final double height;
  final double confidence;

  DetectionResult({
    required this.className,
    required this.x,
    required this.y,
    required this.width,
    required this.height,
    required this.confidence,
  });
}

class VisionService {
  static final VisionService _instance = VisionService._internal();
  factory VisionService() => _instance;

  Interpreter? _interpreter;
  bool _isProcessing = false;
  bool _isSuspended = false;

  static const int inputSize = 640;

  static const List<String> classLabels = [
    'person', 'bicycle', 'car', 'motorcycle', 'airplane', 'bus', 'train', 'truck', 'boat',
    'traffic light', 'fire hydrant', 'stop sign', 'parking meter', 'bench', 'bird', 'cat',
    'dog', 'horse', 'sheep', 'cow', 'elephant', 'bear', 'zebra', 'giraffe', 'backpack',
    'umbrella', 'handbag', 'tie', 'suitcase', 'frisbee', 'skis', 'snowboard', 'sports ball',
    'kite', 'baseball bat', 'baseball glove', 'skateboard', 'surfboard', 'tennis racket',
    'bottle', 'wine glass', 'cup', 'fork', 'knife', 'spoon', 'bowl', 'banana', 'apple',
    'sandwich', 'orange', 'broccoli', 'carrot', 'hot dog', 'pizza', 'donut', 'cake', 'chair',
    'couch', 'potted plant', 'bed', 'dining table', 'toilet', 'tv', 'laptop', 'mouse', 'remote',
    'keyboard', 'cell phone', 'microwave', 'oven', 'toaster', 'sink', 'refrigerator', 'book',
    'clock', 'vase', 'scissors', 'teddy bear', 'hair drier', 'toothbrush'
  ];

  VisionService._internal();

  Future<void> init() async {
    try {
      final options = InterpreterOptions();
      options.threads = 4;
      
      // Use NNAPI delegate for massive FPS boost on supported Android NPUs
      if (Platform.isAndroid) {
        options.useNnApiForAndroid = true;
      }
      
      _interpreter = await Interpreter.fromAsset('assets/models/yolo26m_fp16.tflite', options: options);
      debugPrint("Vision service initialized with YOLO26m model");
    } catch (e) {
      debugPrint("Failed to load YOLO model: $e");
    }
  }

  void processCameraImageWithCallback(CameraImage image, int rotationDegrees, Function(List<DetectionResult>) callback) async {
    if (_isSuspended || _isProcessing || _interpreter == null) return;
    _isProcessing = true;

    try {
      final copiedPlanes = image.planes.map((p) => Uint8List.fromList(p.bytes)).toList();
      final data = _YoloConversionData(
        copiedPlanes,
        image.planes.map((p) => p.bytesPerRow).toList(),
        image.planes.map((p) => p.bytesPerPixel ?? 1).toList(),
        image.width,
        image.height,
        rotationDegrees,
      );

      final Float32List inputBuffer = await compute(_convertImageToFloat32List, data);

      var input = inputBuffer.buffer.asFloat32List().reshape([1, 640, 640, 3]);
      var output = List.filled(1 * 300 * 6, 0.0).reshape([1, 300, 6]);

      _interpreter!.run(input, output);

      List<DetectionResult> results = [];
      double maxConf = 0.0;
      List<double> bestBox = [];

      for (int i = 0; i < 300; i++) {
        var box = output[0][i];
        double confidence = box[4];
        if (confidence > maxConf) {
          maxConf = confidence;
          bestBox = [box[0], box[1], box[2], box[3], box[4], box[5]];
        }
        
        double x1 = box[0];
        double y1 = box[1];
        double x2 = box[2];
        double y2 = box[3];
        int classIdx = box[5].toInt();

        // Let's use 0.25 confidence threshold
        if (confidence > 0.25 && classIdx >= 0 && classIdx < classLabels.length) {
          // x1, y1, x2, y2 are 0-1 relative to 640x640 crop. Convert to pixel scale within crop.
          double cx = (x1 + x2) / 2 * 640;
          double cy = (y1 + y2) / 2 * 640;
          double w = (x2 - x1) * 640;
          double h = (y2 - y1) * 640;

          double renderWidth = (data.rotationDegrees == 90 || data.rotationDegrees == 270) ? image.height.toDouble() : image.width.toDouble();
          double renderHeight = (data.rotationDegrees == 90 || data.rotationDegrees == 270) ? image.width.toDouble() : image.height.toDouble();

          double cropLeft = (renderWidth - 640) / 2;
          double cropTop = (renderHeight - 640) / 2;

          // Abs coords in the rotated image YOLO received
          double finalX = cropLeft + (cx - w / 2);
          double finalY = cropTop + (cy - h / 2);
          double finalW = w;
          double finalH = h;

          results.add(DetectionResult(
            className: classLabels[classIdx],
            x: finalX,
            y: finalY,
            width: finalW,
            height: finalH,
            confidence: confidence,
          ));
        }
      }

      if (maxConf > 0.05) {
        debugPrint("Best detection: conf=$maxConf, class=${bestBox[5]}");
      }

      double renderWidth = (data.rotationDegrees == 90 || data.rotationDegrees == 270) ? image.height.toDouble() : image.width.toDouble();
      final filtered = _filterAndSortCone(results, renderWidth.toInt());
      callback(results);
      _handleDetections(filtered, renderWidth.toInt());
      
    } catch (e) {
      debugPrint("Inference error: $e");
    } finally {
      _isProcessing = false;
    }
  }

  void processCameraImage(CameraImage image) {
    processCameraImageWithCallback(image, 0, (_) {});
  }

  static Float32List _convertImageToFloat32List(_YoloConversionData data) {
    final int width = data.width;
    final int height = data.height;
    final int yRowStride = data.bytesPerRow[0];
    final int uvRowStride = data.bytesPerRow[1];
    final int uvPixelStride = data.bytesPerPixel[1];
    
    int targetSize = 640;
    Float32List float32List = Float32List(targetSize * targetSize * 3);
    int bufferIndex = 0;
    
    final yBytes = data.planeBytes[0];
    final uBytes = data.planeBytes[1];
    final vBytes = data.planeBytes[2];
    
    int startX = (width - targetSize) ~/ 2;
    int startY = (height - targetSize) ~/ 2;
    
    for (int y = 0; y < targetSize; y++) {
      for (int x = 0; x < targetSize; x++) {
        int srcX, srcY;
        
        // Handle rotation mapping
        if (data.rotationDegrees == 90) {
          srcX = startX + y;
          srcY = startY + (targetSize - x - 1);
        } else if (data.rotationDegrees == 270) {
          srcX = startX + (targetSize - y - 1);
          srcY = startY + x;
        } else if (data.rotationDegrees == 180) {
          srcX = startX + (targetSize - x - 1);
          srcY = startY + (targetSize - y - 1);
        } else {
          // 0 degrees
          srcX = startX + x;
          srcY = startY + y;
        }

        int indexY = srcY * yRowStride + srcX;
        int uvRow = srcY >> 1;
        int uvCol = srcX >> 1;
        int indexUV = uvRow * uvRowStride + uvCol * uvPixelStride;

        int yValue = yBytes[indexY];
        int uValue = uBytes[indexUV] - 128;
        int vValue = vBytes[indexUV] - 128;

        int r = (yValue + 1.402 * vValue).round().clamp(0, 255);
        int g = (yValue - 0.344136 * uValue - 0.714136 * vValue).round().clamp(0, 255);
        int b = (yValue + 1.772 * uValue).round().clamp(0, 255);

        float32List[bufferIndex++] = r / 255.0;
        float32List[bufferIndex++] = g / 255.0;
        float32List[bufferIndex++] = b / 255.0;
      }
    }
    
    return float32List;
  }

  List<DetectionResult> _filterAndSortCone(List<DetectionResult> detections, int portraitWidth) {
    final centerX = portraitWidth / 2; 
    
    final filtered = detections.where((det) {
      final boxCenterX = det.x + (det.width / 2);
      // Filter strictly to middle 60% of the screen
      return (boxCenterX > centerX * 0.2 && boxCenterX < centerX * 0.8);
    }).toList();

    filtered.sort((a, b) => a.x.compareTo(b.x));
    return filtered;
  }

  DateTime _lastVibrateTime = DateTime.fromMillisecondsSinceEpoch(0);

  void _handleDetections(List<DetectionResult> detections, int portraitWidth) {
    bool objectAhead = false;
    
    for (var det in detections) {
      final boxCenterX = det.x + (det.width / 2);
      if (boxCenterX >= portraitWidth * 0.35 && boxCenterX <= portraitWidth * 0.65) {
        objectAhead = true;
        break;
      }
    }

    if (objectAhead) {
      if (DateTime.now().difference(_lastVibrateTime).inSeconds > 2) {
        HapticService().shortVibrate();
        _lastVibrateTime = DateTime.now();
      }
    }
  }

  void suspend() {
    _isSuspended = true;
  }

  void resume() {
    _isSuspended = false;
  }

  bool get isSuspended => _isSuspended;
}

class _YoloConversionData {
  final List<Uint8List> planeBytes;
  final List<int> bytesPerRow;
  final List<int> bytesPerPixel;
  final int width;
  final int height;
  final int rotationDegrees;

  _YoloConversionData(this.planeBytes, this.bytesPerRow, this.bytesPerPixel, this.width, this.height, this.rotationDegrees);
}
