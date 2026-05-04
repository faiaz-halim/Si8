# Si8 (Sight) - On-Device Edge AI Accessibility

**Si8** is a revolutionary open-source accessibility application designed for visually impaired users. Operating via a chest-mounted Android smartphone and controlled purely through an Xbox/Bluetooth gamepad (or touch gestures), Si8 provides continuous environmental awareness and on-demand rich scene descriptions.

**Core Philosophy:** 100% On-Device Edge AI. Zero Latency. Zero API Calls. Maximum Privacy.

---

## 🚀 Features

*   **Continuous Obstacle Scanning:** Uses the cutting-edge `YOLO26m` (Medium) object detection model. Running natively on the Android NPU (Neural Processing Unit), it monitors the user's immediate path and physically rumbles the Xbox controller if an obstacle blocks the center of their field of view.
*   **Rich Scene Description:** Uses the `Liquid Foundation Model (LFM2.5-VL 450M)`, an incredibly fast and compact Vision Language Model (VLM). Executing directly on the device via bundled `llama.cpp` binaries, it generates complex visual descriptions of the user's surroundings.
*   **Battery & Thermal Efficiency:** By default, the app runs in a pure black-screen mode to turn off OLED pixels. YOLO inference is dynamically throttled to ~6 FPS to conserve battery while maintaining responsiveness.
*   **External Monitor & DeX Support:** The application actively tracks raw gravity via hardware sensors to force the OS to draw in the correct orientation. It flawlessly mirrors bounding boxes and camera feeds to external HDMI displays and Samsung DeX regardless of the device's auto-rotate locks.

---

## 🛠 Technology Stack & Libraries

### Core Architecture
*   **Frontend / UI:** [Flutter (Dart)](https://flutter.dev)
*   **Native Interoperability:** Kotlin (Android MethodChannels)
*   **Inference Engines:** 
    *   [TensorFlow Lite](https://www.tensorflow.org/lite) (`tflite_flutter`) utilizing the `NnApiDelegate` for hardware NPU acceleration.
    *   [llama.cpp](https://github.com/ggerganov/llama.cpp) natively cross-compiled (`arm64-v8a`) to execute multimodal inference as an isolated Android subprocess.

### Primary Flutter Libraries
*   **`camera`**: Extracts high-resolution YUV420 image streams and controls physical lens switching (Main vs Ultrawide).
*   **`tflite_flutter`**: Executes the Ultralytics YOLO `.tflite` model.
*   **`flutter_tts`**: Native offline Text-to-Speech queuing.
*   **`gamepads`**: Intercepts Xbox/Bluetooth controller raw inputs (buttons and analog triggers).
*   **`native_device_orientation`**: Bypasses Android's auto-rotate locks to read raw gravity matrices for perfect UI/Camera scaling.
*   **`image`**: Used inside Dart Isolates (`compute`) to translate YUV camera feeds into JPEGs at high speeds without freezing the UI thread.
*   **`path_provider`**: Handles secure file creation for the local AI pipelines.

---

## 🎮 Workflow & Controls

The app operates headlessly and can be controlled using either an **Xbox Game Controller** connected via Bluetooth, or **On-Screen Touch Gestures**.

### 1. Navigation Mode (Continuous Scanning)
Continuously maps the environment. The phone and the **Xbox Controller** will gently vibrate if an obstacle crosses directly into your path.
*   **Controller:** Press **`B`**
*   **Screen:** **Double Tap**
*   *Action:* Toggles real-time YOLO detection on and off.

### 2. Object Readout
Instantly speaks the names and relative positions of all objects currently detected by YOLO (e.g., *"Bed ahead, Chair on left, TV on right"*).
*   **Controller:** Press **`X`**
*   **Screen:** **Single Tap**

### 3. Detailed Inspection Mode (VLM)
Suspends the YOLO scanner, snaps a full-resolution 1080p photo, and runs it through the local Liquid Foundation Model to generate a rich, contextual description of the scene.
*   **Controller:** Press **`A`**
*   **Screen:** **Long Press**
*   *Action:* Speaks "Analyzing", processes the image, speaks the generated description, and vibrates twice upon completion.
*   *Force Cancel:* Pressing and holding `A` (or long-pressing again) will instantly abort the current analysis and restart the process with a fresh image.

### 4. Lens Switching
Instantly swaps between the device's Main and Ultrawide rear cameras. *(Note: You must toggle YOLO off using the B button before switching lenses to prevent hardware deadlocks).*
*   **Controller:** Pull **`Left Trigger (LT)`**

### 5. View Mode (Debug UI)
Switches out of the battery-saving black screen to show the live camera feed overlaid with YOLO bounding boxes. The camera stream and bounding boxes will flawlessly rotate to stay upright whether you hold the device in portrait or landscape!
*   **Controller:** Press **`Y`**
*   **Screen:** **Triple Tap** or click the Floating Action Button.

---

## ⚙️ Setup and Installation

Because Si8 relies on highly capable AI models running entirely offline, the VLM models must be pushed directly to the device's internal storage via `adb` as they exceed standard APK bundling sizes.

### Prerequisites
*   Flutter SDK (3.10+)
*   Android SDK & NDK (Tested with NDK 28.2+)
*   High-end Android Device (Tested on Samsung Galaxy S25 Ultra, 12GB RAM)
*   `adb` (Android Debug Bridge)

### 1. Build and Install the App
Connect your phone and build the Flutter app:
```bash
flutter pub get
flutter build apk --debug
adb install -r build/app/outputs/flutter-apk/app-debug.apk
```
*Note: Launch the app at least once on your phone so Android generates the application's internal data directories!*

### 2. Download the VLM Models
We utilize the extremely fast Liquid Foundation Model (450M) converted to GGUF format. You will need both the main LLM and the Vision Projector (`mmproj`) files.

```bash
# Download LFM 450M VLM (Q8_0 Quantization)
wget "https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/main/LFM2.5-VL-450M-Q8_0.gguf" -O lfm-vl.gguf

# Download the Vision Projector (F16)
wget "https://huggingface.co/LiquidAI/LFM2.5-VL-450M-GGUF/resolve/main/mmproj-LFM2.5-VL-450m-F16.gguf" -O lfm-mmproj.gguf
```

### 3. Push Models to Device
Push the downloaded models directly into the app's secure internal storage using `adb shell run-as` (this safely bypasses Android 11+ Scoped Storage restrictions):

```bash
# First, push to a temporary readable location
adb push lfm-vl.gguf /data/local/tmp/
adb push lfm-mmproj.gguf /data/local/tmp/

# Move them securely to the app's internal sandbox
adb shell run-as com.si8.si8 cp /data/local/tmp/lfm-vl.gguf /data/user/0/com.si8.si8/files/lfm-vl.gguf
adb shell run-as com.si8.si8 cp /data/local/tmp/lfm-mmproj.gguf /data/user/0/com.si8.si8/files/lfm-mmproj.gguf

# Clean up temporary files
adb shell rm /data/local/tmp/lfm-vl.gguf /data/local/tmp/lfm-mmproj.gguf
```

### 4. Bundled Resources
The `YOLO26m` Object Detection model (`yolo26m_fp16.tflite`) and the heavily optimized `llama-mtmd-cli` Android binaries (`libllama-mtmd-cli.so`, `libggml.so`, etc.) are completely integrated. They are automatically compiled into the APK's `assets/` and `jniLibs/` directories during the Flutter build process. No manual pushing is required for these!

---

## 📜 License

This project is licensed under the MIT License - see the [LICENSE](LICENSE) file for details.
