# Si8 (Sight) - On-Device Edge AI Accessibility

Si8 is an open-source accessibility application for visually impaired users. It utilizes a chest-mounted Android smartphone camera and an Xbox/Bluetooth controller (or touchscreen gestures) to provide continuous environmental awareness and on-demand rich scene descriptions.

**Core Philosophy:** 100% On-Device Edge AI. Zero Latency. Zero API Calls. Maximum Privacy.

## Features

- **Continuous Obstacle Scanning:** Uses the cutting-edge `YOLO26m` object detection model running on the Android NPU via NNAPI. It monitors the user's immediate path and provides haptic feedback if an obstacle enters the center of their field of view.
- **Rich Scene Description:** Uses the `Liquid Foundation Model (LFM2.5-VL 450M)`, an incredibly fast and compact Vision Language Model (VLM), executing directly on the device via bundled `llama.cpp` binaries to describe complex visual scenes.
- **Battery & Thermal Efficiency:** By default, the app runs in a pure black-screen mode to turn off OLED pixels. YOLO inference is dynamically throttled to ~6 FPS to conserve battery while maintaining responsiveness.

---

## Modes of Operation & Controls

The app can be controlled using either an **Xbox Game Controller** connected via Bluetooth, or **On-Screen Touch Gestures**.

### 1. Navigation Mode (Default)
Continuous scanning. The phone will gently vibrate if an obstacle crosses directly into the center of your path.
- **Toggle On/Off:** Press **`B`** (Controller) or **Double Tap** (Screen).

### 2. Object Readout
Instantly speaks the names and relative positions of all objects currently detected by YOLO (e.g., *"Bed ahead, Chair on left, TV on right"*).
- **Trigger:** Press **`X`** (Controller) or **Single Tap** (Screen).

### 3. Detailed Inspection Mode (VLM)
Suspends YOLO, snaps a full-resolution high-quality photo, and runs it through the local Vision-Language Model to generate a rich, contextual description of the scene.
- **Trigger:** Press **`A`** (Controller) or **Long Press** (Screen).
- *Note:* If a description is already processing, a tap will be ignored. Pressing and holding the `A` button (or doing another Long Press) will instantly abort the current process, snap a new photo, and restart the analysis.

### 4. View Mode (Debug UI)
Switches out of the battery-saving black screen to show the live camera feed overlaid with YOLO bounding boxes. The bounding box labels dynamically rotate to remain upright whether you hold the device in portrait or landscape!
- **Trigger:** Press **`Y`** (Controller), **Triple Tap** (Screen), or click the floating camera button.

---

## Setup and Installation

Because Si8 relies on massive, highly capable AI models running entirely offline, the models must be pushed directly to the device's internal storage. They are too large to be bundled into the APK directly.

### Prerequisites
- Flutter SDK (3.10+)
- Android SDK & NDK (Tested with NDK 28.2+)
- High-end Android Device (Tested on Samsung Galaxy S25 Ultra, 12GB RAM)
- `adb` (Android Debug Bridge)

### 1. Build and Install the App
Connect your phone and build the Flutter app:
```bash
flutter pub get
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```
*Note: Make sure to launch the app at least once so Android creates the application's internal data directories!*

### 2. Download the VLM Models
We use the extremely fast Liquid Foundation Model (450M) converted to GGUF. You will need both the LLM and the Vision Projector (mmproj) files. Download them to your computer:

```bash
# Download LFM 450M VLM (Q8_0 Quantization)
wget "https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/main/LFM2.5-VL-450M-Q8_0.gguf" -O lfm-vl.gguf

# Download the Vision Projector (F16)
wget "https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/main/mmproj-LFM2.5-VL-450m-F16.gguf" -O lfm-mmproj.gguf
```

### 3. Push Models to Device
Push the downloaded models directly into the app's secure internal storage using `adb shell run-as` (this bypasses Android 11+ Scoped Storage restrictions):

```bash
# First push to a temporary readable location
adb push lfm-vl.gguf /data/local/tmp/
adb push lfm-mmproj.gguf /data/local/tmp/

# Move them to the app's internal sandbox
adb shell run-as com.si8.si8 cp /data/local/tmp/lfm-vl.gguf /data/user/0/com.si8.si8/files/lfm-vl.gguf
adb shell run-as com.si8.si8 cp /data/local/tmp/lfm-mmproj.gguf /data/user/0/com.si8.si8/files/lfm-mmproj.gguf

# Clean up tmp
adb shell rm /data/local/tmp/lfm-vl.gguf /data/local/tmp/lfm-mmproj.gguf
```

### 4. Bundled YOLO Models
The YOLO26m Object Detection model (`yolo26m_fp16.tflite`) and the `llama-mtmd-cli` binaries (`libllama-mtmd-cli.so`, `libggml.so`, etc.) are automatically compiled into the APK's `assets/` and `jniLibs/` directories during the Flutter build process. No manual pushing is required for these!

---

## License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
