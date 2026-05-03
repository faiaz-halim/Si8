#!/bin/bash

export PATH=$PATH:~/Android/Sdk/platform-tools

echo "=== Building Flutter APK ==="
flutter build apk --debug || { echo "Build failed!"; exit 1; }

echo "=== Installing APK on device ==="
adb install -r build/app/outputs/flutter-apk/app-debug.apk || { echo "Install failed!"; exit 1; }

echo "=== Launching app ==="
adb shell am start -n com.si8.si8/com.si8.si8.MainActivity

echo "=== Fetching logs ==="
adb logcat -c
adb logcat -s flutter:D MainActivity:D VisionService:D ControllerService:D Camera:D MoondreamService:D "*:E" | grep -iE "si8|flutter|error|exception"
