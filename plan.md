# Project Si8 (Sight) - Master Generation Specification for Sisyphus

## 1. Project Overview
Project Name: Si8 (Sight)
Target Platform: Android (specifically tailored for high-end devices like Samsung Galaxy S25 Ultra)
Framework: Flutter (Dart)
Core Philosophy: 100% On-Device Edge AI, Zero Latency, Zero API Calls, Maximum Privacy.
Purpose: An accessibility application for visually impaired users that utilizes a chest-mounted smartphone camera and a Bluetooth controller to provide continuous environmental awareness and on-demand detailed scene descriptions.

## 2. Hardware and Resource Allocation
Target Device: Samsung Galaxy S25 Ultra (12 GB RAM)
Total RAM Budget: 8.55 GB / 12 GB
- Android OS & Camera Buffer: ~4.0 GB
- YOLO26 Medium (FP16): ~0.1 GB (Runs on NPU via NNAPI)
- Liquid Foundation Model LFM2.5-VL 450M (INT8/Q8_0 GGUF): ~0.6 GB (Runs on CPU/GPU via llama.cpp mtmd-cli)
- Safe Headroom: ~3.85 GB

## 3. Technology Stack and Dependencies

### Core Flutter Packages
- camera: For accessing the device camera and extracting image streams.
- tflite_flutter: For running the YOLO model via the Android NNAPI (Neural Networks API).
- flutter_tts: For native offline Text-to-Speech generation.
- gamepads: For intercepting Xbox/Bluetooth controller inputs.
- path_provider: To create temporary cache files.
- image: For high-speed YUV to JPEG conversions via Dart isolates.
- native_device_orientation: For mapping YOLO orientations continuously to spatial hardware positions.
- vibration: For haptic feedback.

### AI Models
1. Continuous Scanner: Ultralytics YOLO26 Medium
- Format: FP16 TFLite.
- Features: End-to-end NMS-free inference (crucial for mobile thermal management).
- Hardware Target: NPU (Neural Processing Unit) via NNAPI delegate.
- Frequency: ~6 FPS (Throttled via frame skip for smooth UI).

2. Scene Describer: LFM2.5-VL 450M
- Format: Q8_0 GGUF Model & F16 Vision Projector.
- Hardware Target: CPU/GPU via local native binaries (llama-mtmd-cli).
- Execution: Triggered on-demand, streams tokens synchronously to Flutter.

## 4. Core Application Logic

### State 1: Navigation Mode (Continuous Scanning)
- Trigger: Enabled by default, togglable with Gamepad 'B' Button.
- Action: YOLO26 runs continuously.
- Spatial Filtering: Analyzes bounding boxes based on current device orientation.
- Haptics: Vibrate Xbox Controller / Smartphone instantly if an object breaches the middle 30% of the screen.

### State 2: Detailed Inspection Mode (VLM Vision)
- Trigger: User presses the 'A' button on the Bluetooth controller.
- Handoff Step 1: Haptic feedback (short vibrate) and TTS "Analyzing."
- Handoff Step 2: Capture a single high-resolution YUV frame, convert to JPEG in an isolated thread.
- Handoff Step 3: Suspend YOLO processing to prioritize CPU/RAM.
- Handoff Step 4: Run llama-mtmd-cli binary to evaluate the image using the LFM VLM.
- Handoff Step 5: Speak description, haptic double-vibrate, then resume YOLO.
- Note: Holding 'A' immediately cancels current processing and restarts inspection.

### State 3: Object Readout
- Trigger: User presses 'X' button.
- Action: Reads the currently detected YOLO boxes alongside their spatial position ("on left", "on right", "ahead").

### State 4: View Mode
- Trigger: User presses 'Y' button or taps UI button.
- Action: Toggles the camera debug view. Bounding boxes dynamically track the objects independent of physical orientation.

## 5. Implementation Status
The project is structurally complete. The core vision pipeline is implemented natively on the device with hardware acceleration mapping logic complete. The models have been optimally downsized and bundled, removing all thermal crashes and API dependencies.
