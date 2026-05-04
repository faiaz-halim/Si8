# Project Si8 (Sight) - Master Generation Specification

## 1. Project Overview
Project Name: Si8 (Sight)
Target Platform: Android (specifically tailored for high-end devices like Samsung Galaxy S25 Ultra)
Framework: Flutter (Dart) + Kotlin (Native Android)
Core Philosophy: 100% On-Device Edge AI, Zero Latency, Zero API Calls, Maximum Privacy.
Purpose: An accessibility application for visually impaired users that utilizes a chest-mounted smartphone camera and an Xbox/Bluetooth controller (or touchscreen) to provide continuous environmental awareness and on-demand detailed scene descriptions.

## 2. Hardware and Resource Allocation
Target Device: Samsung Galaxy S25 Ultra (12 GB RAM)
Total RAM Budget: 8.55 GB / 12 GB
- Android OS & Camera Buffer: ~4.0 GB
- YOLO26 Medium (FP16): ~0.1 GB (Runs on Snapdragon NPU via NNAPI)
- Liquid Foundation Model LFM2.5-VL 450M (INT8/Q8_0 GGUF): ~0.6 GB (Runs on CPU/GPU via locally compiled `llama-mtmd-cli` binaries)
- Safe Headroom: ~3.85 GB

## 3. Technology Stack and Dependencies

### Core Technologies
- **Frontend/UI:** Flutter (Dart)
- **Native Interoperability:** Kotlin MethodChannels, Android Activity lifecycle overrides.
- **Machine Learning Inference:** 
  - `tflite_flutter` (NNAPI delegate for Android NPU)
  - `llama.cpp` (Cross-compiled ARM64 subprocess execution)

### Key Flutter Libraries
- `camera`: Advanced camera stream manipulation and lens direction filtering.
- `tflite_flutter`: Execution of Ultralytics `.tflite` models.
- `flutter_tts`: Native offline Text-to-Speech queuing and flushing.
- `gamepads`: Intercepting Xbox/Bluetooth controller raw inputs (Buttons and Analog triggers).
- `path_provider`: App-specific secure storage for large model binaries.
- `image`: High-speed YUV420 to JPEG processing running in isolated Dart threads (`compute`).
- `native_device_orientation`: Bypasses Android's auto-rotate locks to read raw gravity matrices for perfect UI/Camera scaling.
- `vibration`: Fallback haptic feedback (augmented by custom Kotlin controller rumble).

### AI Models
1. Continuous Scanner: Ultralytics YOLO26 Medium
- Format: FP16 TFLite (39 MB).
- Features: NMS-free inference outputting bounding boxes directly.
- Hardware Target: NPU via NNAPI.
- Execution: ~6 FPS (Dynamically throttled to keep the UI smooth).

2. Scene Describer: Liquid Foundation Model (LFM2.5-VL 450M)
- Format: Q8_0 GGUF Model (379 MB) & F16 Vision Projector (189 MB).
- Hardware Target: CPU/GPU via native subprocess.
- Execution: Triggered on-demand, blocks output until TTS generation is complete.

## 4. Core Application Logic & Workflow

### State 1: Navigation Mode (Continuous Scanning)
- **Trigger:** Enabled by default. Toggled via Gamepad `B` Button or Screen `Double Tap`.
- **Action:** YOLO26 runs continuously, mapping bounding boxes to spatial zones.
- **Haptics:** App fires custom Xbox Controller rumble and phone vibrations if a detected object breaches the center 30% of the screen.

### State 2: Detailed Inspection Mode (VLM Vision)
- **Trigger:** Gamepad `A` Button or Screen `Long Press`.
- **Handoff Step 1:** Haptic feedback (short vibrate) and TTS asynchronously speaks "Analyzing."
- **Handoff Step 2:** Captures a single 1080p high-resolution YUV frame, converts to 512x512 JPEG in an isolated thread to prevent UI freezing.
- **Handoff Step 3:** Suspends YOLO processing to dedicate RAM/CPU to the VLM.
- **Handoff Step 4:** Fires `llama-mtmd-cli` via Kotlin `ProcessBuilder` bounded to a 2048 context window to evaluate the image.
- **Handoff Step 5:** Parses output, speaks description, haptic double-vibrate, then automatically resumes YOLO.
- *Note:* Holding `A` cancels current processing immediately and restarts the cycle.

### State 3: Object Readout
- **Trigger:** Gamepad `X` Button or Screen `Single Tap`.
- **Action:** Halts momentarily to read the currently detected YOLO classes alongside their orientation-corrected spatial positions ("on left", "on right", "ahead"). Will not function if YOLO is suspended.

### State 4: View Mode
- **Trigger:** Gamepad `Y` Button, Screen `Triple Tap`, or Floating Action Button.
- **Action:** Toggles the camera debug view out of the OLED-saving black screen. Draws bounding boxes aligned perfectly via AspectRatio mathematics.

### State 5: Camera Switching
- **Trigger:** Gamepad `Left Trigger (LT)` analog pull (> 50%).
- **Action:** Swaps instantly between the device's Main and Ultrawide rear lenses.
- **Safeguard:** Strictly blocked if YOLO is actively running to prevent hardware teardown deadlocks. User must pause YOLO (B button) first.

## 5. Implementation Status
The project is completely implemented. Complex integration hurdles—such as isolated YUV image threading, external display rendering via `SystemChrome` gravity unlocks, physical Xbox controller haptic routing, and cross-compiling massive C++ AI binaries to run smoothly on constrained Android memory budgets—have been thoroughly resolved.
